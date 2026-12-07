import Foundation
import ServiceManagement

/// Manages Launch at Login registration via `SMAppService.mainApp`.
@MainActor
final class LaunchAtLoginManager: ObservableObject {
    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var statusDescription: String = ""
    @Published var lastError: String?

    /// Extra status worth showing beside the toggle; nil when the toggle already says it all.
    var statusNote: String? {
        switch SMAppService.mainApp.status {
        case .enabled, .notRegistered:
            return nil
        default:
            return statusDescription
        }
    }

    init() {
        refresh()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        switch status {
        case .enabled:
            isEnabled = true
            statusDescription = "Enabled"
        case .requiresApproval:
            isEnabled = true
            statusDescription = "Requires approval in System Settings"
        case .notRegistered:
            isEnabled = false
            statusDescription = "Off"
        case .notFound:
            isEnabled = false
            statusDescription = "Unavailable outside .app bundle"
        @unknown default:
            isEnabled = false
            statusDescription = "Unknown"
        }
    }

    func setEnabled(_ enabled: Bool) {
        lastError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
    }
}
