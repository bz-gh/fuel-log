import SwiftUI
import FuelLogCore

/// What the sidebar can show in the detail column.
enum SidebarItem: Hashable {
    case home
    case drivers
    case vehicle(UUID)
}

struct ContentView: View {
    @Environment(LogStore.self) private var store
    @Environment(AppCommands.self) private var commands
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var isCompact: Bool { sizeClass == .compact }
    #else
    private let isCompact = false
    #endif
    @State private var selection: SidebarItem? = .home
    @State private var compactColumn = NavigationSplitViewColumn.detail
    @State private var columnVisibility = NavigationSplitViewVisibility.automatic
    @State private var importing = false
    @State private var exporting = false
    @State private var showingSettings = false
    @State private var newVehicle: Vehicle?
    @State private var selecting = false
    @State private var picked: Set<UUID> = []
    @State private var confirmingDelete = false
    @State private var requests = AppModel.requests
    /// A fill-up started from a home screen quick action.
    @State private var quickFill: FuelEntry?
    /// On iPhone, cars opened from Home are pushed on top of it, so Back returns to Home.
    @State private var homePath: [UUID] = []

    /// Only once the log has really loaded: an empty list during loading is not an empty log.
    private var isEmpty: Bool { store.isLoaded && store.vehicles.isEmpty }
    private var isLoading: Bool { !store.isLoaded && store.vehicles.isEmpty }

    var body: some View {
        // Before any child view draws, so every car gets its own colour everywhere.
        let _ = Theme.assignColors(store.vehicles, firstLogged: firstLogged)
        let _ = StationStyle.assignColors(store.fuelEntries)
        NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: $compactColumn) {
            List(selection: $selection) {
                if !store.vehicles.isEmpty && !selecting {
                    Label("Home", systemImage: "house.fill")
                        .tag(SidebarItem.home)
                    Label("Drivers", systemImage: "person.text.rectangle.fill")
                        .badge(store.drivers.count)
                        .tag(SidebarItem.drivers)
                }
                ForEach(Vehicle.Status.allCases, id: \.self) { status in
                    let group = store.vehicles.filter { $0.status == status }
                    if !group.isEmpty {
                        Section(status.sectionTitle) {
                            ForEach(group) { vehicle in
                                if selecting {
                                    Button { toggle(vehicle.id) } label: {
                                        HStack(spacing: 12) {
                                            SelectionMark(isOn: picked.contains(vehicle.id))
                                            VehicleRow(vehicle: vehicle)
                                        }
                                        .contentShape(.rect)
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    VehicleRow(vehicle: vehicle).tag(SidebarItem.vehicle(vehicle.id))
                                }
                            }
                        }
                    }
                }
            }
            .overlay {
                if isLoading {
                    LoadingView()
                } else if isEmpty {
                    if isCompact {
                        WelcomeView(onAdd: addVehicle, onImport: { importing = true })
                    } else {
                        ContentUnavailableView("No Vehicles Yet", systemImage: "car",
                                               description: Text("Add a vehicle to get started."))
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if selecting {
                    SelectionBar(count: picked.count, total: store.vehicles.count,
                                 noun: ("vehicle", "vehicles"),
                                 onSelectAll: { picked = picked.count == store.vehicles.count ? [] : Set(store.vehicles.map(\.id)) },
                                 onDelete: { confirmingDelete = true })
                    .confirmationDialog(deleteTitle, isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) {
                            if case .vehicle(let id) = selection, picked.contains(id) { selection = .home }
                            store.deleteVehicles(picked)
                            endSelecting()
                        }
                    } message: {
                        Text(deleteMessage)
                    }
                }
            }
            #if os(macOS)
            // Window snapshots can't draw the translucent sidebar, so screenshot mode uses a solid one.
            .scrollContentBackground(Self.screenshotMode ? .hidden : .automatic)
            .background {
                if Self.screenshotMode {
                    Color(nsColor: .underPageBackgroundColor).ignoresSafeArea()
                }
            }
            #endif
            .navigationTitle(selecting ? "Select Vehicles" : "Tankful")
            .navigationSplitViewColumnWidth(min: 300, ideal: 380, max: 440)
            .toolbar {
                if selecting {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { endSelecting() }
                    }
                } else {
                    #if os(iOS)
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Settings", systemImage: "gearshape") { showingSettings = true }
                    }
                    #endif
                    ToolbarItem {
                        Menu {
                            Button("Add Vehicle", systemImage: "car") { addVehicle() }
                            Button("Import Fuelly / GasBuddy CSV…", systemImage: "square.and.arrow.down") {
                                importing = true
                            }
                            .disabled(!store.isLoaded)
                            if !store.vehicles.isEmpty {
                                Divider()
                                Button("Select Vehicles…", systemImage: "checkmark.circle") { selecting = true }
                            }
                        } label: {
                            Label("Add", systemImage: "plus")
                        }
                    }
                }
            }
        } detail: {
            if case .vehicle(let id) = selection, let vehicle = store.vehicle(id) {
                VehicleDetailView(vehicle: vehicle)
            } else if selection == .drivers {
                DriversView()
            } else if isLoading {
                LoadingView()
            } else if isEmpty {
                WelcomeView(onAdd: addVehicle, onImport: { importing = true })
            } else {
                NavigationStack(path: $homePath) {
                    HomeView(open: { id in
                        if isCompact { homePath.append(id) } else { selection = .vehicle(id) }
                    }, openDrivers: { selection = .drivers })
                    .navigationDestination(for: UUID.self) { id in
                        if let vehicle = store.vehicle(id) { VehicleDetailView(vehicle: vehicle) }
                    }
                }
            }
        }
        .sheet(item: $newVehicle) { v in
            VehicleForm(vehicle: v, isNew: true) { selection = .vehicle($0.id) }
        }
        .sheet(isPresented: $showingSettings) { SettingsView() }
        #if os(iOS)
        .fullScreenCover(item: $requests.card) { CardRequestView(request: $0) }
        #else
        .sheet(item: $requests.card) { CardRequestView(request: $0) }
        #endif
        .onChange(of: store.vehicles.map(\.name) + store.drivers.map(\.displayName)) { _, _ in
            FuelLogShortcuts.updateAppShortcutParameters()
        }
        .sheet(item: $quickFill) { entry in
            FillUpForm(entry: entry, isNew: true)
                .tint(store.vehicle(entry.vehicleID).map(Theme.color(for:)) ?? Theme.accent)
        }
        // Wait for the log to load when the quick action launched the app.
        .onChange(of: requests.fillUp) { _, _ in startQuickFill() }
        .onChange(of: store.isLoaded) { _, _ in startQuickFill() }
        #if os(iOS)
        .onChange(of: quickActionKey, initial: true) { _, _ in
            if store.isLoaded { QuickActions.update(store) }
        }
        #endif
        .dataTransfer(importing: $importing, exporting: $exporting)
        .onChange(of: commands.request) { _, request in
            switch request?.kind {
            case .newVehicle: addVehicle()
            case .importCSV: importing = true
            case .exportCSV: exporting = true
            default: break
            }
        }
        .onChange(of: selection) { _, new in
            homePath = []
            // The vehicle list is still reachable with the back button, but never leave the detail empty.
            if new == nil && !isCompact { selection = .home }
        }
        #if DEBUG
        // Screenshot runs: FUELLOG_SELECT=drivers or a vehicle's name opens that page once loaded.
        .task(id: store.isLoaded) {
            guard store.isLoaded, let target = ProcessInfo.processInfo.environment["FUELLOG_SELECT"] else { return }
            // FUELLOG_HIDE_SIDEBAR=1: Mac window snapshots can't draw the sidebar.
            if ProcessInfo.processInfo.environment["FUELLOG_HIDE_SIDEBAR"] != nil { columnVisibility = .detailOnly }
            if target == "drivers" { selection = .drivers }
            else if let v = store.vehicles.first(where: { $0.name == target || $0.displayName == target }) { selection = .vehicle(v.id) }
        }
        #if os(macOS)
        // FUELLOG_SNAPSHOT_AFTER=<seconds> saves a window snapshot (see DebugSnapshot) without a keypress.
        .task(id: store.isLoaded) {
            guard store.isLoaded, let s = ProcessInfo.processInfo.environment["FUELLOG_SNAPSHOT_AFTER"], let delay = Double(s) else { return }
            try? await Task.sleep(for: .seconds(delay))
            DebugCommands.snapshot()
        }
        #endif
        #endif
        .task(id: store.isLoaded) {
            // The first launch each day saves a copy of the log as it was, before anything is changed.
            if store.isLoaded, autoBackupOn {
                await AutoBackup.runIfDue(store)
            }
        }
        #if os(macOS)
        // The Mac doesn't move apps to the background when you switch away, so lock on leaving.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            PrivacyLock.shared.lock()
        }
        #endif
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { PrivacyLock.shared.lock() }
            guard phase == .active, store.isLoaded, autoBackupOn else { return }
            Task { await AutoBackup.runIfDue(store) }
        }
        .task(id: store.changeCount) {
            // Debounced: imports and iCloud syncs change many records at once.
            try? await Task.sleep(for: .seconds(1))
            await ReminderNotifier.reschedule(store)
        }
        .alert("Storage Problem", isPresented: .constant(store.lastError != nil), presenting: store.lastError) { _ in
            Button("OK") { store.lastError = nil }
        } message: { Text($0) }
        .alert("Cleaned Up Duplicates", isPresented: .constant(store.notice != nil && store.lastError == nil),
               presenting: store.notice) { _ in
            Button("OK") { store.notice = nil }
        } message: { Text($0) }
    }

    /// The date of each car's oldest fill-up.
    private var firstLogged: [UUID: Date] {
        var first: [UUID: Date] = [:]
        for e in store.fuelEntries where e.date < (first[e.vehicleID] ?? .distantFuture) {
            first[e.vehicleID] = e.date
        }
        return first
    }

    private var deleteTitle: String {
        picked.count == 1 ? "Delete 1 vehicle?" : "Delete \(picked.count) vehicles?"
    }

    private var deleteMessage: String {
        let fuel = store.fuelEntries.filter { picked.contains($0.vehicleID) }.count
        let service = store.services.filter { picked.contains($0.vehicleID) }.count
        var parts: [String] = []
        if fuel > 0 { parts.append("\(fuel) fill-up\(fuel == 1 ? "" : "s")") }
        if service > 0 { parts.append("\(service) service record\(service == 1 ? "" : "s")") }
        let logged = parts.isEmpty ? "" : "Their \(parts.joined(separator: " and ")) and reminders will be deleted too. "
        return logged + "This deletes them on all your devices and can't be undone."
    }

    private func toggle(_ id: UUID) {
        if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
    }

    private func endSelecting() {
        selecting = false
        picked = []
    }

    private func addVehicle() { newVehicle = Vehicle(name: "") }

    private func startQuickFill() {
        guard store.isLoaded, let id = requests.fillUp else { return }
        requests.fillUp = nil
        guard let vehicle = store.vehicle(id) else { return }
        // Close Settings or the like first; only one sheet can show at a time.
        showingSettings = false
        newVehicle = nil
        quickFill = .next(for: vehicle, in: store)
    }

    /// Changes whenever the quick actions' cars, names or order might.
    private var quickActionKey: [String] {
        [String(store.isLoaded), String(store.fuelEntries.count)]
            + store.vehicles.map { "\($0.id)|\($0.displayName)|\($0.status)" }
    }

    /// Daily backups are on unless turned off, and never for the debug sample garage.
    private var autoBackupOn: Bool {
        #if DEBUG
        if DemoMode.folder != nil || ProcessInfo.processInfo.environment["FUELLOG_ROOT"] != nil { return false }
        #endif
        return UserDefaults.standard.object(forKey: "autoBackup") as? Bool ?? true
    }

    /// Debug-only: FUELLOG_SCREENSHOTS=1 for App Store screenshot runs.
    static var screenshotMode: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["FUELLOG_SCREENSHOTS"] != nil
        #else
        false
        #endif
    }
}

/// Shown while the log is still arriving, so an empty list never looks like an empty log.
struct LoadingView: View {
    @Environment(LogStore.self) private var store

    var body: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text(store.location == .iCloud ? "Loading your log from iCloud…" : "Loading your log…")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }
}

/// The round check shown next to each item in select mode.
struct SelectionMark: View {
    let isOn: Bool

    var body: some View {
        Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            .accessibilityLabel(isOn ? "Selected" : "Not selected")
    }
}

/// "Select All · 3 selected · Delete", pinned to the bottom in select mode.
struct SelectionBar: View {
    let count: Int
    let total: Int
    let noun: (one: String, many: String)
    let onSelectAll: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack {
            Button(count == total && total > 0 ? "Deselect All" : "Select All", action: onSelectAll)
            Spacer()
            Text(count == 0 ? "Select \(noun.many)" : "\(count) \(count == 1 ? noun.one : noun.many) selected")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            Spacer()
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
            .disabled(count == 0)
        }
        .padding(.horizontal)
        .padding(.vertical, 12)
        .background(.bar)
    }
}

struct VehicleRow: View {
    @Environment(LogStore.self) private var store
    let vehicle: Vehicle

    var body: some View {
        let entries = store.fuelEntries(for: vehicle.id)
        let summary = Economy.summary(entries)
        HStack(spacing: 12) {
            VehicleBadge(vehicle: vehicle)
            VStack(alignment: .leading, spacing: 2) {
                Text(vehicle.displayName)
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                if vehicle.status != .sold,
                   let due = store.reminderStatuses(for: vehicle.id).first(where: { $0.status.needsAttention }) {
                    let overdue = due.status.level == .overdue
                    HStack(spacing: 4) {
                        Image(systemName: "bell.badge.fill")
                        Text("\(due.reminder.item) \(overdue ? "overdue" : "due soon")")
                    }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(overdue ? .red : .orange)
                        .lineLimit(1)
                } else {
                    Text(subtitle(entries))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let mpg = summary.averageMPG {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Fmt.economy(mpg)).font(Theme.number(17, .semibold)).monospacedDigit()
                    Text(Fmt.economyUnit).font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 3)
        .opacity(vehicle.status == .sold ? 0.7 : 1)
        .accessibilityElement(children: .combine)
    }

    private func subtitle(_ entries: [FuelEntry]) -> String {
        guard let last = entries.first else { return "No fill-ups yet" }
        let n = entries.count
        return "\(n) fill-up\(n == 1 ? "" : "s") · \(last.date.formatted(.dateTime.month(.abbreviated).year()))"
    }
}
