import Foundation

/// "Do this job every N miles or M months, whichever comes first."
public struct ServiceReminder: Codable, Identifiable, Hashable, Sendable {
    public static let defaultMiles: Double = 5_000
    public static let defaultMonths = 12

    public var id: UUID
    public var vehicleID: UUID
    /// The service item this tracks, matched (ignoring case) against logged service items.
    public var item: String
    /// nil = don't track by distance.
    public var intervalMiles: Double?
    /// nil = don't track by time.
    public var intervalMonths: Int?
    public var modifiedAt: Date

    public init(id: UUID = UUID(), vehicleID: UUID, item: String = "Engine Oil",
                intervalMiles: Double? = ServiceReminder.defaultMiles,
                intervalMonths: Int? = ServiceReminder.defaultMonths, modifiedAt: Date = .now) {
        self.id = id
        self.vehicleID = vehicleID
        self.item = item
        self.intervalMiles = intervalMiles
        self.intervalMonths = intervalMonths
        self.modifiedAt = modifiedAt
    }

    /// "Every 5,000 mi or 12 months"
    public var intervalDescription: String {
        var parts: [String] = []
        if let m = intervalMiles { parts.append("\(m.formatted(.number.precision(.fractionLength(0)))) mi") }
        if let t = intervalMonths { parts.append(t == 1 ? "1 month" : "\(t) months") }
        return parts.isEmpty ? "No interval set" : "Every " + parts.joined(separator: " or ")
    }

    /// Works out where this reminder stands.
    /// - Parameters:
    ///   - milesPerDay: recent driving rate, used to estimate when the mileage interval will be reached.
    public func status(services: [ServiceRecord], currentOdometer: Double?, milesPerDay: Double?,
                       now: Date = .now, calendar: Calendar = .current) -> ReminderStatus {
        let key = item.lowercased()
        let last = services
            .filter { $0.items.contains { $0.lowercased() == key } }
            .max { $0.date < $1.date }
        guard let last else { return ReminderStatus(level: .notLogged) }

        var status = ReminderStatus(level: .ok, lastDate: last.date, lastOdometer: last.odometer)
        var fractions: [Double] = []
        var dates: [Date] = []

        if let months = intervalMonths, months > 0,
           let due = calendar.date(byAdding: .month, value: months, to: last.date) {
            status.dueDate = due
            dates.append(due)
            fractions.append(now.timeIntervalSince(last.date) / due.timeIntervalSince(last.date))
        }
        if let miles = intervalMiles, miles > 0, let lastOdo = last.odometer, let current = currentOdometer {
            let driven = max(current - lastOdo, 0)
            status.milesLeft = miles - driven
            fractions.append(driven / miles)
            if let rate = milesPerDay, rate > 0 {
                let estimated = now.addingTimeInterval(max(miles - driven, 0) / rate * 86_400)
                status.estimatedMilesDate = estimated
                dates.append(estimated)
            }
        }
        status.progress = fractions.max()
        status.nextDate = dates.min()

        let overdueByMiles = (status.milesLeft ?? 1) <= 0
        let overdueByTime = status.dueDate.map { $0 <= now } ?? false
        let soonMiles = status.milesLeft.map { $0 <= max(500, (intervalMiles ?? 0) * 0.1) } ?? false
        let soonTime = status.nextDate.map { $0.timeIntervalSince(now) <= 30 * 86_400 } ?? false
        if overdueByMiles || overdueByTime {
            status.level = .overdue
        } else if soonMiles || soonTime {
            status.level = .soon
        }
        return status
    }
}

public struct ReminderStatus: Hashable, Sendable {
    public enum Level: Int, Comparable, Sendable {
        case ok, notLogged, soon, overdue
        public static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }
    }

    public var level: Level
    public var lastDate: Date?
    public var lastOdometer: Double?
    /// Calendar due date from the time interval.
    public var dueDate: Date?
    /// Miles until due; negative when overdue.
    public var milesLeft: Double?
    /// When the mileage interval will probably be reached, at the recent driving rate.
    public var estimatedMilesDate: Date?
    /// The earlier of `dueDate` and `estimatedMilesDate`.
    public var nextDate: Date?
    /// How much of the interval is used up (1 = due), by whichever measure is further along.
    public var progress: Double?

    public init(level: Level, lastDate: Date? = nil, lastOdometer: Double? = nil) {
        self.level = level
        self.lastDate = lastDate
        self.lastOdometer = lastOdometer
    }

    public var needsAttention: Bool { level == .soon || level == .overdue }
}

extension Economy {
    /// Average miles driven per day over roughly the last six months of fill-ups.
    /// nil when there isn't enough recent history to tell.
    public static func milesPerDay(_ entries: [FuelEntry], now: Date = .now) -> Double? {
        let recent = entries.filter { $0.date >= now.addingTimeInterval(-183 * 86_400) && $0.date <= now }
        guard let first = recent.min(by: { $0.date < $1.date }),
              let last = recent.max(by: { $0.date < $1.date }) else { return nil }
        let days = last.date.timeIntervalSince(first.date) / 86_400
        let miles = last.odometer - first.odometer
        guard days >= 14, miles > 0 else { return nil }
        return miles / days
    }
}
