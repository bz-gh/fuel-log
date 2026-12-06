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
            #if os(macOS)
            .navigationSplitViewColumnWidth(min: 240, ideal: 280)
            #endif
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
                ContentUnavailableView("Select a Vehicle", systemImage: "fuelpump")
            }
        }
        .sheet(item: $newVehicle) { v in
            VehicleForm(vehicle: v, isNew: true) { selection = $0.id }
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
        VStack(alignment: .leading, spacing: 2) {
            Text(vehicle.displayName)
            Text("\(Fmt.mpg(summary.averageMPG)) mpg · \(entries.count) fill-ups")
                .font(.caption)
                .foregroundStyle(.secondary)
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
