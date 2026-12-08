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
    /// From a VIN lookup, e.g. "Ford", "F-150", "XLT", "3.5L V6", "4WD".
    public var make: String?
    public var model: String?
    public var trim: String?
    public var engine: String?
    public var drivetrain: String?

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
            || trim != nil || engine != nil || drivetrain != nil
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
        i.make = c(make)
        i.model = c(model)
        i.trim = c(trim)
        i.engine = c(engine)
        i.drivetrain = c(drivetrain)
        return i
    }
}

/// The front and back of a card (license, insurance card, registration). Each names a file in
/// `Photos/`, like a vehicle photo.
public struct CardPhotos: Codable, Hashable, Sendable {
    public enum Side: String, CaseIterable, Identifiable, Sendable {
        case front, back
        public var title: String { self == .front ? "Front" : "Back" }
        public var id: String { rawValue }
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
    /// Pictures in `Photos/`: the damage, the paperwork…
    public var photoIDs: [UUID]?
    /// Who was driving, for an accident or a road trip.
    public var driverID: UUID?
    public var modifiedAt: Date

    public init(id: UUID = UUID(), vehicleID: UUID, date: Date = .now, kind: Kind = .other, title: String = "",
                odometer: Double? = nil, amount: Double? = nil, notes: String = "", photoIDs: [UUID]? = nil,
                driverID: UUID? = nil, modifiedAt: Date = .now) {
        self.id = id
        self.vehicleID = vehicleID
        self.date = date
        self.kind = kind
        self.title = title
        self.odometer = odometer
        self.amount = amount
        self.notes = notes
        self.photoIDs = photoIDs
        self.driverID = driverID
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
        photoIDs = try? c.decodeIfPresent([UUID].self, forKey: .photoIDs)
        driverID = try? c.decodeIfPresent(UUID.self, forKey: .driverID)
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
    /// Who filled up (and was driving this tank).
    public var driverID: UUID?
    public var modifiedAt: Date

    public init(id: UUID = UUID(), vehicleID: UUID, date: Date = .now, odometer: Double = 0,
                gallons: Double = 0, pricePerGallon: Double? = nil, totalCost: Double? = nil,
                fill: Fill = .full, missedPrevious: Bool = false, dashboardMPG: Double? = nil,
                octane: Int? = nil, station: String = "", paymentType: String = "",
                notes: String = "", importKey: String? = nil, driverID: UUID? = nil, modifiedAt: Date = .now) {
        self.driverID = driverID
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
    /// Receipts and invoices, in `Photos/`.
    public var photoIDs: [UUID]?
    public var modifiedAt: Date

    public init(id: UUID = UUID(), vehicleID: UUID, date: Date = .now, odometer: Double? = nil,
                cost: Double? = nil, items: [String] = [], location: String = "", notes: String = "",
                importKey: String? = nil, photoIDs: [UUID]? = nil, modifiedAt: Date = .now) {
        self.photoIDs = photoIDs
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

/// Money spent on a car that isn't fuel or maintenance: insurance, registration, parking, tolls…
/// Can repeat monthly or yearly, so a premium is entered once.
public struct Expense: Codable, Identifiable, Hashable, Sendable {
    public enum Category: String, Codable, CaseIterable, Sendable {
        case insurance, registration, payment, parking, tolls, carWash, tickets, accessories, other

        public var title: String {
            switch self {
            case .insurance: "Insurance"
            case .registration: "Registration & Taxes"
            case .payment: "Loan / Lease"
            case .parking: "Parking"
            case .tolls: "Tolls"
            case .carWash: "Car Wash"
            case .tickets: "Tickets"
            case .accessories: "Accessories"
            case .other: "Other"
            }
        }
    }

    public enum Repeat: String, Codable, CaseIterable, Sendable {
        case never, monthly, yearly

        public var title: String {
            switch self {
            case .never: "Once"
            case .monthly: "Monthly"
            case .yearly: "Yearly"
            }
        }
    }

    public var id: UUID
    public var vehicleID: UUID
    public var date: Date
    public var category: Category
    public var amount: Double
    public var repeats: Repeat
    /// The last day a repeating expense applies (e.g. you switched insurers). Nil: still going.
    public var endDate: Date?
    public var notes: String
    public var modifiedAt: Date

    public init(id: UUID = UUID(), vehicleID: UUID, date: Date = .now, category: Category = .other, amount: Double = 0,
                repeats: Repeat = .never, endDate: Date? = nil, notes: String = "", modifiedAt: Date = .now) {
        self.id = id
        self.vehicleID = vehicleID
        self.date = date
        self.category = category
        self.amount = amount
        self.repeats = repeats
        self.endDate = endDate
        self.notes = notes
        self.modifiedAt = modifiedAt
    }

    public var displayTitle: String {
        let t = notes.split(separator: "\n").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        return t.isEmpty || t.count > 40 ? category.title : t
    }

    /// Every date the expense was charged, from its start up to `until` (and its end date, if any).
    public func occurrences(until: Date, calendar: Calendar = .current) -> [Date] {
        // The end date counts in full: a charge on that day (at any time) is included.
        let endOfEndDay = endDate.flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) }
            .map { $0.addingTimeInterval(-1) }
        let last = min(until, endOfEndDay ?? .distantFuture)
        guard date <= last else { return [] }
        guard repeats != .never else { return [date] }
        var out: [Date] = []
        var step = 0
        while true {
            let comps = repeats == .monthly ? DateComponents(month: step) : DateComponents(year: step)
            guard let d = calendar.date(byAdding: comps, to: date), d <= last else { break }
            out.append(d)
            step += 1
            if step > 1200 { break }
        }
        return out
    }

    /// Total charged up to `until`.
    public func total(until: Date) -> Double { Double(occurrences(until: until).count) * amount }

    // A newer app version may add categories; read those as Other.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        vehicleID = try c.decode(UUID.self, forKey: .vehicleID)
        date = try c.decode(Date.self, forKey: .date)
        category = Category(rawValue: (try? c.decode(String.self, forKey: .category)) ?? "") ?? .other
        amount = (try? c.decode(Double.self, forKey: .amount)) ?? 0
        repeats = Repeat(rawValue: (try? c.decode(String.self, forKey: .repeats)) ?? "") ?? .never
        endDate = try? c.decodeIfPresent(Date.self, forKey: .endDate)
        notes = (try? c.decode(String.self, forKey: .notes)) ?? ""
        modifiedAt = (try? c.decode(Date.self, forKey: .modifiedAt)) ?? date
    }
}

/// What a car has cost: fuel, maintenance, other expenses and lost value, per month and per mile.
public struct OwnershipCost: Sendable {
    public struct Slice: Identifiable, Sendable {
        public let title: String
        public let amount: Double
        public var id: String { title }

        public init(title: String, amount: Double) {
            self.title = title
            self.amount = amount
        }
    }

    /// Largest first; only categories with money in them.
    public let slices: [Slice]
    /// Purchase price minus sale price (or nil if either is unknown).
    public let depreciation: Double?
    public let since: Date?
    public let until: Date
    public let miles: Double?

    public var spent: Double { slices.reduce(0) { $0 + $1.amount } }
    public var total: Double { spent + max(depreciation ?? 0, 0) }

    public var months: Double? {
        guard let since else { return nil }
        let days = until.timeIntervalSince(since) / 86_400
        return days >= 28 ? days / 30.44 : nil
    }
    public var perMonth: Double? { months.map { total / $0 } }
    public var perMile: Double? { miles.flatMap { $0 >= 100 ? total / $0 : nil } }

    public init(fuel: [FuelEntry], services: [ServiceRecord], expenses: [Expense], events: [VehicleEvent], now: Date = .now) {
        let bought = events.first { $0.kind == .purchased }
        let sold = events.first { $0.kind == .sold }
        let end = sold?.date ?? now
        var byTitle: [String: Double] = [:]
        let fuelCost = fuel.compactMap(\.cost).reduce(0, +)
        if fuelCost > 0 { byTitle["Fuel"] = fuelCost }
        let serviceCost = services.compactMap(\.cost).reduce(0, +)
        if serviceCost > 0 { byTitle["Maintenance"] = serviceCost }
        for e in expenses {
            let t = e.total(until: end)
            if t > 0 { byTitle[e.category.title, default: 0] += t }
        }
        // Ties broken by name, so equal amounts never swap places between redraws.
        slices = byTitle.map { Slice(title: $0.key, amount: $0.value) }
            .sorted { $0.amount != $1.amount ? $0.amount > $1.amount : $0.title < $1.title }
        if let paid = bought?.amount, let got = sold?.amount { depreciation = paid - got } else { depreciation = nil }

        let dates = fuel.map(\.date) + services.map(\.date) + expenses.map(\.date) + [bought?.date].compactMap { $0 }
        since = bought?.date ?? dates.min()
        until = end
        let odometers = fuel.map(\.odometer).filter { $0 > 0 } + services.compactMap(\.odometer)
            + [bought?.odometer, sold?.odometer].compactMap { $0 }
        if let lo = odometers.min(), let hi = odometers.max(), hi > lo { miles = hi - lo } else { miles = nil }
    }
}

/// Everything in the log, photos included, in one file.
public struct Backup: Codable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var createdAt: Date
    public var vehicles: [Vehicle]
    public var fuel: [FuelEntry]
    public var services: [ServiceRecord]
    public var reminders: [ServiceReminder]
    public var events: [VehicleEvent]
    public var drivers: [Driver]
    public var expenses: [Expense]
    /// Photo ID (UUID string) → JPEG.
    public var photos: [String: Data]

    public init(version: Int = Backup.currentVersion, createdAt: Date = .now, vehicles: [Vehicle] = [], fuel: [FuelEntry] = [],
                services: [ServiceRecord] = [], reminders: [ServiceReminder] = [], events: [VehicleEvent] = [],
                drivers: [Driver] = [], expenses: [Expense] = [], photos: [String: Data] = [:]) {
        self.version = version
        self.createdAt = createdAt
        self.vehicles = vehicles
        self.fuel = fuel
        self.services = services
        self.reminders = reminders
        self.events = events
        self.drivers = drivers
        self.expenses = expenses
        self.photos = photos
    }

    // Lists a newer version adds are simply empty when reading an older backup.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        vehicles = try c.decodeIfPresent([Vehicle].self, forKey: .vehicles) ?? []
        fuel = try c.decodeIfPresent([FuelEntry].self, forKey: .fuel) ?? []
        services = try c.decodeIfPresent([ServiceRecord].self, forKey: .services) ?? []
        reminders = try c.decodeIfPresent([ServiceReminder].self, forKey: .reminders) ?? []
        events = try c.decodeIfPresent([VehicleEvent].self, forKey: .events) ?? []
        drivers = try c.decodeIfPresent([Driver].self, forKey: .drivers) ?? []
        expenses = try c.decodeIfPresent([Expense].self, forKey: .expenses) ?? []
        photos = try c.decodeIfPresent([String: Data].self, forKey: .photos) ?? [:]
    }

    public var recordCount: Int {
        vehicles.count + fuel.count + services.count + reminders.count + events.count + drivers.count + expenses.count
    }
}
