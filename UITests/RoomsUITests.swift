import XCTest

/// Milestone gates, driven from the outside.
///
/// Elements are addressed by accessibility identifier or visible text — never by
/// coordinate — so these stay stable as the layout changes.
final class DecoUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// M1: a launch with no stored session lands on the login screen.
    func testColdLaunchShowsLogin() {
        let app = launch(accessToken: nil)

        XCTAssertTrue(
            app.buttons["auth.signIn"].waitForExistence(timeout: 10),
            "sign-in button never appeared"
        )
        XCTAssertFalse(app.navigationBars["Rooms"].exists, "rooms shown while signed out")
    }

    /// M1: an injected token gets the UI tests past the browser, which is what
    /// makes the signed-in screens testable unattended at all.
    func testInjectedTokenSkipsLoginAndShowsRooms() {
        let app = launch(accessToken: "test-token")

        XCTAssertTrue(
            app.navigationBars["Rooms"].waitForExistence(timeout: 10),
            "Rooms navigation title never appeared"
        )
        XCTAssertFalse(app.buttons["auth.signIn"].exists, "login shown despite a token")
    }

    /// M0: the rooms list itself renders.
    func testRoomsListRenders() {
        let app = launch(accessToken: "test-token")

        XCTAssertTrue(app.navigationBars["Rooms"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["rooms.list"].exists,
                      "rooms.list identifier not found")
        // A repo room shows its slug; a plain agent room shows only its name.
        XCTAssertTrue(app.staticTexts["deco-ios"].exists)
        XCTAssertTrue(app.staticTexts["decocms/deco-ios"].exists)
        XCTAssertTrue(app.staticTexts["Automation Manager"].exists)
    }

    private func launch(accessToken: String?) -> XCUIApplication {
        let app = XCUIApplication()
        if let accessToken {
            app.launchEnvironment["DECO_ACCESS_TOKEN"] = accessToken
        }
        app.launch()
        return app
    }
}
