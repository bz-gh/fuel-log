import Foundation
import Observation

/// Keeps the log in iCloud Drive as one JSON file per record:
///
///     iCloud Drive/Fuel Log/Vehicles/<id>.json
///     iCloud Drive/Fuel Log/Fill-ups/<id>.json
///     iCloud Drive/Fuel Log/Service/<id>.json
///
/// One file per record means two devices editing different fill-ups never conflict, and
/// iCloud only has to move the files that changed. Falls back to local storage when
/// iCloud Drive isn't available.
@MainActor @Observable
public final class LogStore {
    public enum Location: Equatable, Sendable {
        case loading
        case iCloud
        case local(reason: String)
    }

    public struct ImportSummary: Sendable {
        public var vehiclesAdded = 0
        public var fuelAdded = 0
        public var servicesAdded = 0
        public var duplicatesSkipped = 0
        public var warnings: [String] = []
    }

    public private(set) var vehicles: [Vehicle] = []
    public private(set) var fuelEntries: [FuelEntry] = []
    public private(set) var services: [ServiceRecord] = []
    public private(set) var location: Location = .loading
    public var lastError: String?

    @ObservationIgnored private var root: URL?
    @ObservationIgnored private let io = DispatchQueue(label: "FuelLog.io")
    @ObservationIgnored private var query: NSMetadataQuery?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var reloadTask: Task<Void, Never>?

    enum Folder: String, CaseIterable {
        case vehicles = "Vehicles"
        case fuel = "Fill-ups"
        case service = "Service"
    }

    public init() {}

    /// Finds iCloud Drive (or local storage) and loads the log.
    public func start(useICloud: Bool = true) async {
        guard location == .loading else { return }
        let (url, loc) = await Task.detached { () -> (URL, Location) in
            let fm = FileManager.default
            // Ask for the container named in Info.plist rather than "any", so a build without
            // the iCloud entitlement can't end up writing somewhere unexpected.
            let containerID = (Bundle.main.object(forInfoDictionaryKey: "NSUbiquitousContainers")
                               as? [String: Any])?.keys.first
            if useICloud, let containerID, let container = fm.url(forUbiquityContainerIdentifier: containerID) {
                return (container.appending(path: "Documents"), .iCloud)
            }
            let reason = fm.ubiquityIdentityToken == nil
                ? "Not signed in to iCloud, or iCloud Drive is off."
                : "The app isn't signed with an iCloud container."
            return (URL.applicationSupportDirectory.appending(path: "FuelLog"), .local(reason: reason))
        }.value
        await open(root: url, location: loc)
    }

    /// Opens a log at a specific folder. Used by tests.
    public func open(root url: URL, location loc: Location = .local(reason: "Custom folder")) async {
        root = url
        location = loc
        do {
            for folder in Folder.allCases {
                try FileManager.default.createDirectory(at: url.appending(path: folder.rawValue),
                                                        withIntermediateDirectories: true)
            }
        } catch {
            lastError = error.localizedDescription
        }
        await reload()
        if loc == .iCloud { startWatching() }
    }

    // MARK: Lookups

    public func vehicle(_ id: UUID?) -> Vehicle? {
        vehicles.first { $0.id == id }
    }

    public func fuelEntries(for vehicleID: UUID) -> [FuelEntry] {
        fuelEntries.filter { $0.vehicleID == vehicleID }
    }

    public func services(for vehicleID: UUID) -> [ServiceRecord] {
        services.filter { $0.vehicleID == vehicleID }
    }

    // MARK: Editing

    public func save(_ vehicle: Vehicle) {
        var v = vehicle
        v.modifiedAt = .now
        upsert(v, into: &vehicles)
        sortAll()
        write(v, folder: .vehicles, id: v.id)
    }

    public func save(_ entry: FuelEntry) {
        var e = entry
        e.modifiedAt = .now
        upsert(e, into: &fuelEntries)
        sortAll()
        write(e, folder: .fuel, id: e.id)
    }

    public func save(_ record: ServiceRecord) {
        var r = record
        r.modifiedAt = .now
        upsert(r, into: &services)
        sortAll()
        write(r, folder: .service, id: r.id)
    }

    public func delete(_ entry: FuelEntry) {
        fuelEntries.removeAll { $0.id == entry.id }
        remove(folder: .fuel, id: entry.id)
    }

    public func delete(_ record: ServiceRecord) {
        services.removeAll { $0.id == record.id }
        remove(folder: .service, id: record.id)
    }

    /// Deletes a vehicle and everything logged for it.
    public func delete(_ vehicle: Vehicle) {
        for e in fuelEntries(for: vehicle.id) { delete(e) }
        for r in services(for: vehicle.id) { delete(r) }
        vehicles.removeAll { $0.id == vehicle.id }
        remove(folder: .vehicles, id: vehicle.id)
    }

    // MARK: Import

    /// Imports a Fuelly/GasBuddy CSV. Rows already imported are skipped, so re-importing is safe.
    @discardableResult
    public func importFuelly(_ text: String) throws -> ImportSummary {
        let result = try FuellyImporter.parse(text)
        var summary = ImportSummary(warnings: result.warnings)

        var idMap: [UUID: UUID] = [:]
        for v in result.vehicles {
            if let existing = vehicles.first(where: { $0.importKey != nil && $0.importKey == v.importKey }) {
                idMap[v.id] = existing.id
            } else {
                save(v)
                summary.vehiclesAdded += 1
            }
        }

        var seen = Set(fuelEntries.compactMap(\.importKey) + services.compactMap(\.importKey))
        for var e in result.fuel {
            guard let key = e.importKey, seen.insert(key).inserted else { summary.duplicatesSkipped += 1; continue }
            e.vehicleID = idMap[e.vehicleID] ?? e.vehicleID
            save(e)
            summary.fuelAdded += 1
        }
        for var r in result.services {
            guard let key = r.importKey, seen.insert(key).inserted else { summary.duplicatesSkipped += 1; continue }
            r.vehicleID = idMap[r.vehicleID] ?? r.vehicleID
            save(r)
            summary.servicesAdded += 1
        }
        return summary
    }

    /// Waits until queued writes have reached disk.
    public func flush() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            io.async { c.resume() }
        }
    }

    // MARK: Disk

    private struct Snapshot: Sendable {
        var vehicles: [Vehicle] = []
        var fuel: [FuelEntry] = []
        var services: [ServiceRecord] = []
        var errors: [String] = []
    }

    public func reload() async {
        guard let root else { return }
        let snapshot = await withCheckedContinuation { (c: CheckedContinuation<Snapshot, Never>) in
            io.async { c.resume(returning: Self.load(root: root)) }
        }
        vehicles = snapshot.vehicles
        fuelEntries = snapshot.fuel
        services = snapshot.services
        sortAll()
        if let first = snapshot.errors.first {
            lastError = snapshot.errors.count == 1 ? first : "\(first) (and \(snapshot.errors.count - 1) more)"
        }
    }

    nonisolated private static func load(root: URL) -> Snapshot {
        var s = Snapshot()
        func read<T: Decodable>(_ folder: Folder, as: T.Type) -> [T] {
            let dir = root.appending(path: folder.rawValue)
            let fm = FileManager.default
            guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return [] }
            var out: [T] = []
            for name in names {
                // Not downloaded yet (older iCloud placeholder files): ask for it, pick it up next reload.
                if name.hasPrefix("."), name.hasSuffix(".icloud") {
                    let real = String(name.dropFirst().dropLast(".icloud".count))
                    try? fm.startDownloadingUbiquitousItem(at: dir.appending(path: real))
                    continue
                }
                guard name.hasSuffix(".json") else { continue }
                let url = dir.appending(path: name)
                resolveConflicts(at: url)
                var data: Data?
                var coordError: NSError?
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { u in
                    data = try? Data(contentsOf: u)
                }
                guard let data else { continue }
                do {
                    out.append(try decoder.decode(T.self, from: data))
                } catch {
                    s.errors.append("Couldn't read \(folder.rawValue)/\(name): \(error.localizedDescription)")
                }
            }
            return out
        }
        s.vehicles = read(.vehicles, as: Vehicle.self)
        s.fuel = read(.fuel, as: FuelEntry.self)
        s.services = read(.service, as: ServiceRecord.self)
        return s
    }

    /// Records are small and edited whole, so the newest copy wins.
    nonisolated private static func resolveConflicts(at url: URL) {
        guard let versions = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !versions.isEmpty,
              let current = NSFileVersion.currentVersionOfItem(at: url) else { return }
        let newest = ([current] + versions).max {
            ($0.modificationDate ?? .distantPast) < ($1.modificationDate ?? .distantPast)
        }
        if let newest, newest != current {
            _ = try? newest.replaceItem(at: url)
        }
        for v in versions { v.isResolved = true }
        try? NSFileVersion.removeOtherVersionsOfItem(at: url)
    }

    private func write<T: Encodable>(_ value: T, folder: Folder, id: UUID) {
        guard let root else { return }
        let url = root.appending(path: folder.rawValue).appending(path: "\(id.uuidString).json")
        let data: Data
        do {
            data = try Self.encoder.encode(value)
        } catch {
            lastError = error.localizedDescription
            return
        }
        io.async {
            var coordError: NSError?
            var writeError: Error?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { u in
                do { try data.write(to: u, options: .atomic) } catch { writeError = error }
            }
            if let err = writeError ?? coordError {
                let message = "Couldn't save: \(err.localizedDescription)"
                Task { @MainActor [weak self] in self?.lastError = message }
            }
        }
    }

    private func remove(folder: Folder, id: UUID) {
        guard let root else { return }
        let url = root.appending(path: folder.rawValue).appending(path: "\(id.uuidString).json")
        io.async {
            var coordError: NSError?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &coordError) { u in
                try? FileManager.default.removeItem(at: u)
            }
        }
    }

    /// Reloads whenever iCloud brings in changes from another device.
    private func startWatching() {
        let q = NSMetadataQuery()
        q.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        q.predicate = NSPredicate(format: "%K LIKE '*.json'", NSMetadataItemFSNameKey)
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: q, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.didChangeInCloud() }
            })
        }
        query = q
        q.start()
    }

    private func didChangeInCloud() {
        guard let q = query else { return }
        q.disableUpdates()
        for case let item as NSMetadataItem in q.results {
            let status = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String
            if status == NSMetadataUbiquitousItemDownloadingStatusNotDownloaded,
               let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            }
        }
        q.enableUpdates()

        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await self?.reload()
        }
    }

    // MARK: Helpers

    private func upsert<T: Identifiable>(_ value: T, into array: inout [T]) {
        if let i = array.firstIndex(where: { $0.id == value.id }) {
            array[i] = value
        } else {
            array.append(value)
        }
    }

    private func sortAll() {
        let order: [Vehicle.Status: Int] = [.active: 0, .rental: 1, .sold: 2]
        vehicles.sort {
            (order[$0.status]!, -($0.year ?? 0), $0.name) < (order[$1.status]!, -($1.year ?? 0), $1.name)
        }
        fuelEntries.sort { ($0.date, $0.odometer) > ($1.date, $1.odometer) }
        services.sort { $0.date > $1.date }
    }

    nonisolated(unsafe) private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    nonisolated(unsafe) private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
