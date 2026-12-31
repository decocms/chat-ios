import XCTest

/// The continuous triage on the phone (decocms/chat#1763; chat-ux inbox.triage-continuous, inbox.brief-undo,
/// inbox.brief-dismissed), on the sample Inbox's summary (BriefSample). Light and dark; leaves
/// `deco-ui-triage-continuous-*` screenshots (make uishots). The rules: TriageContinuousTests.
final class TriageContinuousFlowTests: XCTestCase {
    private let newsletter = "f94aedb83899/t2"

    override func setUp() { continueAfterFailure = false }

    override func tearDown() {
        if let run = testRun, run.totalFailureCount > 0 {
            captureScreen("failure-" + name.filter { $0.isLetter || $0.isNumber })
        }
        super.tearDown()
    }

    /// Concluir: on to the next, "Feito hoje: 1", and "Desfazer" brings the item back on screen. A new answer brings a
    /// settled thread back, next, with "voltou: nova resposta". Leaving midway: "Continuar triagem".
    func testTheQueueGoesOnAndDesfazerBringsTheItemBack() {
        for theme in ["light", "dark"] {
            let app = launch(theme: theme, env: ["DECO_SAMPLE_BRIEF": "full", "DECO_SAMPLE_BRIEF_ANSWER": "1"])
            let start = app.buttons["brief.triage"]
            XCTAssertTrue(start.waitForExistence(timeout: 15), "no summary in the sample Inbox")
            captureScreen("triage-continuous-summary-\(theme)")
            start.tap()
            let count = app.staticTexts["triage.position"], title = app.descendants(matching: .any)["triage.title"]
            XCTAssertTrue(count.waitForExistence(timeout: 5))
            XCTAssertEqual(count.label, "Feito hoje: 0 · 5 esperando")
            let first = title.label
            captureScreen("triage-continuous-queue-\(theme)")

            app.buttons["triage.key.e"].tap()
            let undo = app.buttons["brief.undo"]
            XCTAssertTrue(undo.waitForExistence(timeout: 5), "no Desfazer after Concluir")
            XCTAssertNotEqual(title.label, first, "the triage did not go on")
            captureScreen("triage-continuous-undo-\(theme)")
            undo.tap()
            XCTAssertTrue(count.wait(label: "Feito hoje: 0 · 5 esperando"), count.label)
            XCTAssertEqual(title.label, first, "Desfazer did not go back to the item")
            XCTAssertFalse(app.descendants(matching: .any)["triage.stamp"].exists)

            // Settled again: the summary built 1.5 s later has a new ask in it.
            app.buttons["triage.key.e"].tap()
            XCTAssertTrue(count.wait(label: "Feito hoje: 1 · 5 esperando"), "the new answer did not come back: \(count.label)")
            XCTAssertNotEqual(title.label, first, "the item on screen moved")
            app.swipeLeft()
            XCTAssertTrue(app.descendants(matching: .any)["triage.answered"].waitForExistence(timeout: 5), "not next, or no voltou")
            XCTAssertEqual(title.label, first)
            captureScreen("triage-continuous-answered-\(theme)")

            app.buttons["triage.exit"].tap()
            XCTAssertTrue(start.waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["brief.doneToday"].label, "Feito hoje: 1 · 5 esperando")
            captureScreen("triage-continuous-continue-\(theme)")
            app.terminate()
        }
    }

    /// "Dispensar" over the summary: "Desfazer" at the room's foot. "N dispensadas · ver" opens "Dispensadas hoje", and
    /// "Trazer de volta" takes a row out of it.
    func testDismissedTodayAndTrazerDeVolta() {
        for theme in ["light", "dark"] {
            let app = launch(theme: theme, env: ["DECO_SAMPLE_BRIEF": "full"])
            let open = app.buttons["brief.dismissed.open"]
            XCTAssertTrue(open.waitForExistence(timeout: 15))
            XCTAssertEqual(open.label, "2 dispensadas · ver")
            app.descendants(matching: .any)["brief.need.\(newsletter)"].press(forDuration: 1)
            app.buttons["brief.menu.dismiss"].tap()
            XCTAssertTrue(app.buttons["brief.undo"].waitForExistence(timeout: 5), "no Desfazer over the summary")
            XCTAssertTrue(open.wait(label: "3 dispensadas · ver"), open.label)
            captureScreen("triage-continuous-summary-undo-\(theme)")
            app.buttons["brief.undo"].tap()
            XCTAssertTrue(open.wait(label: "2 dispensadas · ver"), "Desfazer did not take it back")
            XCTAssertTrue(app.descendants(matching: .any)["brief.need.\(newsletter)"].exists)

            open.tap()
            let back = app.buttons["brief.bringBack.f94aedb83899/t6"]
            XCTAssertTrue(back.waitForExistence(timeout: 5))
            captureScreen("triage-continuous-dismissed-\(theme)")
            back.tap()
            XCTAssertTrue(back.waitForNonExistence(timeout: 5), "Trazer de volta left the row")
            XCTAssertTrue(app.buttons["brief.bringBack.5eb8262ac56f/t7"].exists)
            app.terminate()
        }
    }

    /// The server refuses: the action's item stays open with its error; the way back says so, with "Tentar de novo".
    func testARefusalNeverLosesTheItem() {
        var app = launch(theme: "light", env: ["DECO_SAMPLE_BRIEF": "few", "DECO_SAMPLE_BRIEF_REFUSE": "done"])
        XCTAssertTrue(app.buttons["brief.triage"].waitForExistence(timeout: 15))
        app.buttons["brief.triage"].tap()
        let title = app.descendants(matching: .any)["triage.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let first = title.label
        app.buttons["triage.key.e"].tap()
        XCTAssertTrue(app.staticTexts["Não deu para salvar."].waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, first)
        XCTAssertEqual(app.staticTexts["triage.position"].label, "Feito hoje: 0 · 2 esperando")
        XCTAssertFalse(app.buttons["brief.undo"].exists, "Desfazer before the server took it")
        app.terminate()

        app = launch(theme: "light", env: ["DECO_SAMPLE_BRIEF": "few", "DECO_SAMPLE_BRIEF_REFUSE": "undo"])
        XCTAssertTrue(app.buttons["brief.triage"].waitForExistence(timeout: 15))
        app.buttons["brief.triage"].tap()
        XCTAssertTrue(app.buttons["triage.key.e"].waitForExistence(timeout: 5))
        app.buttons["triage.key.e"].tap()
        XCTAssertTrue(app.buttons["brief.undo"].waitForExistence(timeout: 5))
        app.buttons["brief.undo"].tap()
        XCTAssertTrue(app.staticTexts["Não deu para desfazer."].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["brief.undo"].label, "Tentar de novo")
        XCTAssertEqual(app.staticTexts["triage.position"].label, "Feito hoje: 1 · 1 esperando", "what you did stays")
        captureScreen("triage-continuous-undo-failed-light")
    }

    /// The last item: "Tudo em dia" with "Feito hoje", its "Desfazer" still there; the time ends in the background too.
    func testTheLastItemEndsInTudoEmDia() {
        for theme in ["light", "dark"] {
            let app = launch(theme: theme, env: ["DECO_SAMPLE_BRIEF": "few", "DECO_SAMPLE_UNDO": "12"])
            XCTAssertTrue(app.buttons["brief.triage"].waitForExistence(timeout: 15))
            app.buttons["brief.triage"].tap()
            let count = app.staticTexts["triage.position"]
            XCTAssertTrue(count.waitForExistence(timeout: 5))
            app.buttons["triage.key.e"].tap()
            XCTAssertTrue(count.wait(label: "Feito hoje: 1 · 1 esperando"), count.label)
            app.buttons["triage.key.e"].tap()
            XCTAssertTrue(app.staticTexts["Tudo em dia"].waitForExistence(timeout: 8))
            XCTAssertTrue(app.staticTexts["Feito hoje: 2"].exists)
            XCTAssertTrue(app.buttons["brief.dismissed.link"].exists)
            XCTAssertTrue(app.buttons["brief.undo"].exists, "the last action's Desfazer went with the triage")
            captureScreen("triage-continuous-end-\(theme)")
            XCUIDevice.shared.press(.home)
            sleep(13)
            app.activate()
            XCTAssertTrue(app.buttons["brief.undo"].waitForNonExistence(timeout: 5), "Desfazer outlived its time in the background")
            XCTAssertTrue(app.staticTexts["Feito hoje: 2"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    /// Large text, and a long title: the count, the buttons and "Trazer de volta" stay on screen.
    func testLargeText() {
        let size = "UICTContentSizeCategoryAccessibilityL"
        var app = launch(theme: "dark", env: ["DECO_SAMPLE_BRIEF": "full"], size: size)
        let start = app.buttons["brief.triage"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        // Slowly: a swipe past the top loads older messages.
        for _ in 0 ..< 6 where !start.isHittable { app.swipeDown(velocity: .slow) }
        start.tap()
        XCTAssertTrue(app.staticTexts["triage.position"].waitForExistence(timeout: 5))
        // The third item has the long title.
        app.swipeLeft()
        app.swipeLeft()
        app.buttons["triage.key.e"].tap()
        XCTAssertTrue(app.buttons["brief.undo"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["brief.undo"].isHittable)
        XCTAssertTrue(app.buttons["triage.key.e"].isHittable, "the bar covers the buttons")
        captureScreen("triage-continuous-large-triage")
        app.terminate()

        app = launch(theme: "dark", env: ["DECO_SAMPLE_BRIEF": "full"], size: size)
        let open = app.buttons["brief.dismissed.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        for _ in 0 ..< 6 where !open.isHittable { app.swipeDown(velocity: .slow) }
        open.tap()
        let back = app.buttons["brief.bringBack.f94aedb83899/t6"]
        for _ in 0 ..< 4 where !back.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(back.isHittable)
        captureScreen("triage-continuous-large-dismissed")
    }

    private func launch(theme: String, env: [String: String], size: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR", "-prefs.theme", theme,
                                "-home.order", "recent", "-home.closedFolders", "()", "-home.tab", "rooms",
                                "-welcomed.gui@deco.cx", "YES"]
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        app.launchEnvironment["DECO_OPEN_URL"] = "https://chat.decocms.com/b/si0123456789abcdef0123"
        app.launchEnvironment["DECO_ACCESS_TOKEN"] = "test-token"
        app.launchEnvironment["DECO_SAMPLE_DATA"] = "1"
        // 5 s is shorter than a slow runner's tap.
        app.launchEnvironment["DECO_SAMPLE_UNDO"] = "30"
        for (key, value) in env { app.launchEnvironment[key] = value }
        app.launch()
        return app
    }
}

private extension XCUIElement {
    func wait(label: String, timeout: TimeInterval = 8) -> Bool {
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: self)
        return XCTWaiter.wait(for: [done], timeout: timeout) == .completed
    }
}
