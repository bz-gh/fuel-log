import SwiftUI
import UniformTypeIdentifiers
import UserNotifications
import FuelLogCore

// MARK: - Appearance

enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: Self { self }

    var title: String {
        switch self {
        case .system: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(LogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage("appearance") private var appearance = Appearance.system
    @State private var importing = false
    @State private var exporting = false
    @State private var notifications: UNAuthorizationStatus?

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                RegionSection()

                Section {
                    LabeledContent {
                        Text(notificationText)
                    } label: {
                        Label("Reminder alerts", systemImage: "bell.badge")
                    }
                    if notifications == .denied {
                        Button("Open Notification Settings") { openNotificationSettings() }
                    } else if notifications == .notDetermined {
                        Button("Turn On Alerts") {
                            Task {
                                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                                await refreshNotifications()
                                await ReminderNotifier.reschedule(store)
                            }
                        }
                    }
                } header: {
                    Text("Notifications")
                } footer: {
                    Text("Service reminders alert you at 9 AM on the day they're due.")
                }

                Section {
                    LabeledContent {
                        Text(storageText)
                    } label: {
                        Label("Saved in", systemImage: store.location == .iCloud ? "icloud" : "iphone")
                    }
                    LabeledContent {
                        Text("\(store.vehicles.count) vehicles · \(store.fuelEntries.count) fill-ups · \(store.services.count) services")
                            .multilineTextAlignment(.trailing)
                    } label: {
                        Label("Log", systemImage: "list.bullet.rectangle")
                    }
                    Button { importing = true } label: {
                        Label("Import Fuelly / GasBuddy CSV…", systemImage: "square.and.arrow.down")
                    }
                    .disabled(!store.isLoaded)
                    Button { exporting = true } label: {
                        Label("Export CSV…", systemImage: "square.and.arrow.up")
                    }
                    .disabled(store.vehicles.isEmpty)
                } header: {
                    Text("Your Data")
                } footer: {
                    Text(storageFooter)
                }

                PrivacyLockSection()

                BackupSection()

                Section("About") {
                    LabeledContent("Version", value: versionText)
                    Text("Tankful has no accounts, ads, or tracking. What you log goes only to your own iCloud Drive. Looking up a VIN or checking recalls sends just the VIN, or the make, model and year, to NHTSA's public vehicle database.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            #endif
        }
        .dataTransfer(importing: $importing, exporting: $exporting)
        .task { await refreshNotifications() }
        #if os(macOS)
        .frame(width: 520, height: 680)
        #endif
    }

    private var notificationText: String {
        switch notifications {
        case .authorized, .provisional, .ephemeral: "On"
        case .denied: "Off"
        case .notDetermined: "Not set up"
        default: "—"
        }
    }

    private var storageText: String {
        switch store.location {
        case .iCloud: "iCloud Drive"
        case .local: "This device only"
        case .loading: "…"
        }
    }

    private var storageFooter: String {
        let export = "Export CSV makes a spreadsheet of fill-ups and services; use a backup to keep everything."
        if store.location == .iCloud {
            return "Your log is stored as small files in the Tankful folder in iCloud Drive, so you can always see it in Files or Finder. " + export
        }
        return "Sign in to iCloud and turn on iCloud Drive to sync your log between your iPhone, iPad and Mac. " + export
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private func refreshNotifications() async {
        notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func openNotificationSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
        #else
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { openURL(url) }
        #endif
    }
}

// MARK: - Import / export

struct CSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

extension View {
    /// Adds the CSV import and export panels plus their result alerts.
    func dataTransfer(importing: Binding<Bool>, exporting: Binding<Bool>) -> some View {
        modifier(DataTransfer(importing: importing, exporting: exporting))
    }
}

private struct DataTransfer: ViewModifier {
    @Environment(LogStore.self) private var store
    @Binding var importing: Bool
    @Binding var exporting: Bool
    @State private var document: CSVDocument?
    @State private var summary: LogStore.ImportSummary?
    @State private var error: String?

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                runImport(result)
            }
            .onChange(of: exporting) { _, start in
                guard start else { return }
                document = CSVDocument(text: store.exportCSV())
                exporting = false
            }
            .background {
                // A separate host view: some OS versions only honour one file panel per view.
                Color.clear
                    .fileExporter(isPresented: Binding(get: { document != nil }, set: { if !$0 { document = nil } }),
                                  document: document, contentType: .commaSeparatedText,
                                  defaultFilename: "Tankful \(Self.today)") { result in
                        if case .failure(let e) = result { error = e.localizedDescription }
                    }
            }
            .alert("Import Complete", isPresented: .constant(summary != nil), presenting: summary) { _ in
                Button("OK") { summary = nil }
            } message: { s in
                Text(message(s))
            }
            .alert("Couldn't Import", isPresented: .constant(error != nil), presenting: error) { _ in
                Button("OK") { error = nil }
            } message: { Text($0) }
    }

    /// Local date for the export's file name, e.g. "2026-12-06".
    private static var today: String {
        Date.now.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)",
                                     timeZone: .current, calendar: Calendar(identifier: .gregorian)))
    }

    private func runImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let text = try String(contentsOf: url, encoding: .utf8)
            guard store.isLoaded else {
                // Importing before the existing log has arrived would add it all a second time.
                error = "Your log is still loading from iCloud. Wait until your vehicles appear, then import again."
                return
            }
            summary = try store.importFuelly(text)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func message(_ s: LogStore.ImportSummary) -> String {
        func n(_ count: Int, _ word: String) -> String { "\(count) \(word)\(count == 1 ? "" : "s")" }
        var lines = ["Added \(n(s.vehiclesAdded, "vehicle")), \(n(s.fuelAdded, "fill-up")) and \(n(s.servicesAdded, "service record"))."]
        if s.duplicatesSkipped > 0 { lines.append("Skipped \(s.duplicatesSkipped) already in your log.") }
        if !s.warnings.isEmpty { lines.append("\nCheck these:\n" + s.warnings.joined(separator: "\n")) }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Menu commands

/// Menu-bar and keyboard-shortcut requests, delivered to whichever view can handle them.
@MainActor @Observable
final class AppCommands {
    enum Kind { case newVehicle, logFillUp, logService, importCSV, exportCSV }

    struct Request: Equatable {
        let kind: Kind
        let id = UUID()
    }

    var request: Request?

    func send(_ kind: Kind) { request = Request(kind: kind) }
}

struct AppMenuCommands: Commands {
    let commands: AppCommands

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("New Vehicle…") { commands.send(.newVehicle) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Divider()
            Button("Log Fill-up…") { commands.send(.logFillUp) }
                .keyboardShortcut("l")
            Button("Log Service…") { commands.send(.logService) }
                .keyboardShortcut("l", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .importExport) {
            Button("Import Fuelly / GasBuddy CSV…") { commands.send(.importCSV) }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button("Export CSV…") { commands.send(.exportCSV) }
                .keyboardShortcut("e", modifiers: [.command, .shift])
        }
    }
}

// MARK: - Welcome

struct WelcomeView: View {
    let onAdd: () -> Void
    let onImport: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Image(systemName: "fuelpump.fill")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 88, height: 88)
                    .background(Theme.panel(Theme.accent), in: .rect(cornerRadius: 22, style: .continuous))
                    .shadow(color: Theme.accent.opacity(0.35), radius: 16, y: 8)
                    .accessibilityHidden(true)
                    .padding(.top, 24)

                VStack(spacing: 8) {
                    Text("Welcome to Tankful")
                        .font(.largeTitle.weight(.bold))
                        .multilineTextAlignment(.center)
                    Text("Know what your cars really get.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(alignment: .leading, spacing: 20) {
                    feature("gauge.with.needle.fill", .orange, "Real vs. dashboard MPG",
                            "See how honest the trip computer is, tank by tank.")
                    feature("car.2.fill", .blue, "Every car, rentals too",
                            "Keep the cars you own, rent and have sold in one place.")
                    feature("bell.badge.fill", .red, "Service reminders",
                            "Oil changes and more, by distance or months.")
                    feature("lock.icloud.fill", .teal, "Private by design",
                            "No account. Your log syncs through your own iCloud Drive.")
                }

                VStack(spacing: 12) {
                    Button(action: onAdd) {
                        Text("Add Your First Vehicle")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)

                    Button(action: onImport) {
                        Text("Import from Fuelly or GasBuddy")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                }
                .padding(.bottom, 24)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.background)
    }

    private func feature(_ symbol: String, _ color: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(color)
                .frame(width: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Settings › Region: distance, fuel, economy and currency. Only changes how numbers are shown
/// and typed; the log is stored the same way whatever is picked.
struct RegionSection: View {
    @Bindable private var units = Units.shared

    private static let commonCurrencies = ["USD", "CAD", "MXN", "EUR", "GBP", "CHF", "SEK", "NOK", "DKK", "PLN",
                                           "AUD", "NZD", "JPY", "INR", "BRL", "ZAR"]

    private var currencies: [String] {
        var codes = Self.commonCurrencies
        for extra in [Locale.current.currency?.identifier, units.prefs.currency].compactMap({ $0 }) where !codes.contains(extra) {
            codes.append(extra)
        }
        return codes
    }

    private var regionName: String {
        Locale.current.region.flatMap { Locale.current.localizedString(forRegionCode: $0.identifier) } ?? "Your Region"
    }

    var body: some View {
        Section {
            Picker(selection: $units.prefs.distance) {
                Text("Miles").tag(UnitPreferences.Distance.miles)
                Text("Kilometers").tag(UnitPreferences.Distance.kilometers)
            } label: { Label("Distance", systemImage: "road.lanes") }
            Picker(selection: $units.prefs.volume) {
                Text("Gallons (U.S.)").tag(UnitPreferences.Volume.usGallons)
                Text("Liters").tag(UnitPreferences.Volume.liters)
                Text("Gallons (imperial)").tag(UnitPreferences.Volume.imperialGallons)
            } label: { Label("Fuel", systemImage: "drop.fill") }
            Picker(selection: $units.prefs.economy) {
                Text("MPG (U.S.)").tag(UnitPreferences.Economy.mpgUS)
                Text("MPG (imperial)").tag(UnitPreferences.Economy.mpgImperial)
                Text("L/100 km").tag(UnitPreferences.Economy.litersPer100km)
                Text("km/L").tag(UnitPreferences.Economy.kmPerLiter)
            } label: { Label("Fuel economy", systemImage: "gauge.with.needle") }
            Picker(selection: $units.prefs.currency) {
                ForEach(currencies, id: \.self) { code in
                    Text("\(Locale.current.localizedString(forCurrencyCode: code) ?? code) (\(code))").tag(code)
                }
            } label: { Label("Currency", systemImage: "banknote") }
            if units.prefs != .suggested(for: .current) {
                Button("Use Defaults for \(regionName)") { units.prefs = .suggested(for: .current) }
            }
        } header: {
            Text("Region")
        } footer: {
            Text("Changes how numbers are shown and typed. Your log isn't converted, so you can switch back any time. Changing the currency changes only the symbol, not the amounts.")
        }
    }
}
