import UserNotifications

/// notifications.app-icon: the icon's number is the tray's, the conversations unread for you (/api/me `counts`,
/// Me.unreadForYou), not the length of waits[]; 0 clears it (web notifications/appBadge.ts).
@MainActor
enum AppBadge {
    /// What reaches the icon; the tests swap it.
    static var apply: (Int) -> Void = { count in
        UNUserNotificationCenter.current().setBadgeCount(count) { _ in }
    }
    private static var shown: Int?

    /// Changes the icon only when the number changes.
    static func set(_ count: Int) {
        let next = max(0, count)
        guard next != shown else { return }
        shown = next
        apply(next)
    }

    /// Asked once, right after sign-in (Gui, #m317): badge, alerts and sound together, since iOS asks only once and
    /// the native push will need the alerts. Never in the UI tests: the system prompt would cover the screens.
    static func askPermission() async {
        guard !HomeModel.usesSampleData else { return }
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.badge, .alert, .sound])
    }

    static func reset() { shown = nil }
}
