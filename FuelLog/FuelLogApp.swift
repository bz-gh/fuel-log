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

enum Fmt {
    static func mpg(_ v: Double?) -> String {
        guard let v else { return "—" }
        return v.formatted(.number.precision(.fractionLength(1)))
    }

    static func money(_ v: Double?) -> String {
        guard let v else { return "—" }
        return v.formatted(.currency(code: "USD"))
    }

    static func price(_ v: Double?) -> String {
        guard let v else { return "—" }
        return "$" + v.formatted(.number.precision(.fractionLength(3)))
    }

    static func miles(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(0)))
    }

    static func gallons(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(0...3)))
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
