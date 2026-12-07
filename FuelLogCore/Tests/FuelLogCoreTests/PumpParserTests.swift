import Foundation
import Testing
@testable import FuelLogCore

private func expect(_ r: PumpReading, _ g: Double, _ p: Double, _ t: Double,
                    sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(r.verified, sourceLocation: sourceLocation)
    #expect(r.gallons == g, sourceLocation: sourceLocation)
    #expect(r.pricePerGallon == p, sourceLocation: sourceLocation)
    #expect(r.total == t, sourceLocation: sourceLocation)
}

@Test func classicPumpDisplay() {
    expect(PumpParser.parse("""
    TOTAL SALE
    $ 36.27
    GALLONS
    11.338
    PRICE PER GALLON
    3.199
    """), 11.338, 3.199, 36.27)
}

@Test func priceWithSmallNineTenths() {
    // The 9/10 is printed small, and the reader often drops it or reads it apart.
    expect(PumpParser.parse("""
    SALE 36.27
    GALLONS 11.338
    PRICE 3.19 9/10
    """), 11.338, 3.199, 36.27)
    expect(PumpParser.parse("""
    36.27
    11.338
    3.19
    """), 11.338, 3.199, 36.27)
}

@Test func strayNumbersAreIgnored() {
    // Pump number, octane, a rewards discount and the other grades' prices.
    expect(PumpParser.parse("""
    PUMP 7
    UNLEADED 87
    PLUS 89 3.499
    PREMIUM 93 3.799
    $1.00 OFF WITH REWARDS
    TOTAL 47.21
    GALLONS 14.758
    REGULAR 3.199
    """), 14.758, 3.199, 47.21)
}

@Test func lostDecimalPointsOnSegmentDisplays() {
    expect(PumpParser.parse("""
    3627
    11338
    3199
    """), 11.338, 3.199, 36.27)
}

@Test func misreadLetters() {
    // O for 0, S for 5, B for 8, and a comma decimal.
    expect(PumpParser.parse("""
    TOTAL $4O.S7
    GAL 12,B44
    PRICE 3.159
    """), 12.844, 3.159, 40.57)
}

@Test func receipt() {
    expect(PumpParser.parse("""
    COSTCO WHOLESALE #1022
    PUMP# 05
    UNLEADED
    GALLONS: 13.452
    PRICE/GAL: $2.899
    FUEL TOTAL: $39.00
    VISA ************1234
    AUTH #: 093321
    THANK YOU
    """), 13.452, 2.899, 39.00)
}

@Test func truckFillUpWithLargeTotal() {
    expect(PumpParser.parse("""
    $ 112.47
    32.144 GAL
    3.499 /GAL
    """), 32.144, 3.499, 112.47)
}

@Test func labelsAboveNumbersUsePositions() {
    // Two numbers that both "add up" with the right price; the boxes decide which is which.
    let lines = [
        ScannedLine(["SALE"], box: CGRect(x: 0.1, y: 0.10, width: 0.3, height: 0.05)),
        ScannedLine(["20.00"], box: CGRect(x: 0.1, y: 0.16, width: 0.3, height: 0.08)),
        ScannedLine(["GALLONS"], box: CGRect(x: 0.1, y: 0.30, width: 0.3, height: 0.05)),
        ScannedLine(["6.252"], box: CGRect(x: 0.1, y: 0.36, width: 0.3, height: 0.08)),
        ScannedLine(["PRICE"], box: CGRect(x: 0.1, y: 0.50, width: 0.3, height: 0.05)),
        ScannedLine(["3.199"], box: CGRect(x: 0.1, y: 0.56, width: 0.3, height: 0.08)),
    ]
    expect(PumpParser.parse(lines), 6.252, 3.199, 20.00)
}

@Test func alternativeReadingsAreTried() {
    // The best guess for the gallons line is wrong; the second guess is right.
    let lines = [
        ScannedLine(["TOTAL $36.27"]),
        ScannedLine(["GAL 11.388", "GAL 11.338"]),
        ScannedLine(["PRICE 3.199"]),
    ]
    expect(PumpParser.parse(lines), 11.338, 3.199, 36.27)
}

@Test func nothingAddsUpFillsNothing() {
    let r = PumpParser.parse("""
    GALLONS 11.338
    TOTAL 99.99
    """)
    #expect(!r.verified)
    #expect(r.isEmpty)
}

@Test func unrelatedPhotoGivesNothing() {
    let r = PumpParser.parse("""
    STOP
    SPEED LIMIT 35
    """)
    #expect(r.isEmpty || !r.verified)
    #expect(r.gallons == nil && r.total == nil)
}

@Test func segmentMisreadCosts() {
    #expect(PumpParser.misreadCost(truth: "3627", read: "3621") == 0.5)   // 7 lost its top bar
    #expect(PumpParser.misreadCost(truth: "11338", read: "1338") == 0.5)  // a thin 1 missed
    #expect(PumpParser.misreadCost(truth: "11318", read: "11338") == 1)   // 1 read as 3: unusual
    #expect(PumpParser.misreadCost(truth: "3627", read: "3627") == 0)
}
