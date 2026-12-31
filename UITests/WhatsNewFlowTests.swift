import XCTest

/// home.update-notes on a phone (Pam, deco.chat thread 1497d9bb msg 10775): Você › Novidades opens "O que há de novo"
/// with the art, the version and the items for phones; Fechar closes it. A test per state, two launches each (light and
/// dark): the six launches in one test ran past the time limit on a busy Mac. Leaves `deco-ui-whats-new-*` screenshots.
final class WhatsNewFlowTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testAFewItems() { for theme in ["light", "dark"] { opens(theme: theme, mode: "few") } }
    func testManyItems() { for theme in ["light", "dark"] { opens(theme: theme, mode: "many") } }
    func testNoNotes() { for theme in ["light", "dark"] { opens(theme: theme, mode: "none") } }

    /// The largest text: the title wraps before the drawing, and the ✕ still sits in the sky over it.
    func testTheLargestText() {
        for theme in ["light", "dark"] { opens(theme: theme, mode: "few", size: "UICTContentSizeCategoryAccessibilityXXXL") }
    }

    private func opens(theme: String, mode: String, size: String? = nil) {
        let app = launch(theme: theme, mode: mode, size: size)
        let you = app.tabBars.firstMatch.buttons["Você"]
        XCTAssertTrue(you.waitForExistence(timeout: 30), "no Você tab")
        you.tap()
        let item = app.buttons["home.whatsNew"]
        XCTAssertTrue(item.waitForExistence(timeout: 10), "no Novidades on Você")
        var swipes = 0
        while !item.isHittable && swipes < 8 { app.swipeUp(); swipes += 1 }
        item.tap()
        let sheet = app.descendants(matching: .any)["whatsNew.sheet"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "Novidades did not open the window (\(theme))")
        let title = app.staticTexts["O que há de novo"]
        XCTAssertTrue(title.exists)
        if mode == "none" {
            XCTAssertTrue(app.staticTexts["Sem novidades por enquanto."].waitForExistence(timeout: 5), "no empty line")
            XCTAssertFalse(app.staticTexts["Versão 1.11.222"].exists, "a version with no notes")
        } else {
            XCTAssertTrue(app.staticTexts["Versão 1.11.222"].waitForExistence(timeout: 5), "no version under the title")
            XCTAssertTrue(app.staticTexts["Conectar um app já abre o login"].exists)
            XCTAssertTrue(app.staticTexts["Ao adicionar um app na sala, a tela de login dele aparece na hora."].exists)
            XCTAssertFalse(app.staticTexts["Links de sala abrem no app"].exists, "news for a computer on a phone")
            XCTAssertEqual(app.staticTexts["Busca acha arquivos"].exists, mode == "many", "item count (\(mode))")
        }
        captureScreen("whats-new-\(mode)\(size == nil ? "" : "-largest")-\(theme)")
        // The drawing starts 48 pt under the sheet's top (the rocket's tip) and 146 pt from its right edge (Dex's back).
        let close = app.buttons["whatsNew.close"].frame, box = sheet.frame
        XCTAssertLessThanOrEqual(close.maxY, box.minY + 44, "the ✕ is over the rocket")
        XCTAssertGreaterThanOrEqual(close.minY, box.minY)
        XCTAssertLessThanOrEqual(title.frame.maxX, box.maxX - 146, "the title is over Dex")
        app.buttons["whatsNew.done"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "Fechar did not close the window")
        app.terminate()
    }

    /// A failed read says so and can be repeated; it never says there is nothing new.
    func testAFailedReadCanBeRepeated() {
        let app = launch(theme: "light", mode: "failed")
        let you = app.tabBars.firstMatch.buttons["Você"]
        XCTAssertTrue(you.waitForExistence(timeout: 15), "no Você tab")
        you.tap()
        let item = app.buttons["home.whatsNew"]
        XCTAssertTrue(item.waitForExistence(timeout: 10), "no Novidades on Você")
        item.tap()
        XCTAssertTrue(app.staticTexts["Não deu para carregar as novidades."].waitForExistence(timeout: 5), "no failure line")
        XCTAssertFalse(app.staticTexts["Sem novidades por enquanto."].exists, "a failure read as no notes")
        captureScreen("whats-new-failed-light")
        app.buttons["failure.retry"].tap()
        XCTAssertTrue(app.staticTexts["Conectar um app já abre o login"].waitForExistence(timeout: 5), "the retry did not load")
        app.buttons["whatsNew.done"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["whatsNew.sheet"].waitForNonExistence(timeout: 5), "Fechar did not close the window")
    }

    private func launch(theme: String, mode: String, size: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR", "-prefs.theme", theme,
                                "-home.tab", "rooms", "-welcomed.gui@deco.cx", "YES"]
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        app.launchEnvironment["DECO_ACCESS_TOKEN"] = "test-token"
        app.launchEnvironment["DECO_SAMPLE_DATA"] = "1"
        app.launchEnvironment["DECO_WHATS_NEW"] = mode
        app.launch()
        return app
    }
}
