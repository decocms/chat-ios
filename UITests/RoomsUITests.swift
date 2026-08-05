import XCTest

/// M0 gate: the app launches and the rooms list is on screen.
///
/// Elements are addressed by accessibility identifier or visible text — never by
/// coordinate — so these stay stable as the layout changes. Every milestone adds
/// one of these; it is what proves the milestone from the outside.
final class RoomsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testLaunchShowsRoomsList() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(
            app.navigationBars["Rooms"].waitForExistence(timeout: 10),
            "Rooms navigation title never appeared"
        )

        let list = app.descendants(matching: .any)["rooms.list"]
        XCTAssertTrue(list.exists, "rooms.list identifier not found")

        XCTAssertTrue(app.staticTexts["decocms/studio"].exists)
        XCTAssertTrue(app.staticTexts["Growth"].exists)
    }
}
