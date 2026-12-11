@testable import Deco
import XCTest

/// notifications.app-icon: the icon shows Σ /api/me `counts` (one per conversation unread for you), 0 clears it.
@MainActor
final class AppBadgeTests: XCTestCase {
    override func tearDown() {
        AppBadge.apply = { count in UNUserNotificationCenter.current().setBadgeCount(count) { _ in } }
        AppBadge.request = AppBadge.systemRequest
        AppBadge.reset()
    }

    func testNumberSetBeforeThePermissionShowsOnceAllowed() async {
        var shown: [Int] = []
        AppBadge.reset()
        AppBadge.apply = { shown.append($0) }
        AppBadge.set(3)
        AppBadge.request = { false }
        await AppBadge.askPermission()
        XCTAssertEqual(shown, [3], "set again without the permission")
        AppBadge.request = { true }
        await AppBadge.askPermission()
        XCTAssertEqual(shown, [3, 3], "the number set before the answer never reaches the icon")
    }

    func testIconFollowsUnreadForYouAndOnlyOnChange() throws {
        var shown: [Int] = []
        AppBadge.reset()
        AppBadge.apply = { shown.append($0) }
        let json = #"{"email":"gui@deco.cx","books":[],"counts":{"r1":{"main":1,"e1":1},"r2":{"main":1}},"waits":[{"ref":"t1","book_id":"r1","ts":1},{"ref":"a2","book_id":"r1","ts":1}]}"#
        let me = try JSONDecoder().decode(Me.self, from: Data(json.utf8))
        AppBadge.set(me.unreadForYou)
        AppBadge.set(me.unreadForYou)
        AppBadge.set(0)
        XCTAssertEqual(shown, [3, 0], "the icon is not Σ counts, or it is set again without a change")
    }
}
