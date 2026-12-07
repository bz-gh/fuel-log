import Foundation
import Testing
import CoreGraphics
@testable import FuelLogCore

// Values and colours not used while tuning. Counts how many read correctly, and requires that
// none read wrongly.
@Test func holdoutPumps() async throws {
    let cases: [(String, String, String, Bool, Double, Double, Double)] = [
        ("58.88", "14.507", "4.05", true, 14.507, 4.059, 58.88),
        ("23.19", "8.000", "2.89", true, 8.0, 2.899, 23.19),
        ("72.72", "19.873", "3.65", true, 19.873, 3.659, 72.72),
        ("27.10", "5.212", "5.19", true, 5.212, 5.199, 27.10),
        ("72.96", "23.618", "3.089", false, 23.618, 3.089, 72.96),
        ("39.42", "10.404", "3.789", false, 10.404, 3.789, 39.42),
    ]
    var right = 0, wrong = 0
    for (i, c) in cases.enumerated() {
        var pump = Pump(total: c.0, gallons: c.1, price: c.2, tenth: c.3)
        if i % 2 == 1 {
            pump.lcdBackground = CGColor(red: 0.04, green: 0.05, blue: 0.05, alpha: 1)
            pump.digitColor = CGColor(red: 0.3, green: 1, blue: 0.4, alpha: 1)
        }
        if i == 2 { pump.glare = true }
        if i == 3 { pump.tilt = -3 }
        let (r, lines) = try await PumpScanner.scan(pump.render())
        if r.verified, r.gallons == c.4, r.pricePerGallon == c.5, r.total == c.6 { right += 1 }
        else if !r.isEmpty { wrong += 1; print("WRONG", c, r, lines.map(\.candidates)) }
        else { print("missed", c.1) }
    }
    print("holdout: \(right) right, \(wrong) wrong, \(cases.count - right - wrong) not read")
    #expect(wrong == 0)
}

/// A larger random batch, fixed seed: the rule that matters is zero wrong answers.
@Test func randomBatchNeverWrong() async throws {
    var rng = SeededRandom(seed: 20261207)
    var right = 0, wrong = 0, missed = 0
    for i in 0..<48 {
        let g = Double(Int.random(in: 4_000...26_000, using: &rng)) / 1000
        let pCents = Int.random(in: 259...529, using: &rng)
        let tenth = Bool.random(using: &rng)
        let p = tenth ? Double(pCents * 10 + 9) / 1000 : Double(pCents * 10 + Int.random(in: 0...9, using: &rng)) / 1000
        let t = (g * p * 100).rounded() / 100
        let gs = String(format: "%.3f", g), ts = String(format: "%.2f", t)
        let image: CGImage
        if i % 4 == 3 {
            image = receipt(["FUEL STOP #\(Int.random(in: 10...999, using: &rng))", "PUMP \(i % 12 + 1)",
                             "GALLONS     \(gs)", "PRICE/GAL   $\(String(format: "%.3f", p))", "TOTAL       $\(ts)",
                             "VISA ****\(Int.random(in: 1000...9999, using: &rng))"])
        } else {
            var pump = Pump(total: ts, gallons: gs, price: tenth ? String(format: "%.2f", Double(pCents) / 100) : String(format: "%.3f", p),
                            tenth: tenth)
            if Bool.random(using: &rng) {
                pump.lcdBackground = CGColor(red: 0.04, green: 0.05, blue: 0.05, alpha: 1)
                pump.digitColor = CGColor(red: 1, green: 0.6, blue: 0.2, alpha: 1)
            }
            pump.glare = Int.random(in: 0...3, using: &rng) == 0
            pump.tilt = CGFloat(Int.random(in: -4...4, using: &rng))
            pump.thickness = [0.12, 0.16, 0.2][Int.random(in: 0...2, using: &rng)]
            image = pump.render()
        }
        let (r, lines) = try await PumpScanner.scan(image)
        let kind = i % 4 == 3 ? "receipt" : "pump"
        if r.verified, r.gallons == g, r.pricePerGallon == p, r.total == t { right += 1; print("ok", kind) }
        else if r.isEmpty { missed += 1; print("missed", kind) }
        else { wrong += 1; print("WRONG", kind, gs, p, ts, r, lines.map(\.candidates)) }
    }
    print("random batch: \(right) right, \(wrong) wrong, \(missed) not read")
    #expect(wrong == 0)
}

struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
