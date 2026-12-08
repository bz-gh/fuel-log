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
    /// Vehicle identification number. Optional so records saved before it existed still load.
    public var vin: String?
    /// Names the car's photo file (`Photos/<photoID>.jpg`). A new ID is used for every new photo,
    /// so other devices never show a stale cached picture.
    public var photoID: UUID?
    /// Original vehicle name from an imported file; used to avoid duplicates on re-import.
    public var importKey: String?
    /// Registration, insurance and specs. Optional so records saved before it existed still load.
    public var info: VehicleInfo?
    public var modifiedAt: Date

    public init(id: UUID = UUID(), name: String, year: Int? = nil, status: Status = .active,
                notes: String = "", vin: String? = nil, photoID: UUID? = nil,
                importKey: String? = nil, info: VehicleInfo? = nil, modifiedAt: Date = .now) {
        self.id = id
        self.name = name
        self.year = year
        self.status = status
        self.notes = notes
        self.vin = vin
        self.photoID = photoID
        self.importKey = importKey
        self.info = info
        self.modifiedAt = modifiedAt
    }

    public var displayName: String {
        guard let year else { return name }
        return "\(year) \(name)"
    }
}

/// Things worth having to hand about a car: registration, insurance, and the sizes and specs
/// you need at the tire shop or parts counter. Every field is optional.
public struct VehicleInfo: Codable, Hashable, Sendable {
    public var licensePlate: String?
    /// State or province on the plate.
    public var plateRegion: String?
    public var registrationExpires: Date?

    public var insuranceCompany: String?
    public var policyNumber: String?
    /// Claims or roadside line.
    public var insurancePhone: String?
    public var insuranceRenews: Date?

    public var tireSize: String?
    /// Recommended cold pressures in PSI, from the door-jamb sticker.
    public var tirePressureFront: Int?
    public var tirePressureRear: Int?
    /// e.g. "0W-20 synthetic"
    public var oilType: String?
    /// e.g. "4.8 qt"
    public var oilCapacity: String?
    /// e.g. "Premium (91+)"
    public var fuelGrade: String?
    /// e.g. 26" / 18"
    public var wiperSizes: String?
    public var paintColor: String?

    public var purchaseDate: Date?
    public var purchasePrice: Double?

    /// Pictures of the insurance card and the registration, for when someone asks to see them.
    public var insuranceCard: CardPhotos?
    public var registrationCard: CardPhotos?

    public init() {}

    /// A dated document: registration or insurance.
    public struct Renewal: Hashable, Sendable {
        public enum Kind: String, Sendable { case registration, insurance, license }
        public let kind: Kind
        public let date: Date

        public init(kind: Kind, date: Date) {
            self.kind = kind
            self.date = date
        }

        public var title: String {
            switch kind {
            case .registration: "Registration"
            case .insurance: "Insurance"
            case .license: "Driver's License"
            }
        }

        public var symbol: String {
            switch kind {
            case .registration: "doc.text.fill"
            case .insurance: "shield.lefthalf.filled"
            case .license: "person.text.rectangle.fill"
            }
        }

        /// "expires" or "renews"
        public var verb: String { kind == .insurance ? "renews" : "expires" }

        /// Whole days from today until the date (negative once it has passed).
        public func daysLeft(now: Date = .now, calendar: Calendar = .current) -> Int {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                    to: calendar.startOfDay(for: date)).day ?? 0
        }

        /// Expired, or due within a month.
        public func needsAttention(now: Date = .now) -> Bool { daysLeft(now: now) <= 30 }
    }

    public var renewals: [Renewal] {
        var out: [Renewal] = []
        if let d = registrationExpires { out.append(Renewal(kind: .registration, date: d)) }
        if let d = insuranceRenews { out.append(Renewal(kind: .insurance, date: d)) }
        return out.sorted { $0.date < $1.date }
    }

    public var hasRegistration: Bool { licensePlate != nil || plateRegion != nil || registrationExpires != nil }
    public var hasInsurance: Bool {
        insuranceCompany != nil || policyNumber != nil || insurancePhone != nil || insuranceRenews != nil
    }
    /// Every card picture, so they can be cleaned up with the vehicle.
    public var cardPhotoIDs: [UUID] { (insuranceCard?.all ?? []) + (registrationCard?.all ?? []) }
    public var hasCards: Bool { !(insuranceCard?.isEmpty ?? true) || !(registrationCard?.isEmpty ?? true) }
    public var hasSpecs: Bool {
        tireSize != nil || tirePressureFront != nil || tirePressureRear != nil || oilType != nil
            || oilCapacity != nil || fuelGrade != nil || wiperSizes != nil || paintColor != nil
    }
    public var hasPurchase: Bool { purchaseDate != nil || purchasePrice != nil }
    public var isEmpty: Bool { !hasRegistration && !hasInsurance && !hasSpecs && !hasPurchase && !hasCards }

    /// Empty strings become nil and text is trimmed, so "has" checks stay honest.
    public func cleaned() -> VehicleInfo {
        func c(_ s: String?) -> String? {
            let t = s?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return t.isEmpty ? nil : t
        }
        var i = self
        i.licensePlate = c(licensePlate)?.uppercased()
        i.plateRegion = c(plateRegion)
        i.insuranceCompany = c(insuranceCompany)
        i.policyNumber = c(policyNumber)
        i.insurancePhone = c(insurancePhone)
        i.tireSize = c(tireSize)
        i.oilType = c(oilType)
        i.oilCapacity = c(oilCapacity)
        i.fuelGrade = c(fuelGrade)
        i.wiperSizes = c(wiperSizes)
        i.paintColor = c(paintColor)
        return i
    }
}

/// The front and back of a card (license, insurance card, registration). Each names a file in
/// `Photos/`, like a vehicle photo.
public struct CardPhotos: Codable, Hashable, Sendable {
    public enum Side: String, CaseIterable, Sendable {
        case front, back
        public var title: String { self == .front ? "Front" : "Back" }
    }

    public var front: UUID?
    public var back: UUID?

    public init(front: UUID? = nil, back: UUID? = nil) {
        self.front = front
        self.back = back
    }

    public subscript(side: Side) -> UUID? {
        get { side == .front ? front : back }
        set { if side == .front { front = newValue } else { back = newValue } }
    }

    public var isEmpty: Bool { front == nil && back == nil }
    /// The pictures there are, front first.
    public var all: [UUID] { [front, back].compactMap { $0 } }
}

/// Someone who drives your cars, with their license details to hand.
public struct Driver: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var dateOfBirth: Date?
    public var licenseNumber: String?
    /// State or province that issued the license.
    public var licenseRegion: String?
    /// e.g. "C", "D", "M"
    public var licenseClass: String?
    public var licenseIssued: Date?
    public var licenseExpires: Date?
    /// Restrictions and endorsements, e.g. "Corrective lenses".
    public var restrictions: String?
    public var phone: String?
    public var notes: String
    public var licensePhotos: CardPhotos?
    public var modifiedAt: Date

    public init(id: UUID = UUID(), name: String = "", dateOfBirth: Date? = nil, licenseNumber: String? = nil,
                licenseRegion: String? = nil, licenseClass: String? = nil, licenseIssued: Date? = nil,
                licenseExpires: Date? = nil, restrictions: String? = nil, phone: String? = nil,
                notes: String = "", licensePhotos: CardPhotos? = nil, modifiedAt: Date = .now) {
        self.id = id
        self.name = name
        self.dateOfBirth = dateOfBirth
        self.licenseNumber = licenseNumber
        self.licenseRegion = licenseRegion
        self.licenseClass = licenseClass
        self.licenseIssued = licenseIssued
        self.licenseExpires = licenseExpires
        self.restrictions = restrictions
        self.phone = phone
        self.notes = notes
        self.licensePhotos = licensePhotos
        self.modifiedAt = modifiedAt
    }

    public var displayName: String {
        let t = name.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "Driver" : t
    }

    /// "JS" for Jane Smith.
    public var initials: String {
        let words = displayName.split(separator: " ")
        let letters = (words.count > 1 ? [words.first!, words.last!] : Array(words.prefix(1))).compactMap(\.first)
        return String(letters).uppercased()
    }

    public var licenseRenewal: VehicleInfo.Renewal? {
        licenseExpires.map { VehicleInfo.Renewal(kind: .license, date: $0) }
    }

    /// Empty strings become nil and text is trimmed.
    public func cleaned() -> Driver {
        func c(_ s: String?) -> String? {
            let t = s?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return t.isEmpty ? nil : t
        }
        var d = self
        d.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        d.licenseNumber = c(licenseNumber)?.uppercased()
        d.licenseRegion = c(licenseRegion)
        d.licenseClass = c(licenseClass)?.uppercased()
        d.restrictions = c(restrictions)
        d.phone = c(phone)
        d.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return d
    }

    // Fields added later read as empty rather than failing.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        dateOfBirth = try? c.decodeIfPresent(Date.self, forKey: .dateOfBirth)
        licenseNumber = try? c.decodeIfPresent(String.self, forKey: .licenseNumber)
        licenseRegion = try? c.decodeIfPresent(String.self, forKey: .licenseRegion)
        licenseClass = try? c.decodeIfPresent(String.self, forKey: .licenseClass)
        licenseIssued = try? c.decodeIfPresent(Date.self, forKey: .licenseIssued)
        licenseExpires = try? c.decodeIfPresent(Date.self, forKey: .licenseExpires)
        restrictions = try? c.decodeIfPresent(String.self, forKey: .restrictions)
        phone = try? c.decodeIfPresent(String.self, forKey: .phone)
        notes = (try? c.decode(String.self, forKey: .notes)) ?? ""
        licensePhotos = try? c.decodeIfPresent(CardPhotos.self, forKey: .licensePhotos)
        modifiedAt = (try? c.decode(Date.self, forKey: .modifiedAt)) ?? .distantPast
    }
}

/// Something that happened to a car that isn't a fill-up or maintenance: bought, sold, an
/// accident, a recall, a road trip…
public struct VehicleEvent: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case purchased, sold, accident, insuranceClaim, recall, inspection, registration,
             modification, roadTrip, warranty, other

        public var title: String {
            switch self {
            case .purchased: "Purchased"
            case .sold: "Sold"
            case .accident: "Accident"
            case .insuranceClaim: "Insurance Claim"
            case .recall: "Recall"
            case .inspection: "Inspection"
            case .registration: "Registration Renewed"
            case .modification: "Modification"
            case .roadTrip: "Road Trip"
            case .warranty: "Warranty"
            case .other: "Other"
            }
        }

        /// What the amount means for this kind, if it has one.
        public var amountLabel: String {
            switch self {
            case .purchased: "Price"
            case .sold: "Sale price"
            case .insuranceClaim: "Payout"
            default: "Cost"
            }
        }
    }

    public var id: UUID
    public var vehicleID: UUID
    public var date: Date
    public var kind: Kind
    /// Your own title, mainly for `.other` ("Detailed", "New plates").
    public var title: String
    public var odometer: Double?
    public var amount: Double?
    public var notes: String
    public var modifiedAt: Date

    public init(id: UUID = UUID(), vehicleID: UUID, date: Date = .now, kind: Kind = .other, title: String = "",
                odometer: Double? = nil, amount: Double? = nil, notes: String = "", modifiedAt: Date = .now) {
        self.id = id
        self.vehicleID = vehicleID
        self.date = date
        self.kind = kind
        self.title = title
        self.odometer = odometer
        self.amount = amount
        self.notes = notes
        self.modifiedAt = modifiedAt
    }

    public var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? kind.title : t
    }

    // A newer app version may add kinds; read those as Other rather than failing.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        vehicleID = try c.decode(UUID.self, forKey: .vehicleID)
        date = try c.decode(Date.self, forKey: .date)
        kind = Kind(rawValue: (try? c.decode(String.self, forKey: .kind)) ?? "") ?? .other
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        odometer = try? c.decodeIfPresent(Double.self, forKey: .odometer)
        amount = try? c.decodeIfPresent(Double.self, forKey: .amount)
        notes = (try? c.decode(String.self, forKey: .notes)) ?? ""
        modifiedAt = (try? c.decode(Date.self, forKey: .modifiedAt)) ?? date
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

extension ServiceRecord {
    /// Common jobs, named the way Fuelly names them so imported history lines up.
    public static let commonItems = [
        "Engine Oil", "Oil Filter", "Tire Rotation", "Inspection", "Air Filter", "Cabin Air Filter",
        "Brake Pads", "Brake Fluid", "Tires", "Wheel Alignment", "Battery", "Windshield Wipers",
        "Coolant", "Transmission Fluid", "Spark Plugs", "Recall", "Car Wash",
    ]
}

/// When each kind of service was last done on a vehicle.
public struct LastService: Hashable, Sendable {
    public let item: String
    public let date: Date
    public let odometer: Double?

    /// The most recent record for every item, most important jobs first, then most recent.
    public static func latest(in records: [ServiceRecord]) -> [LastService] {
        var latest: [String: LastService] = [:]
        for r in records {
            for item in r.items where !item.isEmpty {
                if let seen = latest[item], seen.date >= r.date { continue }
                latest[item] = LastService(item: item, date: r.date, odometer: r.odometer)
            }
        }
        let rank = Dictionary(uniqueKeysWithValues: ServiceRecord.commonItems.enumerated().map { ($1, $0) })
        return latest.values.sorted {
            let a = rank[$0.item] ?? .max, b = rank[$1.item] ?? .max
            return a != b ? a < b : $0.date > $1.date
        }
    }
}
