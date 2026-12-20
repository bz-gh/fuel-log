import Foundation

/// What one fill-up did for its car: shown right after saving it.
public struct FillUpSummary: Sendable {
    public enum Kind: Sendable, Equatable {
        /// A full fill-up that closes a tank: real MPG is known.
        case tank
        /// A partial fill-up; its gallons count toward the next full tank.
        case partial
        /// Marked "missed the last fill-up": the MPG count starts over here.
        case restarted
        /// The car's first fill-up, or a full one with nothing to measure from (after a missed
        /// partial). The next full fill-up gives MPG.
        case starting
    }

    public var kind: Kind
    public var entry: FuelEntry
    /// This tank, for `.tank`.
    public var tank: TankResult?
    /// The tank before this one (by odometer), and when it was filled.
    public var previousTank: TankResult?
    public var previousTankDate: Date?
    /// Distance-weighted MPG over every tank of this car, this one included.
    public var averageMPG: Double?
    public var tankCount = 0
    /// Best of at least three tanks.
    public var isBestTank = false
    /// Partial fill-ups that went into this tank.
    public var partialsInTank = 0
    /// What the fuel for this tank cost; nil if any of its fill-ups has no price.
    public var tankCost: Double?
    /// Since the fill-up before this one. Nil after a missed fill-up, where it would mislead.
    public var milesSinceLast: Double?
    public var daysSinceLast: Int?
    /// The last earlier fill-up with a price.
    public var previousPrice: Double?
    /// For a partial fill-up: miles and gallons so far in the open tank, if it has a start.
    public var openTankMiles: Double?
    public var openTankGallons: Double = 0

    public var costPerMile: Double? {
        guard let tankCost, let tank, tank.distance > 0 else { return nil }
        return tankCost / tank.distance
    }

    /// Real MPG change against the previous tank.
    public var mpgChange: Double? {
        guard let tank, let previousTank else { return nil }
        return tank.mpg - previousTank.mpg
    }

    public var mpgChangePercent: Double? {
        guard let change = mpgChange, let previousTank, previousTank.mpg > 0 else { return nil }
        return change / previousTank.mpg * 100
    }

    public var priceChange: Double? {
        guard let p = entry.pricePerGallon, let previousPrice else { return nil }
        return p - previousPrice
    }

    /// Builds the summary for the fill-up with this ID among one car's fill-ups.
    public init?(entryID: UUID, in entries: [FuelEntry], now: Date = .now) {
        let sorted = entries.sorted { ($0.odometer, $0.date) < ($1.odometer, $1.date) }
        guard let index = sorted.firstIndex(where: { $0.id == entryID }) else { return nil }
        let entry = sorted[index]
        self.entry = entry
        let tanks = Economy.tanks(entries)

        // Walk the log the way Economy.tanks does, keeping this tank's fill-ups.
        var baseline: Double?
        var members: [FuelEntry] = []
        for e in sorted[...index] {
            if e.missedPrevious {
                if e.id == entryID { break }
                baseline = e.fill == .full ? e.odometer : nil
                members = []
                continue
            }
            members.append(e)
            if e.id == entryID { break }
            if e.fill == .full {
                baseline = e.odometer
                members = []
            }
        }

        if entry.missedPrevious {
            kind = .restarted
        } else if let tank = tanks[entry.id] {
            kind = .tank
            self.tank = tank
            partialsInTank = members.count - 1
            let costs = members.map(\.cost)
            tankCost = costs.contains(where: { $0 == nil }) ? nil : costs.reduce(0) { $0 + ($1 ?? 0) }
        } else if entry.fill == .partial {
            kind = .partial
            openTankGallons = members.reduce(0) { $0 + $1.gallons }
            openTankMiles = baseline.map { entry.odometer - $0 }
        } else {
            kind = .starting
        }

        // Every tank, in odometer order.
        let ordered = sorted.compactMap { e in tanks[e.id].map { (entry: e, tank: $0) } }
        tankCount = ordered.count
        if let i = ordered.firstIndex(where: { $0.entry.id == entryID }), i > 0 {
            previousTank = ordered[i - 1].tank
            previousTankDate = ordered[i - 1].entry.date
        } else if kind != .tank, let last = ordered.last(where: { $0.entry.odometer < entry.odometer }) {
            previousTank = last.tank
            previousTankDate = last.entry.date
        }
        let distance = ordered.reduce(0) { $0 + $1.tank.distance }
        let gallons = ordered.reduce(0) { $0 + $1.tank.gallons }
        averageMPG = gallons > 0 ? distance / gallons : nil
        if let tank, ordered.count >= 3 {
            isBestTank = ordered.allSatisfy { $0.tank.mpg <= tank.mpg }
        }

        if index > 0, !entry.missedPrevious {
            let previous = sorted[index - 1]
            milesSinceLast = entry.odometer - previous.odometer
            daysSinceLast = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: previous.date),
                                                            to: Calendar.current.startOfDay(for: entry.date)).day
        }
        previousPrice = sorted[..<index].last(where: { $0.pricePerGallon != nil })?.pricePerGallon
    }
}
