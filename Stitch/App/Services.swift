import AppKit
import ServiceManagement
import UserNotifications

/// "Your PDF is ready" when a job finishes while the panel is closed. Clicking it opens the panel.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    var onOpen: (() -> Void)?

    func install() {
        UNUserNotificationCenter.current().delegate = self
    }

    func status() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// macOS only asks the first time; after that this returns the saved answer.
    @discardableResult
    func askPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Asks for permission first if nobody has yet (setup was skipped): the first finished job is when it makes sense.
    func post(title: String, body: String) {
        Task {
            guard await askPermission() else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        Task { @MainActor in self.onOpen?() }
        completionHandler()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

/// Open at login, through `SMAppService` (System Settings → General → Login Items).
@MainActor
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    enum State: Equatable { case off, on, needsApproval }

    /// Registered but not yet allowed (macOS asks in System Settings) counts as on, with a note, so the switch
    /// doesn't flip back to Off by itself next time.
    static func state(for status: SMAppService.Status) -> State {
        switch status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        default: .off
        }
    }

    static var state: State { state(for: SMAppService.mainApp.status) }

    /// The note under the switch for `state` (nil: nothing to say).
    static func note(for state: State) -> String? {
        state == .needsApproval ? "Waiting for your OK in System Settings → General → Login Items." : nil
    }

    /// What to say when turning it on or off fails: the install hint only when Stitch isn't in Applications.
    static func failureMessage(_ error: Error, appURL: URL) -> String {
        appURL.path.hasPrefix("/Applications/") ? "Couldn't change it: \(error.localizedDescription)"
            : "Couldn't change it: install Stitch in Applications first"
    }

    /// Turns it on or off, for Settings' and setup's switch: whether the switch shows On, and its note.
    static func change(to enabled: Bool) -> (isOn: Bool, note: String?) {
        do {
            try setEnabled(enabled)
        } catch {
            return (state != .off, failureMessage(error, appURL: Bundle.main.bundleURL))
        }
        let now = state
        return (now != .off, note(for: now))
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
