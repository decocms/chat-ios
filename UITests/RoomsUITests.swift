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
        XCTAssertFalse(app.navigationBars["Rooms"].exists, "board shown while signed out")
    }

    /// M1: an injected token gets the UI tests past the browser, which is what
    /// makes the signed-in screens testable unattended at all.
    func testInjectedTokenSkipsLoginAndShowsBoard() {
        let app = launch(accessToken: "test-token")

        XCTAssertTrue(
            app.navigationBars["Rooms"].waitForExistence(timeout: 10),
            "Rooms navigation title never appeared"
        )
        XCTAssertFalse(app.buttons["auth.signIn"].exists, "login shown despite a token")
    }

    /// M2: rooms are the board's tasks, grouped into kanban columns.
    func testBoardGroupsRoomsIntoColumns() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.navigationBars["Rooms"].waitForExistence(timeout: 10))

        // "Backlog", not "Triage" — the wire value and the label differ.
        XCTAssertTrue(app.staticTexts["BACKLOG"].exists, "triage column not labelled Backlog")
        XCTAssertTrue(app.staticTexts["IN REVIEW"].exists)

        let blocked = app.descendants(matching: .any)["rooms.blocked.board_ljMrfQ78lpTRGBMoyXszj"]
        XCTAssertTrue(blocked.exists, "a run needing input is not flagged on the board")
        captureScreen("board")
    }

    /// M2: opening a room shows the conversation — comments and activity as one
    /// timeline — plus a composer.
    func testOpeningARoomShowsItsTimelineAndComposer() {
        let app = launch(accessToken: "test-token")

        let room = app.buttons["rooms.row.board_9JY4ONKijlBFcm_fXCMj8"]
        XCTAssertTrue(room.waitForExistence(timeout: 10), "room row never appeared")
        room.tap()

        XCTAssertTrue(app.descendants(matching: .any)["room.timeline"]
            .waitForExistence(timeout: 10), "timeline never appeared")
        // An agent comment and a reviewer's activity note share one list.
        XCTAssertTrue(app.descendants(matching: .any)["room.comment.cmt_1"].exists,
                      "agent comment missing from the timeline")
        XCTAssertTrue(app.descendants(matching: .any)["room.activity.act_3"].exists,
                      "review activity missing from the timeline")
        XCTAssertTrue(app.descendants(matching: .any)["room.composer"].exists, "no composer")
        captureScreen("room")
    }

    private func launch(accessToken: String?) -> XCUIApplication {
        let app = XCUIApplication()
        if let accessToken {
            app.launchEnvironment["DECO_ACCESS_TOKEN"] = accessToken
            // The screen is under test, not Studio, and an injected token is not
            // a real one — so the board renders from samples.
            app.launchEnvironment["DECO_SAMPLE_DATA"] = "1"
        }
        app.launch()
        return app
    }
}
