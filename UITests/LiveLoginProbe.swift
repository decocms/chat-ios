import XCTest

/// Real sign-in against chat.decocms.com, driven end to end. Opt-in: runs only
/// with TEST_RUNNER_DECO_LIVE_LOGIN=1 (it needs a browser session that can sign
/// in, and it leaves a real session in the app's Keychain).
final class LiveLoginProbe: XCTestCase {
    func testSignInForReal() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DECO_LIVE_LOGIN"] == "1", "live login is opt-in")
        let app = XCUIApplication()
        app.launch()
        if app.staticTexts["Conversas"].waitForExistence(timeout: 3) {
            app.tabBars.firstMatch.buttons["Você"].tap()
            app.scrollTo(app.buttons["home.signOut"])
            app.buttons["home.signOut"].tap()
        }
        XCTAssertTrue(app.buttons["auth.signIn"].waitForExistence(timeout: 10))
        app.buttons["auth.signIn"].tap()

        // "Deco wants to use chat.decocms.com to sign in"
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let proceed = springboard.buttons["Continue"]
        if proceed.waitForExistence(timeout: 10) { proceed.tap() }

        let deadline = Date().addingTimeInterval(90)
        var step = 0
        while Date() < deadline, !app.staticTexts["Conversas"].exists {
            step += 1
            captureScreen("login-\(step)")
            for label in ["Permitir", "Allow", "Entrar com a deco", "Continuar", "Continue with Google", "Continuar com o Google"] {
                let button = app.webViews.buttons[label].firstMatch
                if button.exists, button.isHittable { button.tap(); break }
                let link = app.webViews.links[label].firstMatch
                if link.exists, link.isHittable { link.tap(); break }
            }
            sleep(4)
        }
        captureScreen("login-end")
        XCTAssertTrue(app.staticTexts["Conversas"].exists, "did not reach Salas")
    }
}
