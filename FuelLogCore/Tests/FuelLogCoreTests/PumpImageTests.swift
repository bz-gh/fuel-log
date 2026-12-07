import Foundation
import Testing
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
@testable import FuelLogCore

// End-to-end checks: draw a pump display or receipt, run Apple's text recognition on it, and
// check the numbers that come out. Without real photos these stand in for the shapes that matter:
// segmented LCD digits, a small 9/10, glare, a slight tilt, stray numbers, printed receipts.

private enum Draw {
    static let size = CGSize(width: 1200, height: 1600)

    static func context(_ bg: CGColor) -> CGContext {
        let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(bg)
        ctx.fill(CGRect(origin: .zero, size: size))
        // Draw with a top-left origin, like a page.
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        return ctx
    }

    static func text(_ s: String, at p: CGPoint, size: CGFloat, color: CGColor, in ctx: CGContext,
                     font: String = "Helvetica-Bold") {
        let f = CTFontCreateWithName(font as CFString, size, nil)
        let attr = NSAttributedString(string: s, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): f,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ])
        let line = CTLineCreateWithAttributedString(attr)
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.translateBy(x: p.x, y: p.y + size)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    /// Seven-segment digits, like an LCD pump display. Returns the width drawn.
    @discardableResult
    static func segments(_ s: String, at origin: CGPoint, height h: CGFloat, color: CGColor, in ctx: CGContext,
                         thickness: CGFloat = 0.16) -> CGFloat {
        let map: [Character: String] = ["0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc",
                                        "5": "afgcd", "6": "afgedc", "7": "abc", "8": "abcdefg", "9": "abfgcd"]
        let w = h * 0.55, t = h * thickness, gap = h * 0.015
        var x = origin.x
        ctx.setFillColor(color)
        for ch in s {
            if ch == "." {
                ctx.fill(CGRect(x: x - w * 0.12, y: origin.y + h - t, width: t, height: t))
                continue
            }
            if ch == " " { x += w * 0.6; continue }
            let on = map[ch] ?? ""
            let y = origin.y
            let rects: [Character: CGRect] = [
                "a": CGRect(x: x + t, y: y, width: w - 2 * t, height: t),
                "b": CGRect(x: x + w - t, y: y + t + gap, width: t, height: h / 2 - t - 2 * gap),
                "c": CGRect(x: x + w - t, y: y + h / 2 + gap, width: t, height: h / 2 - t - 2 * gap),
                "d": CGRect(x: x + t, y: y + h - t, width: w - 2 * t, height: t),
                "e": CGRect(x: x, y: y + h / 2 + gap, width: t, height: h / 2 - t - 2 * gap),
                "f": CGRect(x: x, y: y + t + gap, width: t, height: h / 2 - t - 2 * gap),
                "g": CGRect(x: x + t, y: y + h / 2 - t / 2, width: w - 2 * t, height: t),
            ]
            for seg in on { ctx.fill(rects[seg]!) }
            x += w * 1.3
        }
        return x - origin.x
    }

    static func image(_ ctx: CGContext) -> CGImage { ctx.makeImage()! }

    static func save(_ image: CGImage, _ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["PUMP_IMAGES"] else { return }
        let url = URL(fileURLWithPath: dir).appending(path: name + ".png")
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
}

struct Pump {
    var total = "36.27", gallons = "11.338", price = "3.19", tenth = true
    var lcdBackground = CGColor(red: 0.72, green: 0.78, blue: 0.70, alpha: 1)
    var digitColor = CGColor(red: 0.08, green: 0.1, blue: 0.08, alpha: 1)
    var glare = false
    var tilt: CGFloat = 0
    var strays = true
    /// Stroke width as a fraction of digit height: real pump LCDs are around 0.15–0.2.
    var thickness: CGFloat = 0.16

    func render() -> CGImage {
        let ctx = Draw.context(CGColor(red: 0.18, green: 0.2, blue: 0.24, alpha: 1))
        if tilt != 0 {
            ctx.translateBy(x: Draw.size.width / 2, y: Draw.size.height / 2)
            ctx.rotate(by: tilt * .pi / 180)
            ctx.translateBy(x: -Draw.size.width / 2, y: -Draw.size.height / 2)
        }
        let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
        if strays {
            Draw.text("PUMP 7", at: CGPoint(x: 80, y: 60), size: 44, color: white, in: ctx)
            Draw.text("$1.00 OFF WITH REWARDS", at: CGPoint(x: 80, y: 1380), size: 36, color: white, in: ctx)
            Draw.text("PREMIUM 93  3.799", at: CGPoint(x: 80, y: 1450), size: 36, color: white, in: ctx)
        }
        let rows: [(String, String, Bool)] = [("TOTAL SALE $", total, false), ("GALLONS", gallons, false),
                                               ("PRICE PER GALLON", price, tenth)]
        for (i, row) in rows.enumerated() {
            let top = 180 + CGFloat(i) * 380
            Draw.text(row.0, at: CGPoint(x: 120, y: top), size: 40, color: white, in: ctx)
            ctx.setFillColor(lcdBackground)
            ctx.fill(CGRect(x: 100, y: top + 60, width: 1000, height: 250))
            let w = Draw.segments(row.1, at: CGPoint(x: 160, y: top + 95), height: 180, color: digitColor, in: ctx,
                                  thickness: thickness)
            if row.2 {
                // The small 9 with a /10 under it.
                Draw.segments("9", at: CGPoint(x: 160 + w + 10, y: top + 95), height: 90, color: digitColor, in: ctx,
                              thickness: thickness)
                Draw.text("10", at: CGPoint(x: 160 + w + 14, y: top + 200), size: 34, color: digitColor, in: ctx)
            }
        }
        if glare {
            let colors = [CGColor(red: 1, green: 1, blue: 1, alpha: 0.55), CGColor(red: 1, green: 1, blue: 1, alpha: 0)]
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: [0, 1])!
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: 820, y: 640), startRadius: 0,
                                   endCenter: CGPoint(x: 820, y: 640), endRadius: 260, options: [])
        }
        return Draw.image(ctx)
    }
}

func receipt(_ lines: [String]) -> CGImage {
    let ctx = Draw.context(CGColor(red: 0.97, green: 0.96, blue: 0.93, alpha: 1))
    let ink = CGColor(red: 0.15, green: 0.15, blue: 0.18, alpha: 1)
    for (i, line) in lines.enumerated() {
        Draw.text(line, at: CGPoint(x: 120, y: 120 + CGFloat(i) * 70), size: 42, color: ink, in: ctx, font: "Courier-Bold")
    }
    return Draw.image(ctx)
}

private func check(_ image: CGImage, name: String, _ g: Double, _ p: Double, _ t: Double,
                   sourceLocation: SourceLocation = #_sourceLocation) async throws {
    Draw.save(image, name)
    let (r, lines) = try await PumpScanner.scan(image)
    if !r.verified || r.gallons != g || r.pricePerGallon != p || r.total != t {
        print("[\(name)] read:", lines.map { $0.candidates }, "→", r)
    }
    #expect(r.verified, "\(name)", sourceLocation: sourceLocation)
    #expect(r.gallons == g, "\(name)", sourceLocation: sourceLocation)
    #expect(r.pricePerGallon == p, "\(name)", sourceLocation: sourceLocation)
    #expect(r.total == t, "\(name)", sourceLocation: sourceLocation)
}

@Test func scansSegmentPump() async throws {
    try await check(Pump().render(), name: "pump-basic", 11.338, 3.199, 36.27)
}

@Test func scansPumpWithGlareAndTilt() async throws {
    try await check(Pump(glare: true, tilt: 4).render(), name: "pump-glare-tilt", 11.338, 3.199, 36.27)
}

@Test func scansBacklitPumpWithoutTenths() async throws {
    let pump = Pump(total: "52.80", gallons: "16.000", price: "3.300", tenth: false,
                    lcdBackground: CGColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1),
                    digitColor: CGColor(red: 1, green: 0.55, blue: 0.1, alpha: 1))
    try await check(pump.render(), name: "pump-backlit", 16.0, 3.3, 52.80)
}

@Test func scansTruckFillUp() async throws {
    try await check(Pump(total: "112.47", gallons: "32.144", price: "3.49").render(), name: "pump-truck", 32.144, 3.499, 112.47)
}

@Test func scansReceipt() async throws {
    let image = receipt([
        "COSTCO WHOLESALE #1022",
        "PUMP# 05      UNLEADED",
        "",
        "GALLONS:        13.452",
        "PRICE/GAL:     $2.899",
        "FUEL TOTAL:    $39.00",
        "",
        "VISA ************1234",
        "AUTH #: 093321",
        "12/07/26  16:22",
    ])
    try await check(image, name: "receipt-costco", 13.452, 2.899, 39.00)
}

@Test func scansReceiptWithDifferentLayout() async throws {
    let image = receipt([
        "SHELL 57442381",
        "PUMP 3  REGULAR",
        "12.031 G @ 3.659/G",
        "FUEL           44.02",
        "TOTAL      $   44.02",
        "MASTERCARD  44.02",
    ])
    try await check(image, name: "receipt-shell", 12.031, 3.659, 44.02)
}

/// Thin, broken strokes: reading may fail, but must never fill in a wrong number.
@Test func harshDisplayNeverGivesWrongNumbers() async throws {
    for (name, pump) in [("pump-harsh-thin", Pump(total: "112.47", gallons: "32.144", price: "3.49", thickness: 0.09)),
                         ("pump-harsh-glare", Pump(glare: true, tilt: 6, thickness: 0.1))] {
        Draw.save(pump.render(), name)
        let r = try await PumpScanner.read(pump.render())
        let truth = name == "pump-harsh-thin" ? (32.144, 3.499, 112.47) : (11.338, 3.199, 36.27)
        if let g = r.gallons { #expect(g == truth.0, "\(name) gallons \(g)") }
        if let p = r.pricePerGallon { #expect(p == truth.1, "\(name) price \(p)") }
        if let t = r.total { #expect(t == truth.2, "\(name) total \(t)") }
        print("[\(name)]", r)
    }
}
