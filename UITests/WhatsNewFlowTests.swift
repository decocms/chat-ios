import XCTest

/// home.update-notes on a phone (Pam, deco.chat thread 1497d9bb msg 10775): Você › Novidades opens "O que há de novo"
/// with the art, the version and the items; Fechar closes it. Light and dark, few, many and no items; leaves
/// `deco-ui-whats-new-*` screenshots.
final class WhatsNewFlowTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testNovidadesOpensTheWindow() {
        for theme in ["light", "dark"] {
            for mode in ["few", "many", "none"] {
                let app = launch(theme: theme, mode: mode)
                let you = app.tabBars.firstMatch.buttons["Você"]
                XCTAssertTrue(you.waitForExistence(timeout: 15), "no Você tab")
                you.tap()
                let item = app.buttons["home.whatsNew"]
                XCTAssertTrue(item.waitForExistence(timeout: 10), "no Novidades on Você")
                var swipes = 0
                while !item.isHittable && swipes < 6 { app.swipeUp(); swipes += 1 }
                XCTAssertTrue(app.staticTexts["Novidades"].exists)
                item.tap()
                let sheet = app.descendants(matching: .any)["whatsNew.sheet"]
                XCTAssertTrue(sheet.waitForExistence(timeout: 5), "Novidades did not open the window (\(theme))")
                XCTAssertTrue(app.staticTexts["O que há de novo"].exists)
                if mode == "none" {
                    XCTAssertTrue(app.staticTexts["Sem novidades por enquanto."].waitForExistence(timeout: 5), "no empty line")
                    XCTAssertFalse(app.staticTexts["Versão 1.11.222"].exists, "a version with no notes")
                } else {
                    XCTAssertTrue(app.staticTexts["Versão 1.11.222"].waitForExistence(timeout: 5), "no version under the title")
                    XCTAssertTrue(app.staticTexts["Links de sala abrem no app"].exists)
                    XCTAssertTrue(app.staticTexts["Ao adicionar um app na sala, a tela de login dele aparece na hora."].exists)
                    XCTAssertEqual(app.staticTexts["Busca acha arquivos"].exists, mode == "many", "item count (\(mode))")
                }
                captureScreen("whats-new-\(mode)-\(theme)")
                app.buttons["whatsNew.done"].tap()
                XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "Fechar did not close the window")
                app.terminate()
            }
        }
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
        XCTAssertTrue(app.staticTexts["Links de sala abrem no app"].waitForExistence(timeout: 5), "the retry did not load")
        app.buttons["whatsNew.done"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["whatsNew.sheet"].waitForNonExistence(timeout: 5), "Fechar did not close the window")
    }

    private func launch(theme: String, mode: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR", "-prefs.theme", theme,
                                "-home.tab", "rooms", "-welcomed.gui@deco.cx", "YES"]
        app.launchEnvironment["DECO_ACCESS_TOKEN"] = "test-token"
        app.launchEnvironment["DECO_SAMPLE_DATA"] = "1"
        app.launchEnvironment["DECO_WHATS_NEW"] = mode
        app.launch()
        return app
    }
}
