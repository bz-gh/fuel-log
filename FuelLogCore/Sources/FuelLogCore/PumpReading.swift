import Foundation

/// Gallons, price and total read from a photo of a pump display or a receipt.
public struct PumpReading: Equatable, Sendable {
    public var gallons: Double?
    public var pricePerGallon: Double?
    public var total: Double?
    /// True when all three were found and gallons × price matches the total, which makes a
    /// misread very unlikely. False means only some numbers could be told apart.
    public var verified: Bool

    public init(gallons: Double? = nil, pricePerGallon: Double? = nil, total: Double? = nil, verified: Bool = false) {
        self.gallons = gallons
        self.pricePerGallon = pricePerGallon
        self.total = total
        self.verified = verified
    }

    public var isEmpty: Bool { gallons == nil && pricePerGallon == nil && total == nil }
}

/// One line of text found in a photo, with the reader's alternative guesses for it.
public struct ScannedLine: Sendable {
    /// Best guess first.
    public var candidates: [String]
    /// Where the line is in the photo, as fractions of its size, origin top-left. Used to pair a
    /// label ("GALLONS") with the number beside or under it.
    public var box: CGRect?

    public init(_ candidates: [String], box: CGRect? = nil) {
        self.candidates = candidates
        self.box = box
    }
}

/// Picks gallons, price per gallon and total out of the text on a pump or receipt.
///
/// A pump shows several numbers (pump number, octane, discounts, the price of other grades), so
/// labels alone aren't enough. The three numbers we want are tied together: the total is gallons ×
/// price, rounded to the cent. So every plausible combination is tried and only one that adds up is
/// accepted. Labels like "GALLONS" and "TOTAL" break ties between combinations that both add up.
public enum PumpParser {
    enum Role { case gallons, price, total }

    struct Number {
        var value: Double
        var decimals: Int
        /// Labels found on the same line or right next to it.
        var hints: Set<Role> = []
        var hadDollarSign = false
        /// Made up by us (a dropped decimal point put back, or the small 9/10 digit added),
        /// rather than read as is. Slightly less trusted.
        var inferred = false
        /// Inferred only by adding a price's small 9/10.
        var tenthAdded = false
        var line: Int
        /// Which piece of text this came from, so one number can't fill two roles.
        var token: Int = 0
    }

    public static func parse(_ text: String) -> PumpReading {
        parse(text.split(whereSeparator: \.isNewline).map { ScannedLine([String($0)]) })
    }

    static let gallonsRange = 0.5...250.0
    static let priceRange = 1.5...12.0
    static let totalRange = 1.0...2_500.0
    /// Below this a combination that adds up is more likely a coincidence than a reading.
    static let minimumScore = 4.0

    public static func parse(_ lines: [ScannedLine]) -> PumpReading {
        let numbers = collect(lines)
        // Each role needs its usual shape (pumps and receipts show gallons and price to three
        // places, money to two) and must not sit under a label for something else.
        func fits(_ n: Number, _ role: Role) -> Bool { n.hints.isEmpty || n.hints.contains(role) }
        let gallonsOptions = numbers.filter { gallonsRange.contains($0.value) && $0.decimals == 3 && fits($0, .gallons) }
        let priceOptions = numbers.filter { priceRange.contains($0.value) && $0.decimals == 3 && fits($0, .price) }
        let totalOptions = numbers.filter { totalRange.contains($0.value) && $0.decimals == 2 && fits($0, .total) }

        // Best score for each distinct result, so a close runner-up can be spotted.
        var results: [String: (score: Double, g: Double, p: Double, t: Double)] = [:]
        func consider(_ s: Double, _ g: Double, _ p: Double, _ t: Double) {
            let key = "\(g)|\(p)|\(t)"
            if results[key] == nil || s > results[key]!.score { results[key] = (s, g, p, t) }
        }

        // 1. All three read, and they add up.
        for g in gallonsOptions {
            for p in priceOptions where p.token != g.token {
                let expected = g.value * p.value
                for t in totalOptions where t.token != g.token && t.token != p.token && t.value != g.value {
                    guard abs(expected - t.value) <= 0.011 else { continue }
                    consider(score(g, p, t), g.value, p.value, t.value)
                }
            }
        }

        // 2. Two read well and the third is one digit off (a lost "1", a misread 7): work the third
        // out from the other two, and accept it if a reading on another line is that close to it.
        // Evidence for a repair: numbers that stood cleanly in the text, digits only.
        let fragments = collect(lines).map { (line: $0.line, digits: String(format: "%.\($0.decimals)f", $0.value).filter(\.isNumber)) }
        let lineHints = effectiveHints(lines)
        func nearReading(_ value: Double, decimals: Int, role: Role, avoiding: Set<Int>) -> (distance: Double, line: Int)? {
            let target = String(format: "%.\(decimals)f", value).replacingOccurrences(of: ".", with: "")
            var found: (Double, Int)?
            // Only a line labelled for this very number.
            for f in fragments where !avoiding.contains(f.line) && f.digits.count >= 3
                && lineHints[f.line].contains(role) {
                // Only the slips segmented displays typically make: one bar not seen, or a thin 1 missed.
                let d = misreadCost(truth: target, read: f.digits)
                if d <= 0.5, found == nil || d < found!.0 { found = (d, f.line) }
            }
            return found
        }
        let repairPenalty = 2.5
        // Only numbers under their own label can vouch for a third.
        let solidPrices = priceOptions.filter { $0.hints.contains(.price) }
        let solidTotals = totalOptions.filter { $0.hints.contains(.total) }
        let solidGallons = gallonsOptions.filter { $0.hints.contains(.gallons) }
        for p in solidPrices {
            // Price and total → gallons.
            for t in solidTotals where t.token != p.token && t.value > p.value {
                for g in gallonsCandidates(total: t.value, price: p.value) {
                    guard let near = nearReading(g, decimals: 3, role: .gallons, avoiding: [p.line, t.line]) else { continue }
                    let fake = Number(value: g, decimals: 3, hints: lineHints[near.line], line: near.line, token: -1)
                    consider(score(fake, p, t) - repairPenalty - near.distance * 2, g, p.value, t.value)
                }
            }
            // Gallons and price → total.
            for g in solidGallons where g.token != p.token {
                let t = (g.value * p.value * 100).rounded() / 100
                guard totalRange.contains(t), t != g.value,
                      let near = nearReading(t, decimals: 2, role: .total, avoiding: [p.line, g.line]) else { continue }
                let fake = Number(value: t, decimals: 2, hints: lineHints[near.line], line: near.line, token: -2)
                consider(score(g, p, fake) - repairPenalty - near.distance * 2, g.value, p.value, t)
            }
        }
        // Gallons and total → price.
        for g in solidGallons {
            for t in solidTotals where t.token != g.token && t.value != g.value {
                for p in priceCandidates(total: t.value, gallons: g.value) {
                    guard let near = nearReading(p, decimals: 3, role: .price, avoiding: [g.line, t.line]) else { continue }
                    let fake = Number(value: p, decimals: 3, hints: lineHints[near.line], line: near.line, token: -3)
                    consider(score(g, fake, t) - repairPenalty - near.distance * 2, g.value, p, t.value)
                }
            }
        }

        let ranked = results.values.sorted { $0.score > $1.score }
        if let best = ranked.first, best.score >= minimumScore {
            // Two different answers about as likely as each other: don't guess.
            if ranked.count > 1, best.score - ranked[1].score < 0.75 { return PumpReading() }
            return PumpReading(gallons: best.g, pricePerGallon: best.p, total: best.t, verified: true)
        }

        // Nothing adds up. A single number read on its own can't be trusted (a 3 read as an S
        // turns 32.144 into 2.144), so give back nothing rather than something wrong.
        return PumpReading()
    }

    /// Gallon amounts (to 3 places) that give exactly this total at this price.
    private static func gallonsCandidates(total: Double, price: Double) -> [Double] {
        let center = (total / price * 1000).rounded()
        return (-3...3).map { (center + Double($0)) / 1000 }
            .filter { gallonsRange.contains($0) && (($0 * price * 100).rounded() / 100 - total).magnitude < 0.001 }
    }

    /// Prices (to 3 places) that give exactly this total for these gallons.
    private static func priceCandidates(total: Double, gallons: Double) -> [Double] {
        let center = (total / gallons * 1000).rounded()
        return (-2...2).map { (center + Double($0)) / 1000 }
            .filter { priceRange.contains($0) && ((gallons * $0 * 100).rounded() / 100 - total).magnitude < 0.001 }
    }

    /// Every run of digits in every reading of every line, separators dropped ("$36.2l" → "362").
    private static func digitFragments(_ lines: [ScannedLine]) -> [(line: Int, digits: String)] {
        var out: [(Int, String)] = []
        for (i, line) in lines.enumerated() {
            for c in line.candidates.prefix(4) {
                let digits = clean(c).filter(\.isNumber)
                if !digits.isEmpty { out.append((i, digits)) }
            }
        }
        return out
    }

    /// Each line's labels: its own, or those borrowed from a label just above or beside it.
    private static func effectiveHints(_ lines: [ScannedLine]) -> [Set<Role>] {
        let own = lines.map { hints(in: $0.candidates.first ?? "") }
        return lines.indices.map { own[$0].isEmpty ? borrowedHints(for: $0, lines: lines, lineHints: own) : own[$0] }
    }

    /// Segments lit for each digit on a seven-segment display.
    private static let segments: [Character: Set<Character>] = [
        "0": Set("abcdef"), "1": Set("bc"), "2": Set("abged"), "3": Set("abgcd"), "4": Set("fgbc"),
        "5": Set("afgcd"), "6": Set("afgedc"), "7": Set("abc"), "8": Set("abcdefg"), "9": Set("abfgcd"),
    ]

    /// How unlikely it is that `truth` was read as `read`, in edits. On segmented displays the
    /// usual mistake is a bar not seen (a 7 read as 1, an 8 as 0) or a thin "1" missed altogether,
    /// so those count half.
    static func misreadCost(truth: String, read: String) -> Double {
        let a = Array(truth), b = Array(read)
        func sub(_ t: Character, _ r: Character) -> Double {
            if t == r { return 0 }
            if let st = segments[t], let sr = segments[r], sr.isSubset(of: st), st.count - sr.count == 1 { return 0.5 }
            return 1
        }
        var prev = (0...b.count).map(Double.init)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var row = [prev[0] + (a[i - 1] == "1" ? 0.5 : 1)] + Array(repeating: 0.0, count: b.count)
            for j in 1...max(b.count, 1) where !b.isEmpty {
                row[j] = min(prev[j] + (a[i - 1] == "1" ? 0.5 : 1),   // a digit of the truth not seen
                             row[j - 1] + 1,                             // something extra read
                             prev[j - 1] + sub(a[i - 1], b[j - 1]))
            }
            prev = row
        }
        return prev[b.count]
    }

    private static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var row = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                row[j] = min(prev[j] + 1, row[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = row
        }
        return prev[b.count]
    }

    // MARK: Scoring

    private static func score(_ g: Number, _ p: Number, _ t: Number) -> Double {
        var s = 3.0
        // Labels.
        if g.hints.contains(.gallons) { s += 3 }
        if p.hints.contains(.price) { s += 3 }
        if t.hints.contains(.total) { s += 3 }
        for (n, role) in [(g, Role.gallons), (p, .price), (t, .total)] {
            for other in n.hints where other != role { _ = other; s -= 2 }
        }
        // Shapes: pumps show gallons and price to 3 places, money to 2.
        if g.decimals == 3 { s += 1.5 }
        if p.decimals == 3 { s += 1 }
        if t.decimals == 2 { s += 1 }
        if t.hadDollarSign { s += 1 }
        if g.hadDollarSign { s -= 2 }
        if t.value < g.value * 0.5 { s -= 1 }
        // Things we inferred are fine, but readings taken as-is win ties.
        for n in [g, p, t] where n.inferred { s -= 0.75 }
        // Typical ranges.
        if (1.5...6.5).contains(p.value) { s += 1 }
        if (1...40).contains(g.value) { s += 0.5 }
        return s
    }

    // MARK: Reading numbers

    private static let numberPattern = try! NSRegularExpression(
        pattern: #"(\$\s?)?((?:\d{1,3}(?:,\d{3})+|\d{1,6})(?:[.,:]\d{1,3})?|[.,]\d{1,3})(\s?9\s?/\s?10|\s?⁹)?"#)

    private static let hintWords: [(Role, [String])] = [
        (.gallons, ["GAL", "GALS", "GALLONS", "GALLON", "VOLUME", "VOL", "QTY", "QUANTITY"]),
        (.price, ["PRICE", "PPG", "/GAL", "PER GAL", "PER GALLON", "UNIT", "$/G", "@"]),
        (.total, ["TOTAL", "SALE", "AMOUNT", "AMT", "DUE", "FUEL SALE", "CHARGE", "PAID", "DOLLARS"]),
    ]

    private static func hints(in text: String) -> Set<Role> {
        let upper = text.uppercased()
        var out: Set<Role> = []
        for (role, words) in hintWords where words.contains(where: { upper.contains($0) }) {
            out.insert(role)
        }
        // "PRICE/GAL" and "$/GAL" are prices, not gallons.
        if out.contains(.price) { out.remove(.gallons) }
        return out
    }

    private static func collect(_ lines: [ScannedLine]) -> [Number] {
        var out: [Number] = []
        // Labels that sit on a line of their own apply to the nearest line below or beside them.
        let lineHints = lines.map { hints(in: $0.candidates.first ?? "") }
        for (index, line) in lines.enumerated() {
            var hint = lineHints[index]
            if hint.isEmpty { hint = borrowedHints(for: index, lines: lines, lineHints: lineHints) }
            let first = (line.candidates.first ?? "").trimmingCharacters(in: .whitespaces)
            // The "10" printed under a price's small 9 isn't a number of its own.
            if ["10", "/10", "9/10", "1O"].contains(first) { continue }
            var seen = Set<String>()
            for candidate in line.candidates.prefix(4) {
                for var n in numbers(in: candidate, line: index, hints: hint) {
                    let key = "\(n.value)-\(n.inferred)"
                    guard seen.insert(key).inserted else { continue }
                    // Same line and position in any reading = the same piece of text.
                    n.token = index * 100 + min(n.token, 99)
                    out.append(n)
                }
            }
        }
        return out
    }

    /// For a line with no label of its own: the label on a nearby line that has no number.
    private static func borrowedHints(for index: Int, lines: [ScannedLine], lineHints: [Set<Role>]) -> Set<Role> {
        func hasDigits(_ i: Int) -> Bool { (lines[i].candidates.first ?? "").contains { $0.isNumber } }
        guard let box = lines[index].box else {
            // No positions: use the line just above, if it's only a label.
            if index > 0, !lineHints[index - 1].isEmpty, !hasDigits(index - 1) { return lineHints[index - 1] }
            return []
        }
        // A label on the same row (to the left) wins; otherwise the closest label just above.
        var left: (distance: CGFloat, hints: Set<Role>)?
        var above: (distance: CGFloat, hints: Set<Role>)?
        for (i, other) in lines.enumerated() where i != index && !lineHints[i].isEmpty && !hasDigits(i) {
            guard let o = other.box else { continue }
            let sameRow = o.maxX <= box.minX + box.width * 0.2
                && min(o.maxY, box.maxY) - max(o.minY, box.minY) > min(o.height, box.height) * 0.4
            let overlapX = min(o.maxX, box.maxX) - max(o.minX, box.minX)
            let isAbove = o.maxY <= box.minY + box.height * 0.5 && overlapX > min(o.width, box.width) * 0.3
                && box.minY - o.maxY <= max(box.height, o.height) * 3
            let d = hypot(o.midX - box.midX, o.midY - box.midY)
            if sameRow, left == nil || d < left!.distance { left = (d, lineHints[i]) }
            if isAbove, above == nil || d < above!.distance { above = (d, lineHints[i]) }
        }
        return left?.hints ?? above?.hints ?? []
    }

    private static func numbers(in raw: String, line: Int, hints: Set<Role>) -> [Number] {
        let text = clean(raw)
        let ns = text as NSString
        var out: [Number] = []
        let matches = numberPattern.matches(in: text, range: NSRange(location: 0, length: ns.length))
        for (matchIndex, m) in matches.enumerated() {
            // A number glued to stray symbols ("394₴", "S2.144") is a misreading, not a number.
            let before = m.range.location > 0 ? Character(ns.substring(with: NSRange(location: m.range.location - 1, length: 1))) : " "
            let afterIndex = m.range.location + m.range.length
            let after = afterIndex < ns.length ? Character(ns.substring(with: NSRange(location: afterIndex, length: 1))) : " "
            guard before.isWhitespace || "$:@#(=".contains(before),
                  after.isWhitespace || "/GgLl)%".contains(after) else { continue }

            // Labels right beside this number ("12.031 G @ 3.659/G") beat the line's label.
            let prefix = ns.substring(to: m.range.location).suffix(16)
            let suffix = ns.substring(from: afterIndex).prefix(8).uppercased().trimmingCharacters(in: .whitespaces)
            var local = matches.count > 1 ? PumpParser.hints(in: String(prefix.split(separator: " ").suffix(3).joined(separator: " "))) : []
            if suffix.hasPrefix("/G") || suffix.hasPrefix("PER") { local = [.price] }
            else if suffix.hasPrefix("G") || suffix.hasPrefix("L ") { local.insert(.gallons) }
            let hints = local.isEmpty ? (matches.count > 1 ? [] : hints) : local

            let dollar = m.range(at: 1).location != NSNotFound
            var body = ns.substring(with: m.range(at: 2))
            let tenth = m.range(at: 3).location != NSNotFound

            // "1,234.56" → "1234.56"; a lone comma or colon is usually a misread decimal point.
            if body.contains(".") { body = body.replacingOccurrences(of: ",", with: "") }
            body = body.replacingOccurrences(of: ":", with: ".")
            var thousands: Double?
            if body.filter({ $0 == "," }).count == 1, !body.contains("."),
               let comma = body.firstIndex(of: ","), body.distance(from: comma, to: body.endIndex) <= 4 {
                // "12,844" is most likely 12.844, but keep 12844 as a fallback.
                thousands = Double(body.replacingOccurrences(of: ",", with: ""))
                body = body.replacingOccurrences(of: ",", with: ".")
            }
            body = body.replacingOccurrences(of: ",", with: "")
            if body.hasPrefix(".") { body = "0" + body }

            let decimals = body.firstIndex(of: ".").map { body.distance(from: $0, to: body.endIndex) - 1 } ?? 0
            guard let value = Double(body), value > 0 else { continue }

            var base = Number(value: value, decimals: decimals, hints: hints, hadDollarSign: dollar, line: line, token: matchIndex)
            if tenth, decimals == 2 {
                // "3.19 9/10" means 3.199.
                base.value = (value * 1000 + 9).rounded() / 1000
                base.decimals = 3
            }
            out.append(base)
            if let thousands {
                var n = base
                n.value = thousands
                n.decimals = 0
                n.inferred = true
                out.append(n)
            }

            // Prices shown as "3.19" with a small 9/10 the reader missed.
            if decimals == 2, !tenth, (0.9...15).contains(value) {
                var p = base
                p.value = (value * 1000 + 9).rounded() / 1000
                p.decimals = 3
                p.inferred = true
                p.tenthAdded = true
                out.append(p)
            }
            // Segmented displays often lose the decimal point: "11338" may be 11.338.
            if decimals == 0, body.count >= 3, body.count <= 6 {
                for places in [3, 2] where body.count > places {
                    var n = base
                    n.value = value / pow(10, Double(places))
                    n.decimals = places
                    n.inferred = true
                    out.append(n)
                }
            }
        }
        return out
    }

    /// Fixes letters a reader commonly confuses with digits, but only inside things that look numeric.
    private static func clean(_ s: String) -> String {
        let swaps: [Character: Character] = ["O": "0", "o": "0", "D": "0", "Q": "0", "I": "1", "l": "1", "|": "1",
                                             "І": "1", "і": "1", "!": "1", "О": "0",
                                             "Z": "2", "S": "5", "s": "5", "B": "8", "G": "6", "g": "9"]
        var chars = Array(s)
        for i in chars.indices {
            guard let swap = swaps[chars[i]] else { continue }
            let numeric: (Character) -> Bool = { $0.isNumber || $0 == "." || $0 == "," }
            let prevDigit = i > 0 && numeric(chars[i - 1])
            let nextDigit = i + 1 < chars.count && numeric(chars[i + 1])
            // Only inside numbers, so "GALS" and "SALE" stay words; a 1-like mark may also start one.
            let startsNumber = (i == 0 || chars[i - 1] == " " || chars[i - 1] == "$") && nextDigit
                && "Il|І!".contains(chars[i])
            if (prevDigit && nextDigit) || startsNumber { chars[i] = swap }
        }
        return String(chars)
    }
}

/// Gallons × price = total. When two of them were typed in, works out the third.
public enum PumpMath {
    public enum Field: Sendable, Hashable { case gallons, price, total }

    /// `typed` lists the fields the user filled in themselves, oldest first; a field they changed
    /// again moves to the end. The two most recent decide the third, so whichever one the user
    /// typed longest ago (or never typed, like a price carried over from the last fill-up) is the
    /// one replaced. Gallons and price come back to 3 places, the total to the cent.
    public static func solve(gallons: Double?, price: Double?, total: Double?,
                             typed: [Field]) -> (field: Field, value: Double)? {
        let value: [Field: Double?] = [.gallons: gallons, .price: price, .total: total]
        var recent: [Field] = []
        for f in typed.reversed() where !recent.contains(f) {
            guard let v = value[f] ?? nil, v > 0 else { continue }
            recent.append(f)
            if recent.count == 2 { break }
        }
        guard recent.count == 2 else { return nil }
        func r3(_ x: Double) -> Double { (x * 1000).rounded() / 1000 }
        let known = Set(recent)
        if !known.contains(.total), let g = gallons, let p = price {
            return (.total, (g * p * 100).rounded() / 100)
        }
        if !known.contains(.price), let g = gallons, let t = total {
            return (.price, r3(t / g))
        }
        if !known.contains(.gallons), let p = price, let t = total {
            return (.gallons, r3(t / p))
        }
        return nil
    }
}
