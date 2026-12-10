#if os(iOS)
import SwiftUI
import UIKit
import FuelLogCore

/// Home screen quick actions: touch and hold the app icon to log a fill-up for one of your cars.
enum QuickActions {
    static let logFillUp = "com.brianzandy.FuelLog.logFillUp"

    /// Your own cars, then rentals, most recently filled up first; iOS shows up to four.
    @MainActor
    static func update(_ store: LogStore) {
        let lastFill: (Vehicle) -> Date = { store.fuelEntries(for: $0.id).first?.date ?? .distantPast }
        let cars = [Vehicle.Status.active, .rental].flatMap { status in
            store.vehicles.filter { $0.status == status }.sorted { lastFill($0) > lastFill($1) }
        }
        UIApplication.shared.shortcutItems = cars.prefix(4).map { vehicle in
            UIApplicationShortcutItem(
                type: logFillUp,
                localizedTitle: vehicle.displayName,
                localizedSubtitle: String(localized: "Log Fill-up"),
                icon: UIApplicationShortcutIcon(systemImageName: "fuelpump.fill"),
                userInfo: ["vehicle": vehicle.id.uuidString as NSString]
            )
        }
    }

    /// Hands a chosen quick action to ContentView. True if it was one of ours.
    @MainActor
    @discardableResult
    static func handle(_ item: UIApplicationShortcutItem) -> Bool {
        guard item.type == logFillUp,
              let id = (item.userInfo?["vehicle"] as? String).flatMap(UUID.init(uuidString:)) else { return false }
        AppModel.requests.fillUp = id
        return true
    }
}

/// SwiftUI has no hook for quick actions, so a scene delegate receives them.
final class QuickActionAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = QuickActionSceneDelegate.self
        return config
    }
}

final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    /// Launched from a quick action.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let item = options.shortcutItem { QuickActions.handle(item) }
    }

    /// Already running.
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        completionHandler(QuickActions.handle(shortcutItem))
    }
}
#endif
