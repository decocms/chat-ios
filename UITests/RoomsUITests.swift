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
        XCTAssertFalse(app.navigationBars["Repos"].exists, "repos shown while signed out")
    }

    /// M1: an injected token gets the UI tests past the browser, which is what
    /// makes the signed-in screens testable unattended at all.
    func testInjectedTokenSkipsLoginAndShowsRepos() {
        let app = launch(accessToken: "test-token")

        XCTAssertTrue(
            app.navigationBars["Repos"].waitForExistence(timeout: 10),
            "Repos navigation title never appeared"
        )
        XCTAssertFalse(app.buttons["auth.signIn"].exists, "login shown despite a token")
    }

    func testReposListRenders() {
        let app = launch(accessToken: "test-token")

        XCTAssertTrue(app.navigationBars["Repos"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["repos.list"].exists,
                      "repos.list identifier not found")
        XCTAssertTrue(app.staticTexts["deco-ios"].exists)
        XCTAssertTrue(app.staticTexts["decocms/deco-ios"].exists)
        captureScreen("repos")
    }

    /// M2: rooms live inside a repo, one per branch, and main is the first of them.
    func testOpeningARepoShowsItsRoomsWithMainFirst() {
        let app = launch(accessToken: "test-token")

        let repo = app.buttons["repos.row.vir_deco_ios"]
        XCTAssertTrue(repo.waitForExistence(timeout: 10), "repo row never appeared")
        repo.tap()

        let rooms = app.descendants(matching: .any)["rooms.list"]
        XCTAssertTrue(rooms.waitForExistence(timeout: 10), "rooms.list never appeared")

        let main = app.staticTexts["main"]
        let branch = app.staticTexts["fix/keychain-entitlement"]
        XCTAssertTrue(main.exists, "the default branch has no room")
        XCTAssertTrue(branch.exists)
        // main is the repo's first room, so it sits above the other branches.
        XCTAssertLessThan(main.frame.minY, branch.frame.minY)
        captureScreen("rooms")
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
