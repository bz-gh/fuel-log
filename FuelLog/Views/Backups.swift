import SwiftUI
import UniformTypeIdentifiers
import FuelLogCore

extension UTType {
    /// A whole Fuel Log, photos included (JSON inside). Declared in Info.plist.
    static let fuelLogBackup = UTType(exportedAs: "com.brianzandy.fuellog.backup", conformingTo: .json)
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.fuelLogBackup] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Asks before restoring a backup, restores it, and says what came back. Each screen that can
/// restore keeps its own, so the alerts show on that screen.
@MainActor @Observable
final class RestoreFlow {
    struct Pending {
        let data: Data
        let backup: Backup

        var title: String { "Restore Backup from \(backup.createdAt.formatted(date: .abbreviated, time: .shortened))?" }

        var summary: String {
            func n(_ c: Int, _ w: String) -> String? { c == 0 ? nil : "\(c) \(w)\(c == 1 ? "" : "s")" }
            let parts = [n(backup.vehicles.count, "vehicle"), n(backup.fuel.count, "fill-up"), n(backup.services.count, "service record"),
                         n(backup.events.count, "event"), n(backup.expenses.count, "expense"), n(backup.drivers.count, "driver"),
                         n(backup.photos.count, "photo")].compactMap { $0 }
            return "It has " + parts.joined(separator: ", ") + ". Anything missing from your log is added back, and nothing is deleted. "
                + "Where both have the same record, the one changed most recently is kept."
        }
    }

    struct Message {
        let title: String
        let text: String
    }

    var pending: Pending?
    var message: Message?

    func prepare(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            pending = Pending(data: data, backup: try LogStore.readBackup(data))
        } catch {
            message = Message(title: "Couldn't Open Backup", text: error.localizedDescription)
        }
    }

    func restore(_ p: Pending, into store: LogStore) {
        pending = nil
        // Until the log has arrived, every record would look missing and older copies would
        // overwrite newer ones.
        guard store.isLoaded else {
            message = Message(title: "Still Loading", text: "Your log is still loading from iCloud. Try again once your vehicles appear.")
            return
        }
        do {
            let s = try store.restore(p.data)
            var lines: [String] = []
            if s.added > 0 { lines.append("Added back \(s.added) record\(s.added == 1 ? "" : "s").") }
            if s.updated > 0 { lines.append("Brought back the backup's copy of \(s.updated) record\(s.updated == 1 ? "" : "s").") }
            if s.photos > 0 { lines.append("Restored \(s.photos) photo\(s.photos == 1 ? "" : "s").") }
            if lines.isEmpty { lines.append("Your log already had everything in this backup.") }
            message = Message(title: "Restore Complete", text: lines.joined(separator: " "))
        } catch {
            message = Message(title: "Couldn't Restore", text: error.localizedDescription)
        }
    }
}

extension View {
    func restoreAlerts(_ flow: RestoreFlow, store: LogStore) -> some View {
        self
            .alert(flow.pending?.title ?? "", isPresented: Binding(get: { flow.pending != nil }, set: { if !$0 { flow.pending = nil } }),
                   presenting: flow.pending) { p in
                Button("Restore") { flow.restore(p, into: store) }
                Button("Cancel", role: .cancel) { flow.pending = nil }
            } message: { p in
                Text(p.summary)
            }
            .alert(flow.message?.title ?? "", isPresented: Binding(get: { flow.message != nil }, set: { if !$0 { flow.message = nil } }),
                   presenting: flow.message) { _ in
                Button("OK") { flow.message = nil }
            } message: { Text($0.text) }
    }
}

/// Settings › Backups: save everything to a file, restore from one, and the daily copies kept on this device.
struct BackupSection: View {
    @Environment(LogStore.self) private var store
    @AppStorage("autoBackup") private var autoBackup = true
    @State private var document: BackupDocument?
    @State private var working = false
    @State private var choosingFile = false
    @State private var flow = RestoreFlow()

    var body: some View {
        Section {
            Button {
                Task { await backUp() }
            } label: {
                Label(working ? "Preparing Backup…" : "Back Up Everything…", systemImage: "externaldrive.badge.checkmark")
            }
            .disabled(working || !store.isLoaded || store.vehicles.isEmpty)
            Button { choosingFile = true } label: {
                Label("Restore from File…", systemImage: "clock.arrow.circlepath")
            }
            .disabled(!store.isLoaded)
            Toggle(isOn: $autoBackup) {
                Label("Daily backup on this device", systemImage: "calendar.badge.clock")
            }
            NavigationLink {
                DeviceBackupsView()
            } label: {
                Label("Backups on This Device", systemImage: "internaldrive")
            }
        } header: {
            Text("Backups")
        } footer: {
            Text("A backup is one file with every vehicle, fill-up, service, event, expense, driver and photo. Keep it somewhere other than iCloud Drive. "
                 + "Restoring adds anything that's missing and never deletes.")
        }
        .background {
            Color.clear
                .fileExporter(isPresented: Binding(get: { document != nil }, set: { if !$0 { document = nil } }),
                              document: document, contentType: .fuelLogBackup,
                              defaultFilename: AutoBackup.name(for: .now)) { result in
                    if case .failure(let e) = result { flow.message = .init(title: "Couldn't Save Backup", text: e.localizedDescription) }
                }
        }
        .background {
            Color.clear
                .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.fuelLogBackup, .json]) { result in
                    guard let url = try? result.get() else { return }
                    flow.prepare(url)
                }
        }
        .restoreAlerts(flow, store: store)
    }

    private func backUp() async {
        working = true
        defer { working = false }
        let (data, missing) = await store.makeBackup()
        if missing > 0 {
            flow.message = .init(title: "Some Photos Are Still Downloading",
                                 text: "\(missing) photo\(missing == 1 ? " is" : "s are") still coming down from iCloud and won't be in this backup. Try again in a minute for a complete one.")
        }
        document = BackupDocument(data: data)
    }
}

/// The daily backups kept on this device, with Restore and Share for each.
struct DeviceBackupsView: View {
    @Environment(LogStore.self) private var store
    @State private var entries: [AutoBackup.Entry] = []
    @State private var flow = RestoreFlow()

    var body: some View {
        Form {
            if entries.isEmpty {
                Text("None yet. Fuel Log makes one the first time you open it each day.")
                    .foregroundStyle(.secondary)
            } else {
                Section {
                    ForEach(entries) { entry in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                                Text(ByteCountFormatter.string(fromByteCount: Int64(entry.size), countStyle: .file))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            ShareLink(item: entry.url) {
                                Image(systemName: "square.and.arrow.up")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Share")
                            Button("Restore") { flow.prepare(entry.url) }
                                .disabled(!store.isLoaded)
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                } footer: {
                    Text("The last 7 days are kept. These stay on this device, apart from iCloud Drive, so they survive a problem with iCloud.")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Backups on This Device")
        .onAppear { entries = AutoBackup.list() }
        .restoreAlerts(flow, store: store)
    }
}
