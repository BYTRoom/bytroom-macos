import AppKit
import ServiceManagement
import SwiftUI

/// Uses the system login-items service; users can also change it in System Settings.
final class LoginItemModel: ObservableObject {
    static let shared = LoginItemModel()
    @Published private(set) var status = SMAppService.mainApp.status
    @Published private(set) var errorMessage = UserDefaults.standard.string(forKey: "loginItemLastError")
    private let attemptedKey = "loginItemDefaultAttempted"

    var requested: Bool { status == .enabled || status == .requiresApproval }
    var detail: String {
        if let errorMessage { return errorMessage }
        switch status {
        case .enabled: return "BytRoom starts in the menu bar when you sign in."
        case .requiresApproval: return "Approval is needed in System Settings → Login Items."
        case .notFound: return "Open the built BytRoom app bundle to use this setting."
        default: return "BytRoom starts only when you open it."
        }
    }

    func configureOnFirstLaunch() {
        refresh()
        guard !UserDefaults.standard.bool(forKey: attemptedKey) else { return }
        // Only record a completed registration, so a transient failure can be retried.
        if status != .enabled && status != .requiresApproval { setEnabled(true) }
        if status == .enabled || status == .requiresApproval {
            UserDefaults.standard.set(true, forKey: attemptedKey)
        }
    }

    func refresh() {
        let current = SMAppService.mainApp.status
        if current != status {
            errorMessage = nil
            UserDefaults.standard.removeObject(forKey: "loginItemLastError")
        }
        status = current
    }

    func setEnabled(_ enabled: Bool) {
        errorMessage = nil
        do {
            if enabled {
                if status != .enabled && status != .requiresApproval { try SMAppService.mainApp.register() }
            } else if status == .enabled || status == .requiresApproval {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            errorMessage = "Could not update login items: \(error.localizedDescription)"
        }
        UserDefaults.standard.set(errorMessage, forKey: "loginItemLastError")
        refresh()
        if !enabled && errorMessage == nil { UserDefaults.standard.set(true, forKey: attemptedKey) }
    }
}
