import Foundation

/// Fuel economy for one tank: the distance and fuel between two full fill-ups.
public struct TankResult: Hashable, Sendable {
    public let entryID: UUID
    public let distance: Double
    public let gallons: Double
    public let mpg: Double
    public let dashboardMPG: Double?

    /// How far the trip computer was off, in MPG (positive = dashboard reads high).
    public var dashboardDelta: Double? { dashboardMPG.map { $0 - mpg } }

    /// How far the trip computer was off, as a percent of the real MPG.
    public var dashboardErrorPercent: Double? { dashboardMPG.map { ($0 - mpg) / mpg * 100 } }
}

public struct EconomySummary: Hashable, Sendable {
    public var fillUps = 0
    public var tanks = 0
    public var averageMPG: Double?
    public var bestMPG: Double?
    public var worstMPG: Double?
    public var distanceLogged: Double = 0
    public var totalGallons: Double = 0
    public var totalCost: Double = 0
    public var costPerMile: Double?
    /// Tanks that have a dashboard reading.
    public var dashboardTanks = 0
    /// The car's own figure over those tanks (distance ÷ the fuel the car thinks it used).
    public var dashboardAverageMPG: Double?
    /// Real MPG over the same tanks, so the two compare like for like.
    public var realMPGForDashboardTanks: Double?

    public var dashboardErrorPercent: Double? {
        guard let dash = dashboardAverageMPG, let real = realMPGForDashboardTanks, real > 0 else { return nil }
        return (dash - real) / real * 100
    }
}

public enum Economy {
    /// Calculates MPG for every full fill-up that closes a measurable tank.
    ///
    /// Gallons from partial fill-ups are carried into the next full fill-up. An entry marked
    /// `missedPrevious` restarts the calculation: a full fill-up becomes the new baseline,
    /// a partial one leaves no baseline until the next full fill-up.
    public static func tanks(_ entries: [FuelEntry]) -> [UUID: TankResult] {
        let sorted = entries.sorted { ($0.odometer, $0.date) < ($1.odometer, $1.date) }
        var results: [UUID: TankResult] = [:]
        var baseline: Double?
        var gallons = 0.0

        for entry in sorted {
            if entry.missedPrevious {
                baseline = entry.fill == .full ? entry.odometer : nil
                gallons = 0
                continue
            }
            gallons += entry.gallons
            guard entry.fill == .full else { continue }
            if let baseline, entry.odometer > baseline, gallons > 0 {
                let distance = entry.odometer - baseline
                results[entry.id] = TankResult(entryID: entry.id, distance: distance, gallons: gallons,
                                               mpg: distance / gallons, dashboardMPG: entry.dashboardMPG)
            }
            baseline = entry.odometer
            gallons = 0
        }
        return results
    }

    public static func summary(_ entries: [FuelEntry], tanks: [UUID: TankResult]? = nil) -> EconomySummary {
        let tanks = tanks ?? self.tanks(entries)
        var s = EconomySummary()
        s.fillUps = entries.count
        s.tanks = tanks.count
        s.totalGallons = entries.reduce(0) { $0 + $1.gallons }
        s.totalCost = entries.reduce(0) { $0 + ($1.cost ?? 0) }
        if let lo = entries.map(\.odometer).min(), let hi = entries.map(\.odometer).max() {
            s.distanceLogged = hi - lo
        }
        if s.distanceLogged > 0, s.totalCost > 0 {
            s.costPerMile = s.totalCost / s.distanceLogged
        }

        let all = Array(tanks.values)
        let distance = all.reduce(0) { $0 + $1.distance }
        let gallons = all.reduce(0) { $0 + $1.gallons }
        if gallons > 0 { s.averageMPG = distance / gallons }
        s.bestMPG = all.map(\.mpg).max()
        s.worstMPG = all.map(\.mpg).min()

        let withDash = all.filter { ($0.dashboardMPG ?? 0) > 0 }
        s.dashboardTanks = withDash.count
        if !withDash.isEmpty {
            let d = withDash.reduce(0) { $0 + $1.distance }
            let realGallons = withDash.reduce(0) { $0 + $1.gallons }
            let dashGallons = withDash.reduce(0) { $0 + $1.distance / $1.dashboardMPG! }
            s.realMPGForDashboardTanks = d / realGallons
            s.dashboardAverageMPG = d / dashGallons
        }
        return s
    }
}
