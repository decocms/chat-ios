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
        guard !HomeModel.usesSampleData, await request() else { return }
        // A number set before the answer was refused by iOS: put it on the icon now.
        if let shown { apply(shown) }
    }

    /// The system prompt; the tests swap it.
    static var request: () async -> Bool = systemRequest
    static let systemRequest: () async -> Bool = {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.badge, .alert, .sound])) ?? false
    }

    static func reset() { shown = nil }
}
