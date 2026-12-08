import SwiftUI
import LocalAuthentication

/// Optional Face ID (or Touch ID / passcode) lock on drivers and card pictures. Once unlocked
/// they stay open until the app goes to the background.
@MainActor @Observable
final class PrivacyLock {
    static let shared = PrivacyLock()
    static let settingKey = "lockPrivateInfo"

    private(set) var isUnlocked = false

    var isEnabled: Bool {
        get { access(keyPath: \.isEnabledStorage); return isEnabledStorage }
        set { withMutation(keyPath: \.isEnabledStorage) { isEnabledStorage = newValue } }
    }
    @ObservationIgnored private var isEnabledStorage: Bool {
        get { UserDefaults.standard.bool(forKey: Self.settingKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.settingKey) }
    }

    /// True when drivers and cards can be shown.
    var isOpen: Bool { !isEnabled || isUnlocked }

    /// "Face ID", "Touch ID", "Optic ID" or "Passcode".
    var methodName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default:
            #if os(macOS)
            return "Password"
            #else
            return "Passcode"
            #endif
        }
    }

    var symbol: String {
        switch methodName {
        case "Face ID": "faceid"
        case "Touch ID": "touchid"
        case "Optic ID": "opticid"
        default: "lock.fill"
        }
    }

    /// Asks for Face ID (falling back to the passcode). Returns whether it succeeded.
    @discardableResult
    func authenticate(_ reason: String = "Show drivers and card pictures") async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // No passcode set on the device: nothing to check against, so don't lock the user out.
            isUnlocked = true
            return true
        }
        let ok = (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
        if ok { isUnlocked = true }
        return ok
    }

    func unlockIfNeeded() async -> Bool {
        isOpen ? true : await authenticate()
    }

    func lock() { isUnlocked = false }

    /// Turning the lock on or off both need the owner, so someone else can't just switch it off.
    func setEnabled(_ on: Bool) async {
        guard on != isEnabled else { return }
        if await authenticate(on ? "Turn on the lock for drivers and cards" : "Turn off the lock for drivers and cards") {
            isEnabled = on
        }
    }
}

/// Shown in place of locked content.
struct LockedView: View {
    var title = "Drivers Are Locked"
    @State private var lock = PrivacyLock.shared

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "lock.fill")
        } description: {
            Text("Unlock with \(lock.methodName) to see license details and card pictures.")
        } actions: {
            Button("Unlock") { Task { await lock.authenticate() } }
                .buttonStyle(.borderedProminent)
        }
    }
}

/// The Settings toggle.
struct PrivacyLockSection: View {
    @State private var lock = PrivacyLock.shared

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { lock.isEnabled }, set: { on in Task { await lock.setEnabled(on) } })) {
                Label("Require \(lock.methodName)", systemImage: lock.symbol)
            }
        } header: {
            Text("Privacy")
        } footer: {
            Text("Ask for \(lock.methodName) before showing drivers, license numbers and pictures of licenses and cards. They lock again when you leave the app.")
        }
    }
}
