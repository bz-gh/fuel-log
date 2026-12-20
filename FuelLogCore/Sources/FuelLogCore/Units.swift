import Foundation

/// How distances, fuel, economy and money are shown and typed in.
///
/// The log itself always stores miles, U.S. gallons, MPG and plain money amounts, so changing
/// these never changes a record: only what's shown. The currency is only a symbol; amounts are
/// not converted.
public struct UnitPreferences: Codable, Hashable, Sendable {
    public enum Distance: String, Codable, CaseIterable, Sendable { case miles, kilometers }
    public enum Volume: String, Codable, CaseIterable, Sendable { case usGallons, liters, imperialGallons }
    public enum Economy: String, Codable, CaseIterable, Sendable { case mpgUS, mpgImperial, litersPer100km, kmPerLiter }

    public var distance: Distance
    public var volume: Volume
    public var economy: Economy
    /// ISO 4217 code, e.g. "USD", "EUR", "CAD".
    public var currency: String

    public init(distance: Distance = .miles, volume: Volume = .usGallons, economy: Economy = .mpgUS, currency: String = "USD") {
        self.distance = distance
        self.volume = volume
        self.economy = economy
        self.currency = currency
    }

    public static let us = UnitPreferences()
    public static let metric = UnitPreferences(distance: .kilometers, volume: .liters, economy: .litersPer100km, currency: "EUR")

    /// What a region usually uses: the U.S. (and a few others) miles and gallons, the UK miles,
    /// litres and imperial MPG, everywhere else kilometres, litres and L/100 km.
    public static func suggested(for locale: Locale) -> UnitPreferences {
        let currency = locale.currency?.identifier ?? "USD"
        switch locale.region?.identifier {
        case "US", "PR", "LR", "MM":
            return UnitPreferences(distance: .miles, volume: .usGallons, economy: .mpgUS, currency: currency)
        case "GB":
            return UnitPreferences(distance: .miles, volume: .liters, economy: .mpgImperial, currency: currency)
        default:
            return UnitPreferences(distance: .kilometers, volume: .liters, economy: .litersPer100km, currency: currency)
        }
    }

    // MARK: Conversions (stored value ⇄ shown value)

    public static let kilometersPerMile = 1.609344
    public static let litersPerUSGallon = 3.785411784
    public static let litersPerImperialGallon = 4.54609

    public func distance(fromMiles miles: Double) -> Double {
        distance == .kilometers ? miles * Self.kilometersPerMile : miles
    }

    public func miles(fromDistance value: Double) -> Double {
        distance == .kilometers ? value / Self.kilometersPerMile : value
    }

    private var litersPerVolumeUnit: Double {
        switch volume {
        case .usGallons: Self.litersPerUSGallon
        case .liters: 1
        case .imperialGallons: Self.litersPerImperialGallon
        }
    }

    public func volume(fromGallons gallons: Double) -> Double {
        gallons * Self.litersPerUSGallon / litersPerVolumeUnit
    }

    public func gallons(fromVolume value: Double) -> Double {
        value * litersPerVolumeUnit / Self.litersPerUSGallon
    }

    /// Price per shown volume unit, from price per U.S. gallon.
    public func price(fromPerGallon perGallon: Double) -> Double {
        perGallon / volume(fromGallons: 1)
    }

    public func perGallon(fromPrice value: Double) -> Double {
        value * volume(fromGallons: 1)
    }

    /// Cost per shown distance unit, from cost per mile.
    public func cost(fromPerMile perMile: Double) -> Double {
        perMile / distance(fromMiles: 1)
    }

    public func economy(fromMPG mpg: Double) -> Double {
        switch economy {
        case .mpgUS: return mpg
        case .mpgImperial: return mpg * Self.litersPerImperialGallon / Self.litersPerUSGallon
        case .kmPerLiter: return mpg * Self.kilometersPerMile / Self.litersPerUSGallon
        case .litersPer100km: return mpg > 0 ? 100 * Self.litersPerUSGallon / (Self.kilometersPerMile * mpg) : 0
        }
    }

    public func mpg(fromEconomy value: Double) -> Double {
        switch economy {
        case .mpgUS: return value
        case .mpgImperial: return value * Self.litersPerUSGallon / Self.litersPerImperialGallon
        case .kmPerLiter: return value * Self.litersPerUSGallon / Self.kilometersPerMile
        case .litersPer100km: return value > 0 ? 100 * Self.litersPerUSGallon / (Self.kilometersPerMile * value) : 0
        }
    }

    /// L/100 km goes down as economy improves; the others go up.
    public var lowerIsBetter: Bool { economy == .litersPer100km }

    // MARK: Labels

    public var distanceSymbol: String { distance == .kilometers ? "km" : "mi" }
    public var distanceName: String { distance == .kilometers ? "kilometers" : "miles" }

    public var volumeSymbol: String {
        switch volume {
        case .usGallons, .imperialGallons: "gal"
        case .liters: "L"
        }
    }

    public var volumeName: String {
        switch volume {
        case .usGallons, .imperialGallons: "gallons"
        case .liters: "liters"
        }
    }

    public var economySymbol: String {
        switch economy {
        case .mpgUS, .mpgImperial: "MPG"
        case .litersPer100km: "L/100 km"
        case .kmPerLiter: "km/L"
        }
    }

    /// Decimal places pumps show for this volume unit: three for gallons, two for litres.
    public var volumeDecimals: Int { volume == .liters ? 2 : 3 }
}
