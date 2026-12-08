import Foundation
import CoreGraphics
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
    public private(set) var reminders: [ServiceReminder] = []
    /// Newest first.
    public private(set) var events: [VehicleEvent] = []
    /// Alphabetical.
    public private(set) var drivers: [Driver] = []
    /// Newest first.
    public private(set) var expenses: [Expense] = []
    /// Goes up on every change, local or from iCloud, so the app can react (e.g. reschedule notifications).
    public private(set) var changeCount = 0
    public private(set) var location: Location = .loading
    public var lastError: String?
    /// Goes up on every reload, so photo views know to look again for pictures that finished downloading.
    public private(set) var photoRevision = 0
    /// False until the log has been read and, with iCloud, until iCloud has said which files exist
    /// (and the vehicles among them have arrived). Until then an empty log may just not be here yet.
    public private(set) var isLoaded = false
    /// A one-off message for the user, e.g. after duplicates from an earlier import were cleaned up.
    public var notice: String?

    @ObservationIgnored private var root: URL?
    @ObservationIgnored private let io = DispatchQueue(label: "FuelLog.io")
    @ObservationIgnored private var query: NSMetadataQuery?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    /// iCloud has finished its first look at the folder.
    @ObservationIgnored private var gathered = false
    /// Vehicle files iCloud knows about, downloaded or not.
    @ObservationIgnored private var cloudVehicleFiles = 0

    enum Folder: String, CaseIterable {
        case vehicles = "Vehicles"
        case fuel = "Fill-ups"
        case service = "Service"
        case photos = "Photos"
        case reminders = "Reminders"
        case events = "Events"
        case drivers = "Drivers"
        case expenses = "Expenses"
    }

    public init() {}

    @ObservationIgnored private var startTask: Task<Void, Never>?

    /// Finds iCloud Drive (or local storage) and loads the log. Safe to call more than once
    /// (the app and a Siri shortcut both may): later calls wait for the first.
    public func start(useICloud: Bool = true) async {
        if let startTask { return await startTask.value }
        guard location == .loading else { return }
        let task = Task { await performStart(useICloud: useICloud) }
        startTask = task
        await task.value
    }

    private func performStart(useICloud: Bool) async {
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
        if loc == .iCloud {
            startWatching()
            // Never leave the app saying "loading" forever if iCloud is slow or offline.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(20))
                self?.isLoaded = true
            }
        }
    }

    // MARK: Lookups

    public func vehicle(_ id: UUID?) -> Vehicle? {
        vehicles.first { $0.id == id }
    }

    public func fuelEntries(for vehicleID: UUID) -> [FuelEntry] {
        fuelEntries.filter { $0.vehicleID == vehicleID }
    }

    public func expenses(for vehicleID: UUID) -> [Expense] {
        expenses.filter { $0.vehicleID == vehicleID }
    }

    /// Everything this car has cost so far.
    public func ownershipCost(for vehicleID: UUID, now: Date = .now) -> OwnershipCost {
        OwnershipCost(fuel: fuelEntries(for: vehicleID), services: services(for: vehicleID),
                      expenses: expenses(for: vehicleID), events: events(for: vehicleID), now: now)
    }

    public func driver(_ id: UUID?) -> Driver? {
        drivers.first { $0.id == id }
    }

    public func events(for vehicleID: UUID) -> [VehicleEvent] {
        events.filter { $0.vehicleID == vehicleID }
    }

    /// The most recent event of a kind, e.g. when a car was bought.
    public func event(_ kind: VehicleEvent.Kind, for vehicleID: UUID) -> VehicleEvent? {
        events.first { $0.vehicleID == vehicleID && $0.kind == kind }
    }

    public func reminders(for vehicleID: UUID) -> [ServiceReminder] {
        reminders.filter { $0.vehicleID == vehicleID }.sorted { $0.item < $1.item }
    }

    /// Each reminder for a vehicle with where it stands, most urgent first.
    public func reminderStatuses(for vehicleID: UUID, now: Date = .now) -> [(reminder: ServiceReminder, status: ReminderStatus)] {
        let fuel = fuelEntries(for: vehicleID)
        let records = services(for: vehicleID)
        let odometer = (fuel.map(\.odometer) + records.compactMap(\.odometer)).max()
        let rate = Economy.milesPerDay(fuel, now: now)
        return reminders(for: vehicleID)
            .map { ($0, $0.status(services: records, currentOdometer: odometer, milesPerDay: rate, now: now)) }
            .sorted { $0.status.level != $1.status.level ? $0.status.level > $1.status.level : ($0.status.progress ?? 0) > ($1.status.progress ?? 0) }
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

    public func save(_ reminder: ServiceReminder) {
        var r = reminder
        r.modifiedAt = .now
        upsert(r, into: &reminders)
        write(r, folder: .reminders, id: r.id)
    }

    /// Saves an event. Logging a sale also marks the car as sold.
    public func save(_ event: VehicleEvent) {
        var e = event
        e.modifiedAt = .now
        upsert(e, into: &events)
        sortAll()
        write(e, folder: .events, id: e.id)
        if e.kind == .sold, var v = vehicle(e.vehicleID), v.status != .sold {
            v.status = .sold
            save(v)
        }
    }

    public func save(_ driver: Driver) {
        var d = driver
        d.modifiedAt = .now
        upsert(d, into: &drivers)
        sortAll()
        write(d, folder: .drivers, id: d.id)
    }

    public func save(_ expense: Expense) {
        var e = expense
        e.modifiedAt = .now
        upsert(e, into: &expenses)
        sortAll()
        write(e, folder: .expenses, id: e.id)
    }

    public func delete(_ expense: Expense) {
        expenses.removeAll { $0.id == expense.id }
        remove(folder: .expenses, id: expense.id)
    }

    /// Deletes a driver and the pictures of their license.
    public func delete(_ driver: Driver) {
        for photo in driver.licensePhotos?.all ?? [] { removeFile(photoFile(photo)) }
        drivers.removeAll { $0.id == driver.id }
        remove(folder: .drivers, id: driver.id)
    }

    public func delete(_ event: VehicleEvent) {
        deletePhotos(event.photoIDs ?? [])
        events.removeAll { $0.id == event.id }
        remove(folder: .events, id: event.id)
    }

    public func delete(_ reminder: ServiceReminder) {
        reminders.removeAll { $0.id == reminder.id }
        remove(folder: .reminders, id: reminder.id)
    }

    public func delete(_ entry: FuelEntry) {
        fuelEntries.removeAll { $0.id == entry.id }
        remove(folder: .fuel, id: entry.id)
    }

    public func delete(_ record: ServiceRecord) {
        deletePhotos(record.photoIDs ?? [])
        services.removeAll { $0.id == record.id }
        remove(folder: .service, id: record.id)
    }

    /// Deletes several fill-ups and service records at once.
    public func deleteRecords(fuel fuelIDs: Set<UUID>, services serviceIDs: Set<UUID>) {
        for e in fuelEntries where fuelIDs.contains(e.id) { delete(e) }
        for r in services where serviceIDs.contains(r.id) { delete(r) }
    }

    /// Deletes several vehicles and everything logged for them.
    public func deleteVehicles(_ ids: Set<UUID>) {
        for v in vehicles where ids.contains(v.id) { delete(v) }
    }

    /// Deletes a vehicle and everything logged for it.
    public func delete(_ vehicle: Vehicle) {
        for e in fuelEntries(for: vehicle.id) { delete(e) }
        for r in services(for: vehicle.id) { delete(r) }
        for r in reminders(for: vehicle.id) { delete(r) }
        for e in events(for: vehicle.id) { delete(e) }
        for e in expenses(for: vehicle.id) { delete(e) }
        if let photo = vehicle.photoID { removeFile(photoFile(photo)) }
        for photo in vehicle.info?.cardPhotoIDs ?? [] { removeFile(photoFile(photo)) }
        vehicles.removeAll { $0.id == vehicle.id }
        remove(folder: .vehicles, id: vehicle.id)
    }

    // MARK: Photos

    /// Sets or clears a vehicle's photo. Pass JPEG data, e.g. from `PhotoProcessing.jpeg(from:)`.
    public func setPhoto(_ jpeg: Data?, for vehicleID: UUID) {
        guard var v = vehicle(vehicleID) else { return }
        let old = v.photoID
        if let jpeg {
            let id = UUID()
            writeData(jpeg, to: photoFile(id))
            v.photoID = id
        } else {
            v.photoID = nil
        }
        save(v)
        if let old { removeFile(photoFile(old)) }
    }

    /// Which card on a vehicle.
    public enum VehicleCard: Sendable { case insurance, registration }

    /// Sets or clears one side of a vehicle's insurance card or registration.
    public func setCardPhoto(_ jpeg: Data?, vehicleID: UUID, card: VehicleCard, side: CardPhotos.Side) {
        guard var v = vehicle(vehicleID) else { return }
        var info = v.info ?? VehicleInfo()
        var photos = (card == .insurance ? info.insuranceCard : info.registrationCard) ?? CardPhotos()
        photos[side] = replacePhoto(photos[side], with: jpeg)
        if card == .insurance { info.insuranceCard = photos.isEmpty ? nil : photos }
        else { info.registrationCard = photos.isEmpty ? nil : photos }
        v.info = info.isEmpty ? nil : info
        save(v)
    }

    /// Sets or clears one side of a driver's license.
    public func setLicensePhoto(_ jpeg: Data?, driverID: UUID, side: CardPhotos.Side) {
        guard var d = driver(driverID) else { return }
        var photos = d.licensePhotos ?? CardPhotos()
        photos[side] = replacePhoto(photos[side], with: jpeg)
        d.licensePhotos = photos.isEmpty ? nil : photos
        save(d)
    }

    /// Saves pictures (JPEG) for a record and returns their IDs, for `photoIDs`.
    public func savePhotos(_ jpegs: [Data]) -> [UUID] {
        jpegs.map { jpeg in
            let id = UUID()
            writeData(jpeg, to: photoFile(id))
            return id
        }
    }

    public func deletePhotos(_ ids: [UUID]) {
        for id in ids { removeFile(photoFile(id)) }
    }

    /// Writes the new picture (if any) under a fresh ID, deletes the old one, and returns the new ID.
    private func replacePhoto(_ old: UUID?, with jpeg: Data?) -> UUID? {
        var new: UUID?
        if let jpeg {
            let id = UUID()
            writeData(jpeg, to: photoFile(id))
            new = id
        }
        if let old { removeFile(photoFile(old)) }
        return new
    }

    /// Loads a vehicle photo scaled so its long side is at most `maxPixel`. Returns nil while
    /// iCloud is still downloading it; the next reload bumps `photoRevision` so callers can retry.
    public func loadPhoto(_ id: UUID, maxPixel: Int) async -> CGImage? {
        guard let url = photoFile(id) else { return nil }
        return await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            if !fm.fileExists(atPath: url.path) {
                try? fm.startDownloadingUbiquitousItem(at: url)
                return nil
            }
            var data: Data?
            var err: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { data = try? Data(contentsOf: $0) }
            return data.flatMap { PhotoProcessing.thumbnail($0, maxPixel: maxPixel) }
        }.value
    }

    private func photoFile(_ id: UUID) -> URL? {
        root?.appending(path: Folder.photos.rawValue).appending(path: "\(id.uuidString).jpg")
    }

    // MARK: Backup

    public struct RestoreSummary: Sendable, Equatable {
        public var added = 0
        public var updated = 0
        public var unchanged = 0
        public var photos = 0
    }

    /// Every photo the log refers to.
    public var allPhotoIDs: Set<UUID> {
        var ids = Set(vehicles.compactMap(\.photoID))
        for v in vehicles { ids.formUnion(v.info?.cardPhotoIDs ?? []) }
        for d in drivers { ids.formUnion(d.licensePhotos?.all ?? []) }
        for r in services { ids.formUnion(r.photoIDs ?? []) }
        for e in events { ids.formUnion(e.photoIDs ?? []) }
        return ids
    }

    /// The whole log and its photos as one file. Photos still downloading from iCloud are left out
    /// (`missingPhotos` says how many).
    public func makeBackup() async -> (data: Data, missingPhotos: Int) {
        var backup = Backup(vehicles: vehicles, fuel: fuelEntries, services: services, reminders: reminders,
                            events: events, drivers: drivers, expenses: expenses)
        let files = allPhotoIDs.compactMap { id in photoFile(id).map { (id, $0) } }
        let (photos, missing) = await withCheckedContinuation { (c: CheckedContinuation<([String: Data], Int), Never>) in
            io.async {
                var out: [String: Data] = [:]
                var missing = 0
                for (id, url) in files {
                    var data: Data?
                    var err: NSError?
                    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &err) { data = try? Data(contentsOf: $0) }
                    if let data { out[id.uuidString] = data } else {
                        missing += 1
                        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                    }
                }
                c.resume(returning: (out, missing))
            }
        }
        backup.photos = photos
        // Photos make this large; encode off the main thread.
        let frozen = backup
        let data = await Task.detached(priority: .utility) { (try? Self.encoder.encode(frozen)) ?? Data() }.value
        return (data, missing)
    }

    public enum RestoreError: Error, LocalizedError {
        case notABackup, tooNew
        public var errorDescription: String? {
            switch self {
            case .notABackup: "That file isn't a Fuel Log backup."
            case .tooNew: "That backup was made by a newer version of Fuel Log. Update the app, then try again."
            }
        }
    }

    /// Reads a backup without changing anything, e.g. to describe it before restoring.
    nonisolated public static func readBackup(_ data: Data) throws -> Backup {
        guard let backup = try? decoder.decode(Backup.self, from: data) else { throw RestoreError.notABackup }
        guard backup.version <= Backup.currentVersion else { throw RestoreError.tooNew }
        return backup
    }

    /// Brings back everything in a backup. Never deletes: records missing from the log are added,
    /// and a record that is in both keeps whichever copy was changed last. Restoring twice is harmless.
    @discardableResult
    public func restore(_ data: Data) throws -> RestoreSummary {
        let b = try Self.readBackup(data)
        var s = RestoreSummary()
        func merge<T: Identifiable & Equatable>(_ items: [T], into current: [T], modified: (T) -> Date, save: (T) -> Void) where T.ID == UUID {
            let byID = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            for item in items {
                if let mine = byID[item.id] {
                    if mine == item || modified(mine) >= modified(item) { s.unchanged += 1; continue }
                    s.updated += 1
                } else {
                    s.added += 1
                }
                save(item)
            }
        }
        // Saving stamps "now" as the change time; keep the backup's own stamp instead.
        merge(b.vehicles, into: vehicles, modified: \.modifiedAt) { v in upsert(v, into: &vehicles); write(v, folder: .vehicles, id: v.id) }
        merge(b.fuel, into: fuelEntries, modified: \.modifiedAt) { e in upsert(e, into: &fuelEntries); write(e, folder: .fuel, id: e.id) }
        merge(b.services, into: services, modified: \.modifiedAt) { r in upsert(r, into: &services); write(r, folder: .service, id: r.id) }
        merge(b.reminders, into: reminders, modified: \.modifiedAt) { r in upsert(r, into: &reminders); write(r, folder: .reminders, id: r.id) }
        merge(b.events, into: events, modified: \.modifiedAt) { e in upsert(e, into: &events); write(e, folder: .events, id: e.id) }
        merge(b.drivers, into: drivers, modified: \.modifiedAt) { d in upsert(d, into: &drivers); write(d, folder: .drivers, id: d.id) }
        merge(b.expenses, into: expenses, modified: \.modifiedAt) { e in upsert(e, into: &expenses); write(e, folder: .expenses, id: e.id) }
        sortAll()
        // Photos are never edited in place (a new picture gets a new ID), so add any that are missing.
        let fm = FileManager.default
        for (key, jpeg) in b.photos {
            guard let id = UUID(uuidString: key), let url = photoFile(id), !fm.fileExists(atPath: url.path) else { continue }
            writeData(jpeg, to: url)
            s.photos += 1
        }
        photoRevision += 1
        return s
    }

    // MARK: Import

    /// Imports a Fuelly/GasBuddy CSV. Rows already imported are skipped, so re-importing is safe.
    @discardableResult
    public func importFuelly(_ text: String) throws -> ImportSummary {
        let result = try FuellyImporter.parse(text)
        var summary = ImportSummary(warnings: result.warnings)

        var idMap: [UUID: UUID] = [:]
        for v in result.vehicles {
            if let existing = vehicles.first(where: { $0.id == v.id || ($0.importKey != nil && $0.importKey == v.importKey) }) {
                idMap[v.id] = existing.id
            } else {
                save(v)
                summary.vehiclesAdded += 1
            }
        }

        // Anything already here (by import key, or by ID for Fuel Log's own exports) is skipped.
        var seen = Set(fuelEntries.compactMap(\.importKey) + services.compactMap(\.importKey)
                       + fuelEntries.map { "fuellog|\($0.id.uuidString)" } + services.map { "fuellog|\($0.id.uuidString)" })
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

    /// The whole log as a Fuelly-style CSV (see `FuellyExporter`).
    public func exportCSV() -> String {
        FuellyExporter.csv(vehicles: vehicles, fuel: fuelEntries, services: services)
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
        var reminders: [ServiceReminder] = []
        var events: [VehicleEvent] = []
        var drivers: [Driver] = []
        var expenses: [Expense] = []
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
        reminders = snapshot.reminders
        events = snapshot.events
        drivers = snapshot.drivers
        expenses = snapshot.expenses
        photoRevision += 1
        changeCount += 1
        sortAll()
        if let first = snapshot.errors.first {
            lastError = snapshot.errors.count == 1 ? first : "\(first) (and \(snapshot.errors.count - 1) more)"
        }
        movePurchaseInfoToEvents()
        let removed = removeImportDuplicates()
        if removed > 0 {
            notice = "Removed \(removed) duplicate record\(removed == 1 ? "" : "s") left by importing the same file twice."
        }
        if !isLoaded, location != .loading,
           location != .iCloud || !vehicles.isEmpty || (gathered && cloudVehicleFiles == 0) {
            isLoaded = true
        }
    }

    /// Purchase date and price briefly lived in Vehicle Details; they're a Purchased event now.
    private func movePurchaseInfoToEvents() {
        for var v in vehicles {
            guard var info = v.info, info.purchaseDate != nil || info.purchasePrice != nil else { continue }
            if event(.purchased, for: v.id) == nil {
                // A fixed ID, so two devices migrating at once make the same event, not two.
                let id = UUID(uuidString: "00000000-0000-4000-8000-" + String(v.id.uuidString.suffix(12))) ?? UUID()
                save(VehicleEvent(id: id, vehicleID: v.id, date: info.purchaseDate ?? v.modifiedAt, kind: .purchased,
                                  amount: info.purchasePrice))
            }
            info.purchaseDate = nil
            info.purchasePrice = nil
            v.info = info.isEmpty ? nil : info
            save(v)
        }
    }

    /// Importing the same file twice before the first copy had synced in (e.g. on a fresh device)
    /// leaves two copies of everything. Records from the same source row share an import key, so
    /// keep one of each and delete the rest. The copy kept is the one with the lowest ID, so every
    /// device makes the same choice. Returns how many records were removed.
    @discardableResult
    public func removeImportDuplicates() -> Int {
        var removed = 0

        // Vehicles: keep one per import key and move everything logged for the others onto it.
        var mergedInto: [UUID: UUID] = [:]
        let keyedVehicles = Dictionary(grouping: vehicles.filter { $0.importKey != nil }) { $0.importKey! }
        for group in keyedVehicles.values where group.count > 1 {
            let sorted = group.sorted { $0.id.uuidString < $1.id.uuidString }
            var keeper = sorted[0]
            for extra in sorted.dropFirst() {
                mergedInto[extra.id] = keeper.id
                if keeper.photoID == nil, let photo = extra.photoID {
                    keeper.photoID = photo
                    save(keeper)
                } else if let photo = extra.photoID {
                    removeFile(photoFile(photo))
                }
                if keeper.info == nil, let info = extra.info {
                    keeper.info = info
                    save(keeper)
                } else {
                    for photo in extra.info?.cardPhotoIDs ?? [] { removeFile(photoFile(photo)) }
                }
                vehicles.removeAll { $0.id == extra.id }
                remove(folder: .vehicles, id: extra.id)
                removed += 1
            }
        }
        if !mergedInto.isEmpty {
            for var e in fuelEntries where mergedInto[e.vehicleID] != nil {
                e.vehicleID = mergedInto[e.vehicleID]!
                save(e)
            }
            for var r in services where mergedInto[r.vehicleID] != nil {
                r.vehicleID = mergedInto[r.vehicleID]!
                save(r)
            }
            for var e in events where mergedInto[e.vehicleID] != nil {
                e.vehicleID = mergedInto[e.vehicleID]!
                save(e)
            }
            for var e in expenses where mergedInto[e.vehicleID] != nil {
                e.vehicleID = mergedInto[e.vehicleID]!
                save(e)
            }
            for var r in reminders where mergedInto[r.vehicleID] != nil {
                r.vehicleID = mergedInto[r.vehicleID]!
                save(r)
            }
            // The same reminder may now exist twice on the merged vehicle.
            let keepers = Set(mergedInto.values)
            let groups = Dictionary(grouping: reminders.filter { keepers.contains($0.vehicleID) }) { "\($0.vehicleID)|\($0.item)" }
            for group in groups.values where group.count > 1 {
                for extra in group.sorted(by: { $0.id.uuidString < $1.id.uuidString }).dropFirst() { delete(extra) }
            }
        }

        // Fill-ups and service records: one per vehicle and import key.
        let fuelGroups = Dictionary(grouping: fuelEntries.filter { $0.importKey != nil }) { "\($0.vehicleID)|\($0.importKey!)" }
        for group in fuelGroups.values where group.count > 1 {
            for extra in group.sorted(by: { $0.id.uuidString < $1.id.uuidString }).dropFirst() {
                delete(extra)
                removed += 1
            }
        }
        let serviceGroups = Dictionary(grouping: services.filter { $0.importKey != nil }) { "\($0.vehicleID)|\($0.importKey!)" }
        for group in serviceGroups.values where group.count > 1 {
            for extra in group.sorted(by: { $0.id.uuidString < $1.id.uuidString }).dropFirst() {
                delete(extra)
                removed += 1
            }
        }
        return removed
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
        s.reminders = read(.reminders, as: ServiceReminder.self)
        s.events = read(.events, as: VehicleEvent.self)
        s.drivers = read(.drivers, as: Driver.self)
        s.expenses = read(.expenses, as: Expense.self)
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
        changeCount += 1
        guard let root else { return }
        let url = root.appending(path: folder.rawValue).appending(path: "\(id.uuidString).json")
        do {
            writeData(try Self.encoder.encode(value), to: url)
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func writeData(_ data: Data, to url: URL?) {
        guard let url else { return }
        io.async { [weak self] in
            var coordError: NSError?
            var writeError: Error?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { u in
                do { try data.write(to: u, options: .atomic) } catch { writeError = error }
            }
            if let err = writeError ?? coordError {
                let message = "Couldn't save: \(err.localizedDescription)"
                Task { @MainActor in self?.lastError = message }
            }
        }
    }

    private func remove(folder: Folder, id: UUID) {
        changeCount += 1
        removeFile(root?.appending(path: folder.rawValue).appending(path: "\(id.uuidString).json"))
    }

    private func removeFile(_ url: URL?) {
        guard let url else { return }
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
        q.predicate = NSPredicate(format: "%K LIKE '*.json' OR %K LIKE '*.jpg'", NSMetadataItemFSNameKey, NSMetadataItemFSNameKey)
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            let finished = name == .NSMetadataQueryDidFinishGathering
            observers.append(NotificationCenter.default.addObserver(forName: name, object: q, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.didChangeInCloud(finishedGathering: finished) }
            })
        }
        query = q
        q.start()
    }

    private func didChangeInCloud(finishedGathering: Bool) {
        guard let q = query else { return }
        if finishedGathering { gathered = true }
        q.disableUpdates()
        var vehicleFiles = 0
        for case let item as NSMetadataItem in q.results {
            if let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
               path.hasSuffix(".json"), path.contains("/\(Folder.vehicles.rawValue)/") {
                vehicleFiles += 1
            }
            let status = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String
            if status == NSMetadataUbiquitousItemDownloadingStatusNotDownloaded,
               let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            }
        }
        q.enableUpdates()
        cloudVehicleFiles = vehicleFiles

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
        events.sort { $0.date > $1.date }
        expenses.sort { $0.date > $1.date }
        drivers.sort { ($0.displayName.localizedLowercase, $0.id.uuidString) < ($1.displayName.localizedLowercase, $1.id.uuidString) }
    }

    nonisolated private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    nonisolated private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
