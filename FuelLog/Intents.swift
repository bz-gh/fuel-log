import AppIntents
import SwiftUI
import FuelLogCore

/// The one log the app and its Siri shortcuts share.
@MainActor
enum AppModel {
    static let store = LogStore()

    /// What a shortcut asked to show; ContentView presents it.
    @Observable final class Requests {
        var card: CardRequest?
        /// A car to log a fill-up for, from a home screen quick action.
        var fillUp: UUID?
    }
    static let requests = Requests()

    /// Opens the log if the app was launched by a shortcut, and waits for it to load (the store
    /// itself gives up waiting on iCloud after 20 seconds).
    static func ready() async -> LogStore {
        if store.location == .loading { await store.start() }
        for _ in 0..<250 where !store.isLoaded { try? await Task.sleep(for: .milliseconds(100)) }
        return store
    }
}

struct CardRequest: Identifiable {
    let id = UUID()
    let title: String
    let photos: CardPhotos
    /// Where to add a picture if there isn't one.
    let emptyHint: String
}

// MARK: - Entities

struct VehicleEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Vehicle"
    static let defaultQuery = VehicleQuery()
    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct VehicleQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [VehicleEntity] {
        let store = await AppModel.ready()
        return await MainActor.run { store.vehicles.filter { identifiers.contains($0.id) }.map(Self.entity) }
    }

    func suggestedEntities() async throws -> [VehicleEntity] {
        let store = await AppModel.ready()
        return await MainActor.run { store.vehicles.filter { $0.status == .active }.map(Self.entity) }
    }

    static func entity(_ v: Vehicle) -> VehicleEntity { VehicleEntity(id: v.id, name: v.name) }
}

struct DriverEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Driver"
    static let defaultQuery = DriverQuery()
    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct DriverQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [DriverEntity] {
        let store = await AppModel.ready()
        return await MainActor.run { store.drivers.filter { identifiers.contains($0.id) }.map(Self.entity) }
    }

    func suggestedEntities() async throws -> [DriverEntity] {
        let store = await AppModel.ready()
        return await MainActor.run { store.drivers.map(Self.entity) }
    }

    static func entity(_ d: Driver) -> DriverEntity { DriverEntity(id: d.id, name: d.displayName) }
}

// MARK: - Intents

struct ShowInsuranceCardIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Insurance Card"
    static let description = IntentDescription("Shows a car's insurance card full screen.")
    static let openAppWhenRun = true

    @Parameter(title: "Vehicle") var vehicle: VehicleEntity?

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = await AppModel.ready()
        let v = try await CardIntents.pickVehicle(vehicle, parameter: $vehicle, store: store) { $0.info?.insuranceCard?.isEmpty == false }
        AppModel.requests.card = CardRequest(title: "\(v.name) Insurance", photos: v.info?.insuranceCard ?? CardPhotos(),
                                             emptyHint: "Add a picture of the insurance card in \(v.name)'s Vehicle Details.")
        return .result()
    }
}

struct ShowRegistrationIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Registration"
    static let description = IntentDescription("Shows a car's registration full screen.")
    static let openAppWhenRun = true

    @Parameter(title: "Vehicle") var vehicle: VehicleEntity?

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = await AppModel.ready()
        let v = try await CardIntents.pickVehicle(vehicle, parameter: $vehicle, store: store) { $0.info?.registrationCard?.isEmpty == false }
        AppModel.requests.card = CardRequest(title: "\(v.name) Registration", photos: v.info?.registrationCard ?? CardPhotos(),
                                             emptyHint: "Add a picture of the registration in \(v.name)'s Vehicle Details.")
        return .result()
    }
}

struct ShowLicenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Driver's License"
    static let description = IntentDescription("Shows a driver's license full screen.")
    static let openAppWhenRun = true

    @Parameter(title: "Driver") var driver: DriverEntity?

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = await AppModel.ready()
        let d: Driver
        if let driver, let found = store.driver(driver.id) {
            d = found
        } else {
            let withPictures = store.drivers.filter { $0.licensePhotos?.isEmpty == false }
            let choices = withPictures.isEmpty ? store.drivers : withPictures
            guard let first = choices.first else { throw CardIntents.Problem.noDrivers }
            if choices.count == 1 {
                d = first
            } else {
                let picked = try await $driver.requestDisambiguation(among: choices.map(DriverQuery.entity),
                                                                     dialog: "Whose license?")
                d = store.driver(picked.id) ?? first
            }
        }
        AppModel.requests.card = CardRequest(title: "\(d.displayName)'s License", photos: d.licensePhotos ?? CardPhotos(),
                                             emptyHint: "Add pictures of \(d.displayName)'s license on the Drivers page.")
        return .result()
    }
}

enum CardIntents {
    enum Problem: Error, CustomLocalizedStringResourceConvertible {
        case noVehicles, noDrivers
        var localizedStringResource: LocalizedStringResource {
            switch self {
            case .noVehicles: "There are no vehicles in Tankful yet."
            case .noDrivers: "There are no drivers in Tankful yet."
            }
        }
    }

    /// The asked-for car; otherwise the only owned car with that card; otherwise ask which.
    @MainActor
    static func pickVehicle(_ asked: VehicleEntity?, parameter: IntentParameter<VehicleEntity?>, store: LogStore,
                            has: (Vehicle) -> Bool) async throws -> Vehicle {
        if let asked, let v = store.vehicle(asked.id) { return v }
        let owned = store.vehicles.filter { $0.status != .sold }
        let withCard = owned.filter(has)
        let choices = withCard.isEmpty ? owned : withCard
        guard let first = choices.first else { throw Problem.noVehicles }
        if choices.count == 1 { return first }
        let picked = try await parameter.requestDisambiguation(among: choices.map(VehicleQuery.entity), dialog: "Which car?")
        return store.vehicle(picked.id) ?? first
    }
}

struct FuelLogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ShowInsuranceCardIntent(),
                    phrases: ["Show my insurance card in \(.applicationName)",
                              "Show insurance card in \(.applicationName)",
                              "Show the \(\.$vehicle) insurance card in \(.applicationName)"],
                    shortTitle: "Insurance Card", systemImageName: "shield.lefthalf.filled")
        AppShortcut(intent: ShowLicenseIntent(),
                    phrases: ["Show my license in \(.applicationName)",
                              "Show my driver's license in \(.applicationName)",
                              "Show \(\.$driver)'s license in \(.applicationName)"],
                    shortTitle: "Driver's License", systemImageName: "person.text.rectangle")
        AppShortcut(intent: ShowRegistrationIntent(),
                    phrases: ["Show my registration in \(.applicationName)",
                              "Show the \(\.$vehicle) registration in \(.applicationName)"],
                    shortTitle: "Registration", systemImageName: "doc.text")
    }
}
