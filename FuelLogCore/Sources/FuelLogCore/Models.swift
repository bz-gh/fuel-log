import Foundation

public struct Vehicle: Codable, Identifiable, Hashable, Sendable {
    public enum Status: String, Codable, CaseIterable, Sendable {
        case active, rental, sold

        public var sectionTitle: String {
            switch self {
            case .active: "My Vehicles"
            case .rental: "Rentals"
            case .sold: "Sold"
            }
        }
    }

    public var id: UUID
    /// Make and model, e.g. "Toyota Tacoma".
    public var name: String
    public var year: Int?
    public var status: Status
    public var notes: String
    /// Original vehicle name from an imported file; used to avoid duplicates on re-import.
    public var importKey: String?
    public var modifiedAt: Date

    public init(id: UUID = UUID(), name: String, year: Int? = nil, status: Status = .active,
                notes: String = "", importKey: String? = nil, modifiedAt: Date = .now) {
        self.id = id
        self.name = name
        self.year = year
        self.status = status
        self.notes = notes
        self.importKey = importKey
        self.modifiedAt = modifiedAt
    }

    public var displayName: String {
        guard let year else { return name }
        return "\(year) \(name)"
    }
}

public struct FuelEntry: Codable, Identifiable, Hashable, Sendable {
    public enum Fill: String, Codable, CaseIterable, Sendable {
        case full, partial
    }

    public var id: UUID
    public var vehicleID: UUID
    public var date: Date
    public var odometer: Double
    public var gallons: Double
    public var pricePerGallon: Double?
    public var totalCost: Double?
    public var fill: Fill
    /// A previous fill-up wasn't logged, so the distance since the last entry can't be trusted.
    public var missedPrevious: Bool
    /// What the car's trip computer reported for this tank.
    public var dashboardMPG: Double?
    public var octane: Int?
    public var station: String
    public var paymentType: String
    public var notes: String
    public var importKey: String?
    public var modifiedAt: Date

    public init(id: UUID = UUID(), vehicleID: UUID, date: Date = .now, odometer: Double = 0,
                gallons: Double = 0, pricePerGallon: Double? = nil, totalCost: Double? = nil,
                fill: Fill = .full, missedPrevious: Bool = false, dashboardMPG: Double? = nil,
                octane: Int? = nil, station: String = "", paymentType: String = "",
                notes: String = "", importKey: String? = nil, modifiedAt: Date = .now) {
        self.id = id
        self.vehicleID = vehicleID
        self.date = date
        self.odometer = odometer
        self.gallons = gallons
        self.pricePerGallon = pricePerGallon
        self.totalCost = totalCost
        self.fill = fill
        self.missedPrevious = missedPrevious
        self.dashboardMPG = dashboardMPG
        self.octane = octane
        self.station = station
        self.paymentType = paymentType
        self.notes = notes
        self.importKey = importKey
        self.modifiedAt = modifiedAt
    }

    /// Total paid, falling back to price × gallons.
    public var cost: Double? {
        totalCost ?? pricePerGallon.map { $0 * gallons }
    }
}

public struct ServiceRecord: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var vehicleID: UUID
    public var date: Date
    public var odometer: Double?
    public var cost: Double?
    public var items: [String]
    public var location: String
    public var notes: String
    public var importKey: String?
    public var modifiedAt: Date

    public init(id: UUID = UUID(), vehicleID: UUID, date: Date = .now, odometer: Double? = nil,
                cost: Double? = nil, items: [String] = [], location: String = "", notes: String = "",
                importKey: String? = nil, modifiedAt: Date = .now) {
        self.id = id
        self.vehicleID = vehicleID
        self.date = date
        self.odometer = odometer
        self.cost = cost
        self.items = items
        self.location = location
        self.notes = notes
        self.importKey = importKey
        self.modifiedAt = modifiedAt
    }
}
