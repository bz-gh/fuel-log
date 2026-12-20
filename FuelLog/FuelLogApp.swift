import SwiftUI
import FuelLogCore

@main
struct FuelLogApp: App {
    @State private var store = AppModel.store
    @State private var commands = AppCommands()
    @AppStorage("appearance") private var appearance = Appearance.system
    #if os(iOS)
    @UIApplicationDelegateAdaptor(QuickActionAppDelegate.self) private var appDelegate
    #endif

    var body: some Scene {
        mainWindow
        #if os(macOS)
        Settings {
            SettingsView()
                .environment(store)
                .tint(Theme.accent)
                .preferredColorScheme(appearance.colorScheme)
        }
        #endif
    }

    private var mainWindow: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .environment(commands)
                .tint(Theme.accent)
                .preferredColorScheme(appearance.colorScheme)
                .task {
                    #if DEBUG
                    // FUELLOG_ROOT=/some/folder uses that folder; FUELLOG_LOCAL=1 keeps test runs out of iCloud Drive.
                    let env = ProcessInfo.processInfo.environment
                    if let root = env["FUELLOG_ROOT"] {
                        await store.open(root: URL(fileURLWithPath: root))
                    } else if let demo = DemoMode.folder {
                        await store.open(root: demo)
                    } else {
                        await store.start(useICloud: env["FUELLOG_LOCAL"] == nil)
                    }
                    #else
                    await store.start()
                    #endif
                    #if DEBUG
                    // Debug convenience: FUELLOG_IMPORT=/path/to/export.csv imports at launch.
                    if let path = ProcessInfo.processInfo.environment["FUELLOG_IMPORT"],
                       let text = try? String(contentsOfFile: path, encoding: .utf8) {
                        _ = try? store.importFuelly(text)
                    }
                    #endif
                }
        }
        .commands {
            AppMenuCommands(commands: commands)
            #if DEBUG && os(macOS)
            DebugCommands()
            #endif
        }
        .defaultSize(width: 1100, height: 760)
    }
}

// MARK: - Formatting

/// The Region setting: how numbers are shown and typed. Views that format numbers through `Fmt`
/// redraw when it changes, because reading `prefs` is observed.
@Observable
final class Units {
    static let shared = Units()
    private static let key = "units"

    var prefs: UnitPreferences {
        didSet {
            if let data = try? JSONEncoder().encode(prefs) { UserDefaults.standard.set(data, forKey: Self.key) }
        }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(UnitPreferences.self, from: data) {
            prefs = saved
        } else {
            prefs = .suggested(for: .current)
        }
    }
}

enum Fmt {
    static var units: UnitPreferences { Units.shared.prefs }

    /// Fuel economy, from MPG, in the chosen unit (number only; see `economyUnit`).
    static func economy(_ mpg: Double?) -> String {
        guard let mpg, mpg > 0 else { return "—" }
        return units.economy(fromMPG: mpg).formatted(.number.precision(.fractionLength(1)))
    }

    static var economyUnit: String { units.economySymbol }

    /// A distance, from miles (number only; see `distanceUnit`).
    static func distance(_ miles: Double) -> String {
        units.distance(fromMiles: miles).formatted(.number.precision(.fractionLength(0)))
    }

    static var distanceUnit: String { units.distanceSymbol }

    /// A fuel amount, from U.S. gallons (number only; see `volumeUnit`).
    static func volume(_ gallons: Double) -> String {
        units.volume(fromGallons: gallons).formatted(.number.precision(.fractionLength(0...units.volumeDecimals)))
    }

    static var volumeUnit: String { units.volumeSymbol }

    static func money(_ v: Double?) -> String {
        guard let v else { return "—" }
        return v.formatted(.currency(code: units.currency))
    }

    /// Price per shown fuel unit, from price per U.S. gallon, to three places.
    static func price(_ perGallon: Double?) -> String {
        guard let perGallon else { return "—" }
        return units.price(fromPerGallon: perGallon).formatted(.currency(code: units.currency).precision(.fractionLength(3)))
    }

    /// Cost per shown distance unit, from cost per mile.
    static func perDistance(_ perMile: Double?) -> String {
        guard let perMile else { return "—" }
        return units.cost(fromPerMile: perMile).formatted(.currency(code: units.currency).precision(.fractionLength(2...3)))
    }

    /// "Every 5,000 mi or 12 months", in the chosen distance unit.
    static func interval(_ reminder: ServiceReminder) -> String {
        var parts: [String] = []
        if let m = reminder.intervalMiles { parts.append("\(distance(m)) \(distanceUnit)") }
        if let t = reminder.intervalMonths { parts.append(t == 1 ? "1 month" : "\(t) months") }
        return parts.isEmpty ? "No interval set" : "Every " + parts.joined(separator: " or ")
    }

    /// The chosen currency's sign, e.g. "$", "€", "CA$".
    static var currencySign: String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = units.currency
        return f.currencySymbol ?? units.currency
    }

    /// An SF Symbol for the chosen currency's sign.
    static var currencySymbolImage: String {
        switch units.currency {
        case "EUR": "eurosign.circle"
        case "GBP": "sterlingsign.circle"
        case "JPY": "yensign.circle"
        case "INR": "indianrupeesign.circle"
        case "CHF", "SEK", "NOK", "DKK", "PLN", "BRL", "ZAR": "banknote"
        default: "dollarsign.circle"
        }
    }

    /// Currency amounts typed into a field: the right symbol and decimals.
    static var currencyStyle: FloatingPointFormatStyle<Double>.Currency { .currency(code: units.currency) }

    /// How far the dashboard is off, as shown: in MPG-type units a positive number means the
    /// dashboard is optimistic; in L/100 km the same error reads negative (the dashboard claims
    /// less fuel). `percent` is the MPG-based error.
    static func dashboardPercent(_ percent: Double?) -> String {
        guard let percent else { return "—" }
        if units.lowerIsBetter { return Fmt.percent(100 / (1 + percent / 100) - 100) }
        return Fmt.percent(percent)
    }

    static func percent(_ v: Double?) -> String {
        guard let v else { return "—" }
        return (v >= 0 ? "+" : "") + v.formatted(.number.precision(.fractionLength(1))) + "%"
    }

    /// Dashboard error colour: within 2% is fine, above that the computer is optimistic.
    static func errorColor(_ percent: Double?) -> Color {
        guard let percent else { return .secondary }
        return abs(percent) < 2 ? .green : (percent > 0 ? .orange : .blue)
    }
}

extension View {
    func decimalKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.decimalPad)
        #else
        self
        #endif
    }

    func sheetFrame() -> some View {
        #if os(macOS)
        frame(minWidth: 460, minHeight: 560)
        #else
        self
        #endif
    }
}

#if DEBUG
/// Debug-only: a "use-demo" file next to a "demo" folder in Documents makes every launch, even
/// from the home screen, open the sample garage instead of your iCloud log, for App Review
/// screen recordings. Delete the file (or install a release build) to go back.
enum DemoMode {
    static let folder: URL? = {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let demo = docs.appendingPathComponent("demo")
        return FileManager.default.fileExists(atPath: docs.appendingPathComponent("use-demo").path)
            && FileManager.default.fileExists(atPath: demo.path) ? demo : nil
    }()
}
#endif
