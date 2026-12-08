import Foundation

/// Where you fill up: how often, what you paid, and how that compares.
public struct StationStat: Identifiable, Hashable, Sendable {
    /// The name as you usually type it.
    public let name: String
    public let fillUps: Int
    /// Gallons and money from fill-ups with a known cost, for the average price.
    public let pricedGallons: Double
    public let spent: Double
    public let lastUsed: Date

    public var id: String { Self.key(name) }

    /// Money ÷ gallons, so a big fill-up counts more than a top-up.
    public var averagePrice: Double? { pricedGallons > 0 && spent > 0 ? spent / pricedGallons : nil }

    /// "Costco", "costco " and "COSTCO" are the same station.
    public static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Every station in the fill-ups, most used first (then most recent).
    public static func from(_ entries: [FuelEntry]) -> [StationStat] {
        var groups: [String: [FuelEntry]] = [:]
        for e in entries where !key(e.station).isEmpty { groups[key(e.station), default: []].append(e) }
        return groups.values.map { group in
            // The spelling used most often; on a tie, one in normal mixed case ("Costco" over
            // "COSTCO" or "costco"), then the most recent.
            let spellings = Dictionary(grouping: group, by: { $0.station.trimmingCharacters(in: .whitespacesAndNewlines) })
            func mixed(_ s: String) -> Int { s != s.lowercased() && s != s.uppercased() ? 1 : 0 }
            let name = spellings.max { a, b in
                if a.value.count != b.value.count { return a.value.count < b.value.count }
                if mixed(a.key) != mixed(b.key) { return mixed(a.key) < mixed(b.key) }
                return (a.value.map(\.date).max() ?? .distantPast) < (b.value.map(\.date).max() ?? .distantPast)
            }!.key
            let priced = group.filter { $0.cost != nil && $0.gallons > 0 }
            return StationStat(name: name, fillUps: group.count,
                               pricedGallons: priced.map(\.gallons).reduce(0, +),
                               spent: priced.compactMap(\.cost).reduce(0, +),
                               lastUsed: group.map(\.date).max() ?? .distantPast)
        }
        .sorted { ($0.fillUps, $0.lastUsed) > ($1.fillUps, $1.lastUsed) }
    }

    /// Average price across all these fill-ups, to compare each station against.
    public static func overallAveragePrice(_ entries: [FuelEntry]) -> Double? {
        let priced = entries.filter { $0.cost != nil && $0.gallons > 0 }
        let gallons = priced.map(\.gallons).reduce(0, +)
        let spent = priced.compactMap(\.cost).reduce(0, +)
        return gallons > 0 && spent > 0 ? spent / gallons : nil
    }

    /// Short letters for a badge: "BP", "QT", "76", "CK" for Circle K, "C" for Costco.
    public static func initials(_ name: String) -> String {
        let words = name.split { !$0.isLetter && !$0.isNumber && $0 != "&" && $0 != "'" }
            .map(String.init).filter { $0.first?.isLetter == true || $0.first?.isNumber == true }
        guard let first = words.first else { return "?" }
        if words.count == 1 {
            // Already an abbreviation (all capitals or digits, short): keep it.
            if first.count <= 3, first == first.uppercased() { return first }
            return String(first.prefix(1)).uppercased()
        }
        return words.prefix(2).compactMap(\.first).map { String($0).uppercased() }.joined()
    }

    /// Well-known US fuel brands, as plain names (no logos), longest spellings first where one
    /// contains another.
    public static let brands = [
        "ExxonMobil", "Exxon", "Mobil", "Shell", "Chevron", "Texaco", "BP", "Amoco", "Sunoco", "Gulf",
        "Citgo", "Marathon", "Speedway", "Valero", "Phillips 66", "Conoco", "76", "Sinclair", "Arco",
        "Circle K", "Wawa", "Sheetz", "QuikTrip", "QuickChek", "Casey's", "RaceTrac", "Murphy USA",
        "Costco", "Sam's Club", "BJ's", "Kroger", "Buc-ee's", "Pilot", "Flying J", "Love's", "Kwik Trip",
        "Holiday", "Thorntons", "Cumberland Farms", "Getty", "Lukoil", "Hess", "7-Eleven", "Stewart's",
        "Maverik", "Meijer", "Safeway", "Kum & Go", "Royal Farms", "GoMart", "Irving", "Delta", "Mapco",
    ]

    /// A short name to log for a place found on the map: one of your own stations if its name is
    /// in there ("Costco Gasoline" → your "Costco"), else a known brand ("Fowler's Gulf: Auto
    /// Repair" → "Gulf"), else the name up to any colon or dash.
    public static func shortName(forPlace place: String, yours: [String] = []) -> String {
        let cleaned = place.replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
        func contains(_ word: String) -> Bool {
            let w = word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !w.isEmpty else { return false }
            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: w) + "(?![\\p{L}\\p{N}])"
            return cleaned.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
        if let mine = yours.filter(contains).max(by: { $0.count < $1.count }) {
            return mine.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let brand = brands.first(where: contains) { return brand }
        var short = cleaned
        for cut in [":", " - ", " \u{2013} ", " \u{2014} ", " | ", " ("] {
            if let r = short.range(of: cut) { short = String(short[..<r.lowerBound]) }
        }
        short = short.trimmingCharacters(in: .whitespacesAndNewlines)
        return short.isEmpty ? cleaned : short
    }
}
