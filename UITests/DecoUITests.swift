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
        XCTAssertFalse(app.navigationBars["Salas"].exists, "rooms shown while signed out")
    }

    /// An injected token gets the UI tests past the browser, onto Salas.
    func testInjectedTokenSkipsLoginAndShowsRooms() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.navigationBars["Salas"].waitForExistence(timeout: 10), "Salas never appeared")
        XCTAssertFalse(app.buttons["auth.signIn"].exists, "login shown despite a token")
    }

    /// Home: rooms with unread marks as the web's (a count when a person wrote,
    /// a dot when only agents did, nothing when read).
    func testHomeListsRoomsWithUnread() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 10), "room row missing")
        // A person wrote: the count (max(62, 60) − 58), not just a dot.
        XCTAssertEqual(app.staticTexts["home.unread.5eb8262ac56f"].label, "4", "no unread count on a room with news")
        // Only agents wrote: a dot, which carries no number.
        XCTAssertTrue(app.descendants(matching: .any)["home.unread.e557920a4fe6"].exists, "no agent dot")
        XCTAssertFalse(app.staticTexts["home.unread.e557920a4fe6"].exists, "agent-only news shown as a count")
        XCTAssertFalse(app.descendants(matching: .any)["home.unread.f94aedb83899"].exists, "unread on a read room")
        captureScreen("home")
    }

    /// Room: the conversation, agents named as their person's, and posting.
    func testRoomShowsMessagesAndPosts() {
        let app = launch(accessToken: "test-token")
        let row = app.buttons["home.row.5eb8262ac56f"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()

        XCTAssertTrue(app.descendants(matching: .any)["room.message.2"].waitForExistence(timeout: 10), "messages never appeared")
        XCTAssertTrue(app.staticTexts["claude-2 de Gui"].exists, "agent not named as Gui's")

        let composer = app.textFields["room.composer"]
        XCTAssertTrue(composer.exists, "no composer")
        XCTAssertFalse(app.buttons["room.send"].isEnabled, "send enabled with an empty draft")
        composer.tap()
        composer.typeText("oi do iPhone")
        app.buttons["room.send"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.message.4"].waitForExistence(timeout: 5), "posted message not shown")
        captureScreen("room")
    }

    private func launch(accessToken: String?) -> XCUIApplication {
        let app = XCUIApplication()
        if let accessToken {
            app.launchEnvironment["DECO_ACCESS_TOKEN"] = accessToken
            // The screens are under test, not the server, and an injected token
            // is not a real one, so they render from samples.
            app.launchEnvironment["DECO_SAMPLE_DATA"] = "1"
        }
        app.launch()
        return app
    }
}
