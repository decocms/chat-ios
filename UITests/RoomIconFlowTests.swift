import XCTest

/// "Ícone da sala" on the phone (decocms/chat#1759): the banner of a new room (room-shell.icon-hint), the sheet
/// (navigation.room-icon-picker), Nova sala's row (home.new-room-icon) and the long press on the room's name in the top
/// bar (room-shell.title-menu). Each test runs light and dark and leaves `deco-ui-room-icon-*` screenshots (make uishots).
final class RoomIconFlowTests: XCTestCase {
    private let room = "https://chat.decocms.com/b/5eb8262ac56f"

    override func setUp() { continueAfterFailure = false }

    override func tearDown() {
        if let run = testRun, run.totalFailureCount > 0 {
            captureScreen("failure-" + name.filter { $0.isLetter || $0.isNumber })
        }
        super.tearDown()
    }

    /// The banner shows in the main chat of a room you made an hour ago with no icon; "Ver opções" opens the sheet with
    /// your agent first, three ideas and "Gerar outras"; an idea is a preview until "Salvar"; ✕ hides the banner.
    func testBannerOpensTheSheetAndAnIdeaIsAPreview() {
        for theme in ["light", "dark"] {
            let app = launch(theme: theme, url: room, env: ["DECO_SAMPLE_NEW_ROOM": "1"])
            let hint = app.descendants(matching: .any)["roomIcon.hint"]
            XCTAssertTrue(hint.waitForExistence(timeout: 10), "no banner in a new room without an icon (\(theme))")
            XCTAssertTrue(app.staticTexts["Dê uma cara pra esta sala"].exists)
            captureScreen("room-icon-banner-\(theme)")

            app.buttons["roomIcon.hintOpen"].tap()
            XCTAssertTrue(app.staticTexts["roomIcon.title"].waitForExistence(timeout: 5), "the sheet did not open")
            XCTAssertEqual(app.staticTexts["roomIcon.title"].label, "deco.chat iOS (Swift)")
            XCTAssertTrue(app.buttons["roomIcon.agentAsk"].waitForEnabled(timeout: 5), "no Pedir opções with your agent on")
            for at in 0 ..< 3 { XCTAssertTrue(app.buttons["roomIcon.idea.\(at)"].exists, "idea \(at)") }
            XCTAssertTrue(app.buttons["roomIcon.more"].exists)
            XCTAssertFalse(app.buttons["roomIcon.save"].isEnabled, "Salvar before a pick")
            XCTAssertFalse(app.buttons["roomIcon.remove"].exists, "Tirar ícone on a room with no icon")
            captureScreen("room-icon-dialog-\(theme)")

            app.buttons["roomIcon.idea.1"].tap()
            XCTAssertEqual(app.staticTexts["roomIcon.state"].label, "Prévia · salve para usar")
            XCTAssertTrue(app.buttons["roomIcon.save"].isEnabled, "Salvar after a pick")
            captureScreen("room-icon-picked-\(theme)")

            let before = app.buttons["roomIcon.idea.0"].label
            app.buttons["roomIcon.more"].tap()
            XCTAssertNotEqual(app.buttons["roomIcon.idea.0"].label, before, "Gerar outras gave the same idea")
            XCTAssertFalse(app.buttons["roomIcon.save"].isEnabled, "an idea of the round before stays picked")
            captureScreen("room-icon-more-\(theme)")

            app.buttons["roomIcon.cancel"].tap()
            XCTAssertTrue(app.buttons["roomIcon.hintClose"].waitForExistence(timeout: 5))
            app.buttons["roomIcon.hintClose"].tap()
            XCTAssertTrue(hint.waitForNonExistence(timeout: 3), "✕ did not hide the banner")
            app.terminate()
            // Hidden for good on this device: not back on the next open.
            let again = launch(theme: theme, url: room, env: ["DECO_SAMPLE_NEW_ROOM": "1"], freshHint: false)
            XCTAssertTrue(again.descendants(matching: .any)["room.message.3"].waitForExistence(timeout: 10))
            XCTAssertFalse(again.descendants(matching: .any)["roomIcon.hint"].exists, "the banner came back after ✕")
            again.terminate()
        }
    }

    /// Your agent off in the room: the row says so and offers "Ligar agent"; on, "Pedir opções" sends and closes.
    func testAgentOffOffersLigarAgent() {
        for theme in ["light", "dark"] {
            let app = launch(theme: theme, url: room, env: ["DECO_SAMPLE_NEW_ROOM": "1", "DECO_SAMPLE_AGENT_OFF": "1"])
            XCTAssertTrue(app.buttons["roomIcon.hintOpen"].waitForExistence(timeout: 10))
            app.buttons["roomIcon.hintOpen"].tap()
            XCTAssertTrue(app.buttons["roomIcon.agentOn"].waitForExistence(timeout: 5), "no Ligar agent with the agent off")
            XCTAssertTrue(app.staticTexts["Seu agent está desligado nesta sala."].exists)
            captureScreen("room-icon-off-\(theme)")
            app.buttons["roomIcon.agentOn"].tap()
            XCTAssertTrue(app.buttons["roomIcon.agentAsk"].waitForEnabled(timeout: 5), "Ligar agent did not turn it on")
            app.buttons["roomIcon.agentAsk"].tap()
            XCTAssertTrue(app.staticTexts["roomIcon.title"].waitForNonExistence(timeout: 5), "the sheet stayed open")
            XCTAssertTrue(app.staticTexts["Pedido enviado ao seu agent"].waitForExistence(timeout: 3), "no notice")
            app.terminate()
        }
    }

    /// A long press on the room's name in the top bar opens the list's room menu; "Editar sala…" opens over the room
    /// and its "Escolher ícone" opens "Ícone da sala".
    func testLongPressOnTheTitleOpensTheRoomMenu() {
        for theme in ["light", "dark"] {
            let app = launch(theme: theme, url: room)
            let title = app.descendants(matching: .any)["room.title"]
            XCTAssertTrue(title.waitForExistence(timeout: 10))
            XCTAssertTrue(app.descendants(matching: .any)["room.message.3"].waitForExistence(timeout: 10))
            title.press(forDuration: 1.0)
            let opened = app.buttons["home.edit"].waitForExistence(timeout: 5)
            if !opened { captureScreen("room-icon-menu-missing-\(theme)") }
            XCTAssertTrue(opened, "no room menu on the title")
            XCTAssertTrue(app.buttons["home.favorite"].exists)
            XCTAssertTrue(app.buttons["home.archive"].exists)
            captureScreen("room-icon-menu-\(theme)")
            app.buttons["home.edit"].tap()
            XCTAssertTrue(app.buttons["roomIcon.editRow"].waitForExistence(timeout: 5), "Editar sala did not open over the room")
            app.buttons["roomIcon.editRow"].tap()
            XCTAssertTrue(app.staticTexts["roomIcon.title"].waitForExistence(timeout: 5), "Escolher ícone did not open the sheet")
            app.terminate()
        }
    }

    /// Nova sala has "Escolher ícone · opcional"; it opens the sheet with no agent row and "Usar este ícone"; the pick
    /// comes back as the row's picture and "Trocar ícone".
    func testNovaSalaRowPicksAnIconBeforeTheRoomExists() {
        for theme in ["light", "dark"] {
            let app = launch(theme: theme)
            app.buttons["home.plus"].tap()
            app.buttons["home.newRoom"].tap()
            let text = app.textViews["home.newRoomText"].exists ? app.textViews["home.newRoomText"] : app.textFields["home.newRoomText"]
            XCTAssertTrue(text.waitForExistence(timeout: 5))
            text.tap()
            text.typeText("Lançamento da loja com a ana@x.com")
            let row = app.buttons["roomIcon.newRoomRow"]
            XCTAssertTrue(row.exists, "no Escolher ícone row")
            XCTAssertTrue(row.label.contains("Escolher ícone"))
            captureScreen("room-icon-newroom-\(theme)")
            row.tap()
            XCTAssertTrue(app.staticTexts["roomIcon.title"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["roomIcon.title"].label, "Lançamento da loja com a ana@x.com")
            XCTAssertFalse(app.descendants(matching: .any)["roomIcon.agent"].exists, "an agent row with no room yet")
            app.buttons["roomIcon.idea.0"].tap()
            captureScreen("room-icon-draft-\(theme)")
            app.buttons["roomIcon.save"].tap()
            XCTAssertTrue(app.buttons["roomIcon.newRoomRow"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["roomIcon.newRoomRow"].label.contains("Trocar ícone"), "the pick did not come back")
            app.terminate()
        }
    }

    /// `freshHint`: the banner's ✕ store starts empty for this launch (the argument domain wins over what the app saved).
    private func launch(theme: String, url: String? = nil, env: [String: String] = [:], freshHint: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR", "-prefs.theme", theme,
                                "-home.order", "recent", "-home.closedFolders", "()", "-home.tab", "rooms",
                                "-welcomed.gui@deco.cx", "YES"]
        if freshHint { app.launchArguments += ["-room.iconHint", "()"] }
        if let url { app.launchEnvironment["DECO_OPEN_URL"] = url }
        app.launchEnvironment["DECO_ACCESS_TOKEN"] = "test-token"
        app.launchEnvironment["DECO_SAMPLE_DATA"] = "1"
        for (key, value) in env { app.launchEnvironment[key] = value }
        app.launch()
        return app
    }
}
