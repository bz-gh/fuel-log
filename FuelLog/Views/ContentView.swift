import SwiftUI
import UniformTypeIdentifiers
import FuelLogCore

struct ContentView: View {
    @Environment(LogStore.self) private var store
    @State private var selection: Vehicle.ID?
    @State private var showingImporter = false
    @State private var newVehicle: Vehicle?
    @State private var importSummary: LogStore.ImportSummary?
    @State private var importError: String?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                if !store.vehicles.isEmpty {
                    Section {
                        YearOverview()
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 8, trailing: 0))
                            .listRowBackground(Color.clear)
                            .selectionDisabled()
                    }
                }
                ForEach(Vehicle.Status.allCases, id: \.self) { status in
                    let group = store.vehicles.filter { $0.status == status }
                    if !group.isEmpty {
                        Section(status.sectionTitle) {
                            ForEach(group) { vehicle in
                                VehicleRow(vehicle: vehicle).tag(vehicle.id)
                            }
                        }
                    }
                }
            }
            .overlay {
                if store.location != .loading && store.vehicles.isEmpty {
                    ContentUnavailableView {
                        Label("No Vehicles", systemImage: "car")
                    } description: {
                        Text("Add a vehicle, or bring in your history from a Fuelly / GasBuddy CSV export.")
                    } actions: {
                        Button("Import CSV…") { showingImporter = true }
                        Button("Add Vehicle") { newVehicle = Vehicle(name: "") }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { SyncStatusView() }
            .navigationTitle("Fuel Log")
            .navigationSplitViewColumnWidth(min: 280, ideal: 330, max: 420)
            .toolbar {
                ToolbarItem {
                    Menu {
                        Button("Add Vehicle", systemImage: "car") { newVehicle = Vehicle(name: "") }
                        Button("Import Fuelly / GasBuddy CSV…", systemImage: "square.and.arrow.down") {
                            showingImporter = true
                        }
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                }
            }
        } detail: {
            if let vehicle = store.vehicle(selection) {
                VehicleDetailView(vehicle: vehicle)
            } else {
                VStack(spacing: 16) {
                    Image(systemName: "fuelpump.fill")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 96, height: 96)
                        .background(Theme.accent.gradient, in: .rect(cornerRadius: 26, style: .continuous))
                        .shadow(color: Theme.accent.opacity(0.3), radius: 16, y: 8)
                    Text("Pick a vehicle").font(.title2.weight(.bold))
                    Text("See real MPG, how honest the trip computer is, and every fill-up.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
            }
        }
        .sheet(item: $newVehicle) { v in
            VehicleForm(vehicle: v, isNew: true) { selection = $0.id }
        }
        .task(id: store.changeCount) {
            // Debounced: imports and iCloud syncs change many records at once.
            try? await Task.sleep(for: .seconds(1))
            await ReminderNotifier.reschedule(store)
        }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            runImport(result)
        }
        .alert("Import Complete", isPresented: .constant(importSummary != nil), presenting: importSummary) { _ in
            Button("OK") { importSummary = nil }
        } message: { s in
            Text(importMessage(s))
        }
        .alert("Import Failed", isPresented: .constant(importError != nil), presenting: importError) { _ in
            Button("OK") { importError = nil }
        } message: { Text($0) }
        .alert("Storage Problem", isPresented: .constant(store.lastError != nil), presenting: store.lastError) { _ in
            Button("OK") { store.lastError = nil }
        } message: { Text($0) }
    }

    private func runImport(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let text = try String(contentsOf: url, encoding: .utf8)
            importSummary = try store.importFuelly(text)
        } catch {
            importError = error.localizedDescription
        }
    }

    private func importMessage(_ s: LogStore.ImportSummary) -> String {
        var lines = ["Added \(s.vehiclesAdded) vehicles, \(s.fuelAdded) fill-ups and \(s.servicesAdded) service records."]
        if s.duplicatesSkipped > 0 { lines.append("Skipped \(s.duplicatesSkipped) already imported.") }
        if !s.warnings.isEmpty { lines.append("\nCheck these:\n" + s.warnings.joined(separator: "\n")) }
        return lines.joined(separator: "\n")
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
                    Text(Fmt.mpg(mpg)).font(Theme.number(17, .semibold)).monospacedDigit()
                    Text("MPG").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 3)
        .opacity(vehicle.status == .sold ? 0.7 : 1)
    }

    private func subtitle(_ entries: [FuelEntry]) -> String {
        guard let last = entries.first else { return "No fill-ups yet" }
        let n = entries.count
        return "\(n) fill-up\(n == 1 ? "" : "s") · \(last.date.formatted(.dateTime.month(.abbreviated).year()))"
    }
}

/// Totals across every vehicle for the current year, shown at the top of the sidebar.
struct YearOverview: View {
    @Environment(LogStore.self) private var store

    var body: some View {
        let year = Calendar.current.component(.year, from: .now)
        let thisYear = store.fuelEntries.filter { Calendar.current.component(.year, from: $0.date) == year }
        let spend = thisYear.compactMap(\.cost).reduce(0, +)
        let gallons = thisYear.map(\.gallons).reduce(0, +)

        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "\(year) so far")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.85))
                .textCase(.uppercase)
            HStack(alignment: .firstTextBaseline) {
                metric(Fmt.money(spend).replacingOccurrences(of: ".00", with: ""), "fuel")
                Spacer()
                metric(Fmt.gallons(gallons.rounded()), "gallons")
                Spacer()
                metric("\(thisYear.count)", "fill-ups")
            }
        }
        .padding(14)
        .foregroundStyle(.white)
        .background(Theme.accent.gradient, in: .rect(cornerRadius: 18, style: .continuous))
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(Theme.number(20)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption2).foregroundStyle(.white.opacity(0.8))
        }
    }
}

struct SyncStatusView: View {
    @Environment(LogStore.self) private var store

    var body: some View {
        Group {
            switch store.location {
            case .loading:
                Label("Loading…", systemImage: "hourglass")
            case .iCloud:
                Label("Syncing with iCloud Drive", systemImage: "icloud")
            case .local(let reason):
                Label("On this device only", systemImage: "icloud.slash")
                    .help(reason)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
