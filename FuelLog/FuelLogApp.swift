import SwiftUI
import FuelLogCore

@main
struct FuelLogApp: App {
    @State private var store = LogStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .tint(Theme.accent)
                .task {
                    #if DEBUG
                    // FUELLOG_LOCAL=1 keeps test runs out of iCloud Drive.
                    await store.start(useICloud: ProcessInfo.processInfo.environment["FUELLOG_LOCAL"] == nil)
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
