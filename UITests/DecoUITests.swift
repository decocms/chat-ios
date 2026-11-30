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
        XCTAssertFalse(app.staticTexts["Conversas"].exists, "home shown while signed out")
    }

    /// An injected token gets the UI tests past the browser, onto Salas.
    func testInjectedTokenSkipsLoginAndShowsRooms() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.staticTexts["Conversas"].waitForExistence(timeout: 10), "home never appeared")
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

    /// Home: "Não lidas" keeps only rooms with news; the search narrows by title.
    func testHomeFiltersAndSearch() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.buttons["home.row.f94aedb83899"].waitForExistence(timeout: 10))
        app.buttons["home.chip.unread"].tap()
        XCTAssertFalse(app.buttons["home.row.f94aedb83899"].exists, "a read room under Não lidas")
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].exists)
        app.buttons["home.chip.all"].tap()
        let search = app.textFields["home.search"]
        search.tap()
        search.typeText("desktop")
        XCTAssertTrue(app.buttons["home.row.e557920a4fe6"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["home.row.5eb8262ac56f"].exists, "search didn't narrow the list")
    }

    /// Room: the conversation, agents named as their person's, and posting.
    func testRoomShowsMessagesAndPosts() {
        let app = openSampleRoom()
        XCTAssertTrue(app.staticTexts["claude-2 de Gui"].exists, "agent not named as Gui's")
        XCTAssertTrue(app.staticTexts["Hoje"].exists, "no day separator")

        let composer = app.textFields["room.composer"]
        XCTAssertFalse(app.buttons["room.send"].isEnabled, "send enabled with an empty draft")
        composer.tap()
        composer.typeText("oi do iPhone")
        app.buttons["room.send"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.message.6"].waitForExistence(timeout: 5), "posted message not shown")
        captureScreen("room")
    }

    /// Threads: the drawer lists them with progress and news; opening one shows
    /// only its messages and writes into it.
    func testThreadDrawerOpensAThread() {
        let app = openSampleRoom()
        XCTAssertFalse(app.descendants(matching: .any)["room.message.5"].exists, "a thread's line leaked into main")
        app.buttons["room.title"].tap()
        let thread = app.buttons["room.thread.a5671a52"]
        XCTAssertTrue(thread.waitForExistence(timeout: 5), "thread missing from the drawer")
        XCTAssertTrue(app.staticTexts["1/2 tarefas"].exists, "no task progress")
        captureScreen("threads")
        thread.tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.message.5"].waitForExistence(timeout: 5), "thread's message not shown")
        XCTAssertFalse(app.descendants(matching: .any)["room.message.2"].exists, "main's lines shown in a thread")
        XCTAssertTrue(app.staticTexts["Implementar o app iOS"].exists, "header doesn't name the thread")
    }

    /// Reply by swiping right, then the posted reply quotes the original.
    func testSwipeToReplyQuotesTheOriginal() {
        let app = openSampleRoom()
        let message = app.descendants(matching: .any)["room.message.2"]
        let start = message.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 140, dy: 0)))
        XCTAssertTrue(app.descendants(matching: .any)["room.replyBar"].waitForExistence(timeout: 3), "swipe didn't start a reply")
        let composer = app.textFields["room.composer"]
        composer.tap()
        composer.typeText("respondendo")
        app.buttons["room.send"].tap()
        XCTAssertTrue(app.buttons["room.quote.6"].waitForExistence(timeout: 5), "reply has no quote")
        XCTAssertFalse(app.descendants(matching: .any)["room.replyBar"].exists, "reply bar stayed after sending")
    }

    /// Reactions: a chip with the count; tapping it adds yours.
    func testTappingAReactionTogglesYours() {
        let app = openSampleRoom()
        let chip = app.buttons["room.reaction.3.👍"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        XCTAssertEqual(chip.label, "👍 1")
        chip.tap()
        XCTAssertEqual(app.buttons["room.reaction.3.👍"].label, "👍 2, sua reação")
    }

    private func openSampleRoom() -> XCUIApplication {
        let app = launch(accessToken: "test-token")
        let row = app.buttons["home.row.5eb8262ac56f"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.message.3"].waitForExistence(timeout: 10), "messages never appeared")
        return app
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
