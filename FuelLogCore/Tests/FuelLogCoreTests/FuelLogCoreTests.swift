import Foundation
import Testing
import CoreGraphics
import ImageIO
@testable import FuelLogCore

private let sample = """
"Type","MPG","Date","Time","Vehicle","Odometer","Filled Up","Cost/Gallon","Gallons","Total Cost","Octane","Gas Brand","Location","Tags","Payment Type","Tire Pressure","Notes","Services"
"Gas","0.0","2022-01-01","8:12 AM","SOLD ‘22 Toyota Tacoma","1,000","Full","$3.000","10.000","$30.00","Regular [Octane: 87]","BP","BP","","VISA","0","",""
"Gas","20.0","2022-01-08","9:00 PM","SOLD ‘22 Toyota Tacoma","1,200","Full","$3.000","10.000","$30.00","","","","","","0","21.5",""
"Gas","0.0","2022-01-10","9:00 AM","SOLD ‘22 Toyota Tacoma","1,300","Partial","$3.000","4.000","$12.00","","","","","","0","",""
"Gas","25.0","2022-01-12","9:00 AM","SOLD ‘22 Toyota Tacoma","1,500","Full","$3.000","8.000","$24.00","","","","","","0","",""
"Service","0.0","2022-02-01","10:00 AM","SOLD ‘22 Toyota Tacoma","2,000","","","","$89.99","","","Dealer","","","0","","Oil Filter, Engine Oil"
"Gas","0.0","2020-01-14","10:00 AM","RENTAL ‘20 Toyota Corolla","300","Full","$2.179","8.0","$18.00","","","","","","0","Filled up when picked up",""
"""

@Test func csvHandlesQuotesAndCommas() {
    let rows = CSV.parse("a,\"b, c\",\"say \"\"hi\"\"\"\r\n1,2,3\n")
    #expect(rows == [["a", "b, c", "say \"hi\""], ["1", "2", "3"]])
}

@Test func vehicleNames() {
    #expect(FuellyImporter.parseVehicleName("SOLD ‘22 Toyota Tacoma") == ("Toyota Tacoma", 2022, .sold))
    #expect(FuellyImporter.parseVehicleName("RENTAL ‘18 Toyota RAV4") == ("Toyota RAV4", 2018, .rental))
    #expect(FuellyImporter.parseVehicleName("‘26 BMW X5") == ("BMW X5", 2026, .active))
    #expect(FuellyImporter.parseVehicleName("Daily Driver") == ("Daily Driver", nil, .active))
}

@Test func importsSample() throws {
    let r = try FuellyImporter.parse(sample)
    #expect(r.vehicles.count == 2)
    #expect(r.fuel.count == 5)
    #expect(r.services.count == 1)
    #expect(r.services[0].items == ["Oil Filter", "Engine Oil"])
    #expect(r.services[0].cost == 89.99)
    #expect(r.fuel[0].odometer == 1000)
    #expect(r.fuel[0].octane == 87)
    #expect(r.fuel[1].dashboardMPG == 21.5)
    #expect(r.fuel[1].notes == "")
    #expect(r.fuel[2].fill == .partial)
    #expect(r.fuel[4].notes == "Filled up when picked up")
}

@Test func economyCarriesPartialsAndComparesDashboard() throws {
    let r = try FuellyImporter.parse(sample)
    let tacoma = r.fuel.filter { $0.vehicleID == r.vehicles[0].id }
    let tanks = Economy.tanks(tacoma)
    #expect(tanks.count == 2)
    let first = try #require(tanks[tacoma[1].id])
    #expect(first.mpg == 20)
    #expect(abs(first.dashboardErrorPercent! - 7.5) < 0.001)
    // Partial (4 gal) rolls into the next full fill-up: 300 mi / 12 gal.
    #expect(tanks[tacoma[3].id]?.mpg == 25)

    let s = Economy.summary(tacoma, tanks: tanks)
    #expect(s.averageMPG == 500.0 / 22.0)
    #expect(s.dashboardTanks == 1)
    #expect(abs(s.dashboardErrorPercent! - 7.5) < 0.001)
    #expect(s.totalCost == 96)
}

@Test func missedFillUpRestartsCalculation() {
    let v = UUID()
    let entries = [
        FuelEntry(vehicleID: v, odometer: 100, gallons: 10),
        FuelEntry(vehicleID: v, odometer: 600, gallons: 5, missedPrevious: true),
        FuelEntry(vehicleID: v, odometer: 900, gallons: 10),
    ]
    let tanks = Economy.tanks(entries)
    #expect(tanks.count == 1)
    #expect(tanks[entries[2].id]?.mpg == 30)
}

@MainActor @Test func storeRoundTripAndReimport() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "FuelLogTest-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = LogStore()
    await store.open(root: dir)
    let first = try store.importFuelly(sample)
    #expect(first.vehiclesAdded == 2 && first.fuelAdded == 5 && first.servicesAdded == 1)
    let again = try store.importFuelly(sample)
    #expect(again.vehiclesAdded == 0 && again.fuelAdded == 0 && again.duplicatesSkipped == 6)
    await store.flush()

    let reopened = LogStore()
    await reopened.open(root: dir)
    #expect(reopened.vehicles.count == 2)
    #expect(reopened.fuelEntries.count == 5)
    #expect(reopened.services.count == 1)
    #expect(reopened.vehicles.first?.status == .rental)

    reopened.delete(reopened.vehicles[0])
    await reopened.flush()
    let third = LogStore()
    await third.open(root: dir)
    #expect(third.vehicles.count == 1)
    #expect(third.fuelEntries.count == 4)
}

/// Checks a real export when FUELLY_CSV points at one: our MPG should match Fuelly's own column.
@Test(.enabled(if: ProcessInfo.processInfo.environment["FUELLY_CSV"] != nil))
func realExportMatchesFuelly() throws {
    let path = ProcessInfo.processInfo.environment["FUELLY_CSV"]!
    let text = try String(contentsOfFile: path, encoding: .utf8)
    let r = try FuellyImporter.parse(text)
    let rows = CSV.parse(text)
    let header = rows[0]
    let mpgCol = header.firstIndex(of: "MPG")!
    let gas = rows.dropFirst().filter { $0[0] == "Gas" }
    #expect(gas.count == r.fuel.count)

    var tanks: [UUID: TankResult] = [:]
    for v in r.vehicles {
        tanks.merge(Economy.tanks(r.fuel.filter { $0.vehicleID == v.id })) { a, _ in a }
    }
    var mismatches: [String] = []
    for (entry, row) in zip(r.fuel, gas) {
        let theirs = Double(row[mpgCol]) ?? 0
        let ours = tanks[entry.id]?.mpg ?? 0
        if abs(theirs - ours) > 0.06 { mismatches.append("\(row[2]) \(row[4]): Fuelly \(theirs), ours \(ours)") }
    }
    print("Vehicles: \(r.vehicles.count), fill-ups: \(r.fuel.count), service: \(r.services.count)")
    print("Dashboard readings: \(r.fuel.filter { $0.dashboardMPG != nil }.count)")
    print("Warnings:\n  " + r.warnings.joined(separator: "\n  "))
    print("MPG mismatches (\(mismatches.count)):\n  " + mismatches.joined(separator: "\n  "))
    #expect(mismatches.count <= 1)
}

@MainActor @Test func vinAndPhotoRoundTrip() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "FuelLogTest-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LogStore()
    await store.open(root: dir)
    store.save(Vehicle(name: "Tacoma", vin: "5TFCZ5AN0NX000001"))
    let id = store.vehicles[0].id

    // A 400×200 solid image, encoded and shrunk to 100 px on its long side.
    let ctx = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
    let png = try #require(pngData(ctx.makeImage()!))
    let jpeg = try #require(PhotoProcessing.jpeg(from: png, maxPixel: 100))
    store.setPhoto(jpeg, for: id)
    let first = try #require(store.vehicles[0].photoID)
    store.setPhoto(jpeg, for: id)   // replacing removes the old file
    await store.flush()

    let reopened = LogStore()
    await reopened.open(root: dir)
    let v = try #require(reopened.vehicle(id))
    #expect(v.vin == "5TFCZ5AN0NX000001")
    let photo = try #require(v.photoID)
    #expect(photo != first)
    let image = try #require(await reopened.loadPhoto(photo, maxPixel: 50))
    #expect(image.width == 50 && image.height == 25)
    let files = try FileManager.default.contentsOfDirectory(atPath: dir.appending(path: "Photos").path)
    #expect(files == ["\(photo.uuidString).jpg"])
}

@Test func lastServicePicksNewestPerItem() {
    let car = UUID()
    let d = { (s: String) in ISO8601DateFormatter().date(from: s + "T12:00:00Z")! }
    let records = [
        ServiceRecord(vehicleID: car, date: d("2024-01-10"), odometer: 10_000, items: ["Engine Oil", "Oil Filter"]),
        ServiceRecord(vehicleID: car, date: d("2024-07-01"), odometer: 15_000, items: ["Engine Oil", "Exhaust System"]),
        ServiceRecord(vehicleID: car, date: d("2023-05-01"), odometer: 5_000, items: ["Tire Rotation"]),
    ]
    let last = LastService.latest(in: records)
    #expect(last.map(\.item) == ["Engine Oil", "Oil Filter", "Tire Rotation", "Exhaust System"])
    #expect(last[0].odometer == 15_000)
}

private func pngData(_ image: CGImage) -> Data? {
    let out = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest) ? out as Data : nil
}

@Test func reminderStatusUsesWhicheverComesFirst() {
    let car = UUID()
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let d = { (s: String) in ISO8601DateFormatter().date(from: s + "T12:00:00Z")! }
    let oil = ServiceRecord(vehicleID: car, date: d("2026-01-01"), odometer: 10_000, items: ["Engine Oil", "Oil Filter"])
    let reminder = ServiceReminder(vehicleID: car)   // defaults: 5,000 mi or 12 months
    #expect(reminder.intervalDescription == "Every 5,000 mi or 12 months")

    // 2,000 miles and 3 months in: fine. 30 mi/day → 3,000 mi left ≈ 100 days.
    var s = reminder.status(services: [oil], currentOdometer: 12_000, milesPerDay: 30, now: d("2026-04-01"), calendar: cal)
    #expect(s.level == .ok)
    #expect(s.milesLeft == 3_000)
    #expect(s.dueDate == d("2027-01-01"))
    let daysToMiles = s.estimatedMilesDate!.timeIntervalSince(d("2026-04-01")) / 86_400
    #expect(abs(daysToMiles - 100) < 0.01)
    #expect(s.nextDate == s.estimatedMilesDate)

    // 4,700 miles in: within 500 mi → soon.
    s = reminder.status(services: [oil], currentOdometer: 14_700, milesPerDay: nil, now: d("2026-04-01"), calendar: cal)
    #expect(s.level == .soon)

    // Low mileage but 13 months later: overdue by time.
    s = reminder.status(services: [oil], currentOdometer: 11_000, milesPerDay: nil, now: d("2027-02-01"), calendar: cal)
    #expect(s.level == .overdue)

    // Over the mileage: overdue. Item matching ignores case.
    var lower = reminder
    lower.item = "engine oil"
    s = lower.status(services: [oil], currentOdometer: 15_500, milesPerDay: nil, now: d("2026-04-01"), calendar: cal)
    #expect(s.level == .overdue && s.milesLeft == -500)

    // Never logged.
    var rotate = reminder
    rotate.item = "Tire Rotation"
    #expect(rotate.status(services: [oil], currentOdometer: 12_000, milesPerDay: nil).level == .notLogged)

    // Time only.
    var timeOnly = reminder
    timeOnly.intervalMiles = nil
    timeOnly.intervalMonths = 6
    s = timeOnly.status(services: [oil], currentOdometer: 30_000, milesPerDay: 30, now: d("2026-04-01"), calendar: cal)
    #expect(s.level == .ok && s.milesLeft == nil && s.dueDate == d("2026-07-01"))
}

@MainActor @Test func remindersPersistAndCascade() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "FuelLogTest-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LogStore()
    await store.open(root: dir)
    let car = Vehicle(name: "X5")
    store.save(car)
    store.save(ServiceReminder(vehicleID: car.id, item: "Tire Rotation", intervalMiles: 7_500, intervalMonths: nil))
    await store.flush()

    let reopened = LogStore()
    await reopened.open(root: dir)
    #expect(reopened.reminders(for: car.id).first?.intervalMiles == 7_500)
    #expect(reopened.reminders(for: car.id).first?.intervalMonths == nil)
    reopened.delete(car)
    await reopened.flush()
    let third = LogStore()
    await third.open(root: dir)
    #expect(third.reminders.isEmpty)
}

@MainActor @Test func exportRoundTripsAndRestoresWithoutDuplicates() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "FuelLogTest-\(UUID())")
    let dir2 = FileManager.default.temporaryDirectory.appending(path: "FuelLogTest-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: dir2) }

    let store = LogStore()
    await store.open(root: dir)
    try store.importFuelly(sample)
    // A note with a comma and quotes, and a dashboard reading next to a real note, must survive.
    var e = store.fuelEntries[0]
    e.notes = "Road trip, \"highway\" mostly"
    e.dashboardMPG = 31.4
    store.save(e)
    let csv = store.exportCSV()

    let restored = LogStore()
    await restored.open(root: dir2)
    let summary = try restored.importFuelly(csv)
    #expect(summary.vehiclesAdded == store.vehicles.count)
    #expect(summary.fuelAdded == store.fuelEntries.count)
    #expect(summary.servicesAdded == store.services.count)
    #expect(Set(restored.vehicles.map(\.displayName)) == Set(store.vehicles.map(\.displayName)))
    #expect(Set(restored.vehicles.map(\.status)) == Set(store.vehicles.map(\.status)))
    let back = try #require(restored.fuelEntries.first { $0.id == e.id })
    #expect(back.notes == e.notes)
    #expect(back.dashboardMPG == 31.4)
    for v in store.vehicles {
        #expect(Economy.summary(restored.fuelEntries(for: v.id)).averageMPG
                == Economy.summary(store.fuelEntries(for: v.id)).averageMPG)
    }

    // Restoring the same backup again, or into the original store, adds nothing.
    #expect(try restored.importFuelly(csv).fuelAdded == 0)
    let again = try store.importFuelly(csv)
    #expect(again.vehiclesAdded == 0 && again.fuelAdded == 0 && again.servicesAdded == 0)
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["FUELLY_CSV"] != nil))
func realExportRoundTrips() async throws {
    let text = try String(contentsOfFile: ProcessInfo.processInfo.environment["FUELLY_CSV"]!, encoding: .utf8)
    let a = FileManager.default.temporaryDirectory.appending(path: "FuelLogTest-\(UUID())")
    let b = FileManager.default.temporaryDirectory.appending(path: "FuelLogTest-\(UUID())")
    defer { try? FileManager.default.removeItem(at: a); try? FileManager.default.removeItem(at: b) }
    let original = LogStore()
    await original.open(root: a)
    try original.importFuelly(text)
    let restored = LogStore()
    await restored.open(root: b)
    try restored.importFuelly(original.exportCSV())
    #expect(restored.vehicles.count == original.vehicles.count)
    #expect(restored.fuelEntries.count == original.fuelEntries.count)
    #expect(restored.services.count == original.services.count)
    for v in original.vehicles {
        let x = Economy.summary(original.fuelEntries(for: v.id)), y = Economy.summary(restored.fuelEntries(for: v.id))
        #expect(x.averageMPG == y.averageMPG && x.totalCost == y.totalCost && x.dashboardTanks == y.dashboardTanks, "\(v.displayName)")
    }
}

/// Importing the same file into an empty log on two devices (or before iCloud had synced) makes
/// two copies of everything. Once both copies meet, the store keeps one of each.
@MainActor @Test func duplicateImportsAreMergedWhenTheyMeet() async throws {
    let fm = FileManager.default
    let a = fm.temporaryDirectory.appending(path: "FuelLogDupA-\(UUID())")
    let b = fm.temporaryDirectory.appending(path: "FuelLogDupB-\(UUID())")
    defer { try? fm.removeItem(at: a); try? fm.removeItem(at: b) }

    let first = LogStore()
    await first.open(root: a)
    try first.importFuelly(sample)
    await first.flush()

    let second = LogStore()
    await second.open(root: b)
    try second.importFuelly(sample)
    // A reminder and a photo on the second copy of the Tacoma should survive the merge.
    let tacoma = try #require(second.vehicles.first { $0.status == .sold })
    second.save(ServiceReminder(vehicleID: tacoma.id))
    second.setPhoto(Data([0xFF, 0xD8, 0xFF]), for: tacoma.id)
    await second.flush()

    // "Sync": copy the second device's files into the first folder.
    for folder in try fm.contentsOfDirectory(atPath: b.path) {
        for name in try fm.contentsOfDirectory(atPath: b.appending(path: folder).path) {
            try fm.copyItem(at: b.appending(path: folder).appending(path: name),
                            to: a.appending(path: folder).appending(path: name))
        }
    }

    let merged = LogStore()
    await merged.open(root: a)
    #expect(merged.vehicles.count == 2)
    #expect(merged.fuelEntries.count == 5)
    #expect(merged.services.count == 1)
    #expect(merged.reminders.count == 1)
    #expect(merged.notice != nil)
    let keptTacoma = try #require(merged.vehicles.first { $0.status == .sold })
    #expect(merged.reminders.first?.vehicleID == keptTacoma.id)
    #expect(keptTacoma.photoID != nil)
    #expect(Set(merged.fuelEntries.map(\.vehicleID)).isSubset(of: Set(merged.vehicles.map(\.id))))
    await merged.flush()

    // The cleanup reached disk, and a second pass finds nothing to do.
    let again = LogStore()
    await again.open(root: a)
    #expect(again.vehicles.count == 2 && again.fuelEntries.count == 5 && again.services.count == 1)
    #expect(again.notice == nil)
    #expect(again.isLoaded)
}

@MainActor @Test func bulkDelete() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "FuelLogBulk-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LogStore()
    await store.open(root: dir)
    try store.importFuelly(sample)
    let tacoma = try #require(store.vehicles.first { $0.status == .sold })
    let fuel = Set(store.fuelEntries(for: tacoma.id).prefix(2).map(\.id))
    let service = Set(store.services(for: tacoma.id).map(\.id))
    store.deleteRecords(fuel: fuel, services: service)
    #expect(store.fuelEntries.count == 3 && store.services.isEmpty)
    store.deleteVehicles(Set(store.vehicles.map(\.id)))
    await store.flush()
    let reopened = LogStore()
    await reopened.open(root: dir)
    #expect(reopened.vehicles.isEmpty && reopened.fuelEntries.isEmpty)
}

@MainActor @Test func vehicleInfoRoundTripsAndOldFilesStillLoad() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "FuelLogInfo-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LogStore()
    await store.open(root: dir)

    var info = VehicleInfo()
    info.licensePlate = " abc 1234 "
    info.plateRegion = "MA"
    info.registrationExpires = Calendar.current.date(byAdding: .day, value: 10, to: .now)
    info.policyNumber = ""
    info.tirePressureFront = 35
    info.purchasePrice = 68_000
    store.save(Vehicle(name: "Audi SQ8", year: 2026, info: info.cleaned()))
    // A record written before VehicleInfo existed.
    let old = #"{"id":"11111111-2222-3333-4444-555555555555","name":"Old Car","status":"active","notes":"","modifiedAt":"2024-01-01T00:00:00Z"}"#
    try Data(old.utf8).write(to: dir.appending(path: "Vehicles/11111111-2222-3333-4444-555555555555.json"))
    await store.flush()

    let reopened = LogStore()
    await reopened.open(root: dir)
    #expect(reopened.vehicles.count == 2)
    let audi = try #require(reopened.vehicles.first { $0.name == "Audi SQ8" })
    #expect(audi.info?.licensePlate == "ABC 1234")
    #expect(audi.info?.policyNumber == nil)
    #expect(audi.info?.tirePressureFront == 35)
    #expect(audi.info?.hasInsurance == false && audi.info?.hasRegistration == true)
    let renewal = try #require(audi.info?.renewals.first)
    #expect(renewal.kind == .registration && renewal.daysLeft() == 10 && renewal.needsAttention())
    #expect(reopened.vehicles.first { $0.name == "Old Car" }?.info == nil)
}

@MainActor @Test func eventsSaveSellAndCascade() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "FuelLogEvents-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LogStore()
    await store.open(root: dir)
    let car = Vehicle(name: "BMW X5", year: 2025)
    store.save(car)
    store.save(VehicleEvent(vehicleID: car.id, date: .now.addingTimeInterval(-86_400 * 400), kind: .purchased, amount: 71_000))
    store.save(VehicleEvent(vehicleID: car.id, date: .now.addingTimeInterval(-86_400 * 100), kind: .roadTrip, title: "Maine"))
    store.save(VehicleEvent(vehicleID: car.id, kind: .sold, odometer: 18_200, amount: 52_500))
    #expect(store.vehicle(car.id)?.status == .sold)
    await store.flush()

    let reopened = LogStore()
    await reopened.open(root: dir)
    #expect(reopened.events(for: car.id).map(\.kind) == [.sold, .roadTrip, .purchased])
    #expect(reopened.event(.purchased, for: car.id)?.amount == 71_000)
    #expect(reopened.events.first { $0.kind == .roadTrip }?.displayTitle == "Maine")
    reopened.delete(reopened.vehicle(car.id)!)
    await reopened.flush()
    let third = LogStore()
    await third.open(root: dir)
    #expect(third.events.isEmpty)
}

@MainActor @Test func purchaseDetailsBecomeAnEvent() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "FuelLogMigrate-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LogStore()
    await store.open(root: dir)
    var info = VehicleInfo()
    info.purchaseDate = Date(timeIntervalSince1970: 1_741_000_000)
    info.purchasePrice = 38_450
    info.tireSize = "225/60R18"
    let car = Vehicle(name: "RAV4", info: info)
    store.save(car)
    await store.flush()

    for _ in 0..<2 {  // twice: the move happens once
        let reopened = LogStore()
        await reopened.open(root: dir)
        await reopened.flush()
        #expect(reopened.events.count == 1)
        let e = try #require(reopened.event(.purchased, for: car.id))
        #expect(e.amount == 38_450 && e.date == info.purchaseDate)
        let v = try #require(reopened.vehicle(car.id))
        #expect(v.info?.purchasePrice == nil && v.info?.purchaseDate == nil && v.info?.tireSize == "225/60R18")
    }
}

@Test func unknownEventKindsReadAsOther() throws {
    let json = #"{"id":"11111111-2222-3333-4444-555555555555","vehicleID":"11111111-2222-3333-4444-555555555556","date":"2026-01-01T00:00:00Z","kind":"teleported","title":"","notes":"","modifiedAt":"2026-01-01T00:00:00Z"}"#
    let d = JSONDecoder()
    d.dateDecodingStrategy = .iso8601
    let e = try d.decode(VehicleEvent.self, from: Data(json.utf8))
    #expect(e.kind == .other)
}

@MainActor @Test func driversAndCardPhotos() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "FuelLogDrivers-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let photos = dir.appending(path: "Photos")
    func photoFiles() throws -> Set<String> { Set(try FileManager.default.contentsOfDirectory(atPath: photos.path)) }
    let ctx = CGContext(data: nil, width: 86, height: 54, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 86, height: 54))
    let png = try #require(pngData(ctx.makeImage()!))
    let jpeg = try #require(PhotoProcessing.jpeg(from: png))

    let store = LogStore()
    await store.open(root: dir)
    let expires = Calendar.current.date(byAdding: .day, value: 20, to: .now)!
    store.save(Driver(name: "  zoe Park ", licenseNumber: " d123-456 ", licenseRegion: "NJ", licenseClass: "d",
                      licenseExpires: expires, restrictions: "  ").cleaned())
    store.save(Driver(name: "Alex Rivera"))
    #expect(store.drivers.map(\.name) == ["Alex Rivera", "zoe Park"])
    let zoe = store.drivers[1]
    #expect(zoe.licenseNumber == "D123-456" && zoe.licenseClass == "D" && zoe.restrictions == nil)
    #expect(zoe.initials == "ZP")
    #expect(zoe.licenseRenewal?.needsAttention() == true)

    store.setLicensePhoto(jpeg, driverID: zoe.id, side: .front)
    store.setLicensePhoto(jpeg, driverID: zoe.id, side: .back)
    let car = Vehicle(name: "Tacoma")
    store.save(car)
    store.setCardPhoto(jpeg, vehicleID: car.id, card: .insurance, side: .front)
    store.setCardPhoto(jpeg, vehicleID: car.id, card: .registration, side: .front)
    let oldInsurance = try #require(store.vehicle(car.id)?.info?.insuranceCard?.front)
    store.setCardPhoto(jpeg, vehicleID: car.id, card: .insurance, side: .front)   // replace
    await store.flush()
    #expect(try photoFiles().count == 4)

    let reopened = LogStore()
    await reopened.open(root: dir)
    let z = try #require(reopened.driver(zoe.id))
    #expect(z.licensePhotos?.all.count == 2)
    #expect(z.licenseRegion == "NJ")
    let info = try #require(reopened.vehicle(car.id)?.info)
    #expect(info.insuranceCard?.front != nil && info.insuranceCard?.front != oldInsurance)
    #expect(info.registrationCard?.front != nil && info.hasCards && !info.isEmpty)

    // Clearing the only card leaves no empty info behind; deleting cleans up the pictures.
    reopened.setCardPhoto(nil, vehicleID: car.id, card: .registration, side: .front)
    reopened.delete(z)
    await reopened.flush()
    #expect(try photoFiles().count == 1)
    reopened.delete(reopened.vehicle(car.id)!)
    await reopened.flush()
    #expect(try photoFiles().isEmpty)

    let third = LogStore()
    await third.open(root: dir)
    #expect(third.drivers.map(\.name) == ["Alex Rivera"])
}

@Test func driverFilesMissingNewFieldsStillLoad() throws {
    let json = #"{"id":"11111111-2222-3333-4444-555555555555","name":"Sam"}"#
    let d = JSONDecoder()
    d.dateDecodingStrategy = .iso8601
    let driver = try d.decode(Driver.self, from: Data(json.utf8))
    #expect(driver.name == "Sam" && driver.notes.isEmpty && driver.licensePhotos == nil)
}

private func tinyJPEG() throws -> Data {
    let ctx = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(red: 0, green: 1, blue: 0, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
    let png = try #require(pngData(ctx.makeImage()!))
    return try #require(PhotoProcessing.jpeg(from: png))
}

@MainActor @Test func backupRestoresEverythingWithoutDuplicates() async throws {
    let a = FileManager.default.temporaryDirectory.appending(path: "FuelLogBackupA-\(UUID())")
    let b = FileManager.default.temporaryDirectory.appending(path: "FuelLogBackupB-\(UUID())")
    defer { try? FileManager.default.removeItem(at: a); try? FileManager.default.removeItem(at: b) }
    let jpeg = try tinyJPEG()

    let store = LogStore()
    await store.open(root: a)
    let car = Vehicle(name: "Tacoma", year: 2022)
    store.save(car)
    store.setPhoto(jpeg, for: car.id)
    store.setCardPhoto(jpeg, vehicleID: car.id, card: .insurance, side: .front)
    let driver = Driver(name: "Jordan")
    store.save(driver)
    store.setLicensePhoto(jpeg, driverID: driver.id, side: .front)
    store.save(FuelEntry(vehicleID: car.id, odometer: 1000, gallons: 10, totalCost: 35, driverID: driver.id))
    store.save(ServiceRecord(vehicleID: car.id, items: ["Engine Oil"], photoIDs: store.savePhotos([jpeg])))
    store.save(VehicleEvent(vehicleID: car.id, kind: .accident, photoIDs: store.savePhotos([jpeg, jpeg]), driverID: driver.id))
    store.save(Expense(vehicleID: car.id, category: .insurance, amount: 120, repeats: .monthly))
    store.save(ServiceReminder(vehicleID: car.id, item: "Engine Oil", intervalMiles: 5000))
    await store.flush()
    #expect(store.allPhotoIDs.count == 6)

    let (data, missing) = await store.makeBackup()
    #expect(missing == 0)
    let parsed = try LogStore.readBackup(data)
    #expect(parsed.recordCount == 7 && parsed.photos.count == 6)

    // Into an empty log: everything comes back, photos too.
    let fresh = LogStore()
    await fresh.open(root: b)
    let s = try fresh.restore(data)
    #expect(s.added == 7 && s.photos == 6)
    await fresh.flush()
    let reopened = LogStore()
    await reopened.open(root: b)
    #expect(reopened.fuelEntries.first?.driverID == driver.id)
    #expect(reopened.events.first?.photoIDs?.count == 2)
    #expect(reopened.expenses.first?.repeats == .monthly)
    #expect(try FileManager.default.contentsOfDirectory(atPath: b.appending(path: "Photos").path).count == 6)

    // Again: nothing changes. A newer local edit wins over the backup's copy.
    var renamed = reopened.vehicle(car.id)!
    renamed.name = "Tacoma TRD"
    reopened.save(renamed)
    let again = try reopened.restore(data)
    #expect(again.added == 0 && again.photos == 0)
    #expect(reopened.vehicle(car.id)?.name == "Tacoma TRD")
    #expect(reopened.vehicles.count == 1 && reopened.fuelEntries.count == 1)

    // Deleted by mistake: restore brings it back.
    reopened.delete(reopened.expenses[0])
    #expect(try reopened.restore(data).added == 1)
    #expect(throws: LogStore.RestoreError.self) { try LogStore.readBackup(Data("{}".utf8)) }
}

@MainActor @Test func deletingRecordsRemovesTheirPhotos() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "FuelLogAttach-\(UUID())")
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LogStore()
    await store.open(root: dir)
    let car = Vehicle(name: "Civic")
    store.save(car)
    let jpeg = try tinyJPEG()
    store.save(ServiceRecord(vehicleID: car.id, items: ["Tires"], photoIDs: store.savePhotos([jpeg])))
    store.save(VehicleEvent(vehicleID: car.id, kind: .accident, photoIDs: store.savePhotos([jpeg])))
    store.save(Expense(vehicleID: car.id, category: .parking, amount: 20))
    await store.flush()
    let photos = dir.appending(path: "Photos")
    #expect(try FileManager.default.contentsOfDirectory(atPath: photos.path).count == 2)
    store.delete(store.vehicle(car.id)!)
    await store.flush()
    #expect(try FileManager.default.contentsOfDirectory(atPath: photos.path).isEmpty)
    #expect(store.expenses.isEmpty)
}

@MainActor @Test func automaticBackupOncePerDayKeepsTheNewest() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "FuelLogAuto-\(UUID())")
    let folder = dir.appending(path: "Backups")
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LogStore()
    await store.open(root: dir.appending(path: "log"))
    #expect(await AutoBackup.runIfDue(store, folder: folder) == nil)   // nothing to back up yet
    store.save(Vehicle(name: "Civic"))
    let day: TimeInterval = 86_400
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    for i in 0..<9 {
        #expect(await AutoBackup.runIfDue(store, folder: folder, keep: 7, now: start + Double(i) * day) != nil)
    }
    #expect(await AutoBackup.runIfDue(store, folder: folder, keep: 7, now: start + 8 * day) == nil)  // already done today
    #expect(AutoBackup.list(in: folder).count == 7)
}

@Test func repeatingExpensesAndOwnershipCost() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let jan15 = cal.date(from: DateComponents(year: 2026, month: 1, day: 15))!
    let jun20 = cal.date(from: DateComponents(year: 2026, month: 6, day: 20))!
    let car = UUID()
    let premium = Expense(vehicleID: car, date: jan15, category: .insurance, amount: 100, repeats: .monthly)
    #expect(premium.occurrences(until: jun20, calendar: cal).count == 6)   // Jan…Jun
    var ended = premium
    ended.endDate = cal.date(from: DateComponents(year: 2026, month: 3, day: 31))
    #expect(ended.total(until: jun20) == 300)
    let reg = Expense(vehicleID: car, date: jan15, category: .registration, amount: 80, repeats: .yearly)
    #expect(reg.occurrences(until: jun20).count == 1)
    #expect(Expense(vehicleID: car, date: jun20, amount: 5).occurrences(until: jan15).isEmpty)

    let fuel = [FuelEntry(vehicleID: car, date: jan15, odometer: 10_000, gallons: 10, totalCost: 40),
                FuelEntry(vehicleID: car, date: jun20, odometer: 14_000, gallons: 10, totalCost: 40)]
    let service = [ServiceRecord(vehicleID: car, date: jun20, odometer: 14_000, cost: 120)]
    let events = [VehicleEvent(vehicleID: car, date: jan15, kind: .purchased, amount: 30_000),
                  VehicleEvent(vehicleID: car, date: jun20, kind: .sold, amount: 27_000)]
    let cost = OwnershipCost(fuel: fuel, services: service, expenses: [premium, reg], events: events, now: .now)
    #expect(cost.slices.map(\.title) == ["Insurance", "Maintenance", "Fuel", "Registration & Taxes"])
    #expect(cost.spent == 600 + 120 + 80 + 80)
    #expect(cost.depreciation == 3_000)
    #expect(cost.total == 3_880)
    #expect(cost.miles == 4_000)
    #expect(abs((cost.perMile ?? 0) - 0.97) < 0.001)
    #expect(cost.until == jun20)   // stops counting once sold
}

@Test func nhtsaVINAndRecallParsing() throws {
    let decode = #"{"Count":1,"Results":[{"Make":"FORD","Model":"F-150","ModelYear":"2023","Trim":"XLT","Series":"","DisplacementL":"3.500000","EngineCylinders":"6","EngineConfiguration":"V-Shaped","DriveType":"4WD/4-Wheel Drive/4x4","FuelTypePrimary":"Gasoline","ElectrificationLevel":"","BodyClass":"Pickup"}]}"#
    let d = try NHTSA.parseDecode(Data(decode.utf8))
    #expect(d == NHTSA.Decoded(year: 2023, make: "Ford", model: "F-150", trim: "XLT", engine: "3.5L V6", drivetrain: "4WD", body: "Pickup"))
    #expect(d.summary == "2023 Ford F-150 XLT · 3.5L V6 · 4WD")

    let bmw = #"{"Results":[{"Make":"BMW","Model":"X3","ModelYear":"2011","Trim":"xDrive35i","DisplacementL":"3.0","EngineCylinders":"6","EngineConfiguration":"","DriveType":"AWD/All-Wheel Drive","FuelTypePrimary":"Gasoline"}]}"#
    let b = try NHTSA.parseDecode(Data(bmw.utf8))
    #expect(b.name == "BMW X3" && b.engine == "3.0L 6-cyl" && b.drivetrain == "AWD")

    let rav4 = #"{"Results":[{"Make":"TOYOTA","Model":"RAV4","ModelYear":"2025","DisplacementL":"2.5","EngineCylinders":"4","EngineConfiguration":"In-Line","FuelTypePrimary":"Gasoline","ElectrificationLevel":"Strong HEV (Hybrid Electric Vehicle)"}]}"#
    #expect(try NHTSA.parseDecode(Data(rav4.utf8)).engine == "2.5L I4 Gasoline Hybrid")
    #expect(throws: NHTSA.LookupError.self) { try NHTSA.parseDecode(Data(#"{"Results":[{"Make":"","Model":""}]}"#.utf8)) }

    let recalls = #"{"Count":2,"results":[{"NHTSACampaignNumber":"23V070000","parkIt":"False","ReportReceivedDate":"10/02/2023","Component":"POWER TRAIN:AUTOMATIC TRANSMISSION","Summary":"S","Consequence":"C","Remedy":"R"},{"NHTSACampaignNumber":"24V001000","parkIt":true,"ReportReceivedDate":"05/01/2024","Component":"AIR BAGS","Summary":"S2","Consequence":"C2","Remedy":"R2"}]}"#
    let r = try NHTSA.parseRecalls(Data(recalls.utf8))
    #expect(r.map(\.campaign) == ["24V001000", "23V070000"])
    #expect(r[0].parkIt && !r[1].parkIt)
    #expect(r[1].componentTitle == "Power Train: Automatic Transmission")
    let feb10 = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: r[1].date!)
    #expect(feb10.month == 2 && feb10.day == 10)
    #expect(NHTSA.isPlausibleVIN("1FTFW1E50PFA12345") && !NHTSA.isPlausibleVIN("1FTFW1E50PFA1234O"))
}

@Test func expenseEndDateCountsItsOwnDay() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let start = cal.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 14))!
    let end = cal.date(from: DateComponents(year: 2026, month: 3, day: 15))!   // midnight, as the form sets it
    let e = Expense(vehicleID: UUID(), date: start, category: .insurance, amount: 100, repeats: .monthly, endDate: end)
    #expect(e.occurrences(until: .now, calendar: cal).count == 3)
}

@Test func stationStatsGroupAndRank() {
    let car = UUID()
    let d = { (day: Int) in Date(timeIntervalSince1970: 1_800_000_000 + Double(day) * 86_400) }
    let entries = [
        FuelEntry(vehicleID: car, date: d(1), gallons: 10, totalCost: 30, station: "Costco"),
        FuelEntry(vehicleID: car, date: d(2), gallons: 20, totalCost: 62, station: "costco "),
        FuelEntry(vehicleID: car, date: d(3), gallons: 10, totalCost: 35, station: "Shell"),
        FuelEntry(vehicleID: car, date: d(4), gallons: 5, station: "COSTCO"),
        FuelEntry(vehicleID: car, date: d(5), gallons: 8, totalCost: 28, station: ""),
    ]
    let stats = StationStat.from(entries)
    #expect(stats.map(\.name) == ["Costco", "Shell"])
    #expect(stats[0].fillUps == 3)
    #expect(abs((stats[0].averagePrice ?? 0) - 92.0 / 30.0) < 0.0001)   // unpriced fill-up left out
    #expect(stats[1].averagePrice == 3.5)
    #expect(abs((StationStat.overallAveragePrice(entries) ?? 0) - 155.0 / 48.0) < 0.0001)
    #expect(StationStat.initials("BP") == "BP")
    #expect(StationStat.initials("Circle K") == "CK")
    #expect(StationStat.initials("Costco") == "C")
    #expect(StationStat.initials("76") == "76")
    #expect(StationStat.initials("Love's Travel Stop") == "LT")
    #expect(StationStat.initials("") == "?")
}

@Test func mapPlacesGetShortStationNames() {
    let yours = ["Costco", "Shell"]
    #expect(StationStat.shortName(forPlace: "Costco Gasoline", yours: yours) == "Costco")
    #expect(StationStat.shortName(forPlace: "Fowler\u{2019}s Gulf: Auto Repair and Fuel", yours: yours) == "Gulf")
    #expect(StationStat.shortName(forPlace: "ExxonMobil", yours: yours) == "ExxonMobil")
    #expect(StationStat.shortName(forPlace: "Phillips 66 - Route 1", yours: yours) == "Phillips 66")
    #expect(StationStat.shortName(forPlace: "Love's Travel Stop", yours: yours) == "Love's")
    #expect(StationStat.shortName(forPlace: "Joe's Fuel - Main St", yours: yours) == "Joe's Fuel")
    #expect(StationStat.shortName(forPlace: "Shellbrook Market", yours: yours) == "Shellbrook Market")  // whole words only
    #expect(StationStat.shortName(forPlace: "Princeton U-Save Auto Rentals") == "Princeton U-Save Auto Rentals")
}

@Test func pumpMathFillsInTheThird() {
    // Gallons and total typed, price carried over from the last fill-up: the price is replaced.
    let price = PumpMath.solve(gallons: 12.5, price: 2.79, total: 41.25, typed: [.gallons, .total])
    #expect(price?.field == .price && price?.value == 3.3)
    // Gallons and price typed: the total, to the cent.
    let total = PumpMath.solve(gallons: 10.123, price: 3.459, total: nil, typed: [.gallons, .price])
    #expect(total?.field == .total && total?.value == 35.02)
    // Price and total typed: gallons, to 3 places.
    let gallons = PumpMath.solve(gallons: nil, price: 3.299, total: 40, typed: [.price, .total])
    #expect(gallons?.field == .gallons && gallons?.value == 12.125)
    // All three typed: the oldest is the one worked out again.
    let again = PumpMath.solve(gallons: 10, price: 3, total: 40, typed: [.price, .gallons, .total])
    #expect(again?.field == .price && again?.value == 4)
    // A field typed twice counts once, at its latest place.
    let twice = PumpMath.solve(gallons: 10, price: 3, total: 40, typed: [.gallons, .total, .gallons])
    #expect(twice?.field == .price)
    // One typed, or a typed field since cleared: nothing to work out.
    #expect(PumpMath.solve(gallons: 10, price: 2.79, total: nil, typed: [.gallons]) == nil)
    #expect(PumpMath.solve(gallons: 10, price: 2.79, total: nil, typed: [.total, .gallons]) == nil)
    #expect(PumpMath.solve(gallons: 0, price: nil, total: 40, typed: [.gallons, .total]) == nil)
}

@Test func fillUpSummaryCoversTanksPartialsAndMissedFillUps() throws {
    let v = UUID()
    let day: (Int) -> Date = { Date(timeIntervalSince1970: 1_780_000_000 + Double($0) * 86_400) }
    let first = FuelEntry(vehicleID: v, date: day(0), odometer: 1000, gallons: 10, pricePerGallon: 3.0)
    let second = FuelEntry(vehicleID: v, date: day(7), odometer: 1300, gallons: 10, pricePerGallon: 3.2)          // 30 MPG
    let partial = FuelEntry(vehicleID: v, date: day(10), odometer: 1450, gallons: 4, pricePerGallon: 3.1, fill: .partial)
    let third = FuelEntry(vehicleID: v, date: day(14), odometer: 1660, gallons: 8, pricePerGallon: 3.0)           // 360 / 12 = 30
    let missed = FuelEntry(vehicleID: v, date: day(30), odometer: 2500, gallons: 9, pricePerGallon: 2.9, missedPrevious: true)
    let fourth = FuelEntry(vehicleID: v, date: day(37), odometer: 2860, gallons: 9, pricePerGallon: 2.8)          // 40 MPG
    let log = [first, second, partial, third, missed, fourth]

    let start = try #require(FillUpSummary(entryID: first.id, in: log))
    #expect(start.kind == .starting && start.milesSinceLast == nil)

    let tank = try #require(FillUpSummary(entryID: second.id, in: log))
    #expect(tank.kind == .tank && tank.tank?.mpg == 30 && tank.previousTank == nil)
    #expect(tank.milesSinceLast == 300 && tank.daysSinceLast == 7)
    #expect(abs((tank.priceChange ?? 0) - 0.2) < 0.0001)

    let open = try #require(FillUpSummary(entryID: partial.id, in: log))
    #expect(open.kind == .partial && open.openTankMiles == 150 && open.openTankGallons == 4)

    let withPartial = try #require(FillUpSummary(entryID: third.id, in: log))
    #expect(withPartial.partialsInTank == 1 && withPartial.tank?.mpg == 30)
    #expect(withPartial.mpgChange == 0 && withPartial.tankCost == 4 * 3.1 + 8 * 3.0)

    // A missed fill-up starts over, and its miles since the last one aren't shown.
    let restart = try #require(FillUpSummary(entryID: missed.id, in: log))
    #expect(restart.kind == .restarted && restart.milesSinceLast == nil && restart.tank == nil)

    // The next tank compares with the last real tank, skipping the missed stretch.
    let after = try #require(FillUpSummary(entryID: fourth.id, in: log))
    #expect(after.kind == .tank && after.tank?.mpg == 40 && after.previousTank?.mpg == 30)
    #expect(after.mpgChange == 10 && abs((after.mpgChangePercent ?? 0) - 33.333) < 0.01)
    #expect(after.tankCount == 3 && after.isBestTank)
    #expect(abs((after.averageMPG ?? 0) - (300 + 360 + 360) / 31.0) < 0.0001)

    #expect(FillUpSummary(entryID: UUID(), in: log) == nil)
}

@Test func unitConversionsRoundTrip() {
    let metric = UnitPreferences.metric
    #expect(abs(metric.distance(fromMiles: 100) - 160.9344) < 1e-9)
    #expect(abs(metric.volume(fromGallons: 1) - 3.785411784) < 1e-9)
    // 30 MPG is about 7.84 L/100 km and 12.75 km/L.
    #expect(abs(metric.economy(fromMPG: 30) - 7.8405) < 0.001)
    var kmpl = metric; kmpl.economy = .kmPerLiter
    #expect(abs(kmpl.economy(fromMPG: 30) - 12.754) < 0.001)
    var uk = UnitPreferences.us; uk.economy = .mpgImperial
    #expect(abs(uk.economy(fromMPG: 30) - 36.028) < 0.001)
    // $3.785/gal is $1.000/L.
    #expect(abs(metric.price(fromPerGallon: 3.785411784) - 1) < 1e-9)
    // Every conversion comes back to where it started.
    for prefs in [metric, kmpl, uk, .us] {
        #expect(abs(prefs.miles(fromDistance: prefs.distance(fromMiles: 1234.5)) - 1234.5) < 1e-9)
        #expect(abs(prefs.gallons(fromVolume: prefs.volume(fromGallons: 11.338)) - 11.338) < 1e-9)
        #expect(abs(prefs.mpg(fromEconomy: prefs.economy(fromMPG: 38.4)) - 38.4) < 1e-9)
        #expect(abs(prefs.perGallon(fromPrice: prefs.price(fromPerGallon: 3.459)) - 3.459) < 1e-9)
    }
    #expect(UnitPreferences.suggested(for: Locale(identifier: "en_US")).distance == .miles)
    #expect(UnitPreferences.suggested(for: Locale(identifier: "en_GB")).economy == .mpgImperial)
    let germany = UnitPreferences.suggested(for: Locale(identifier: "de_DE"))
    #expect(germany.economy == .litersPer100km && germany.currency == "EUR")
}
