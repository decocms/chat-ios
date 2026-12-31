import XCTest

/// Milestone gates, driven from the outside.
///
/// Elements are addressed by accessibility identifier or visible text — never by
/// coordinate — so these stay stable as the layout changes.
final class DecoUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        if let run = testRun, run.totalFailureCount > 0 {
            captureScreen("failure-" + name.filter { $0.isLetter || $0.isNumber })
        }
        super.tearDown()
    }

    /// M1: a launch with no stored session lands on the login screen.
    func testColdLaunchShowsLogin() {
        let app = launch(accessToken: nil)

        XCTAssertTrue(
            app.buttons["auth.signIn"].waitForExistence(timeout: 10),
            "sign-in button never appeared"
        )
        XCTAssertFalse(app.staticTexts["Salas"].exists, "home shown while signed out")
    }

    /// An injected token gets the UI tests past the browser, onto Salas.
    func testInjectedTokenSkipsLoginAndShowsRooms() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.staticTexts["Salas"].waitForExistence(timeout: 10), "home never appeared")
        XCTAssertFalse(app.buttons["auth.signIn"].exists, "login shown despite a token")
    }

    /// Home: rooms with unread marks as the web's (a count when a person wrote; no mark when only agents did, the
    /// title is bold, or when read).
    func testHomeListsRoomsWithUnread() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 10), "room row missing")
        // A person wrote: the count (max(62, 60) − 58), not just a dot.
        XCTAssertEqual(app.staticTexts["home.unread.5eb8262ac56f"].label, "4", "no unread count on a room with news")
        // Only agents wrote: no count and no dot.
        XCTAssertFalse(app.descendants(matching: .any)["home.unread.e557920a4fe6"].exists, "agent-only news has a mark")
        XCTAssertFalse(app.descendants(matching: .any)["home.unread.f94aedb83899"].exists, "unread on a read room")
        captureScreen("home")
    }

    /// Unread without a number (only agents wrote, or it isn't for you) has no dot anywhere, light and dark: a room's
    /// row, a closed folder, the room's ⋯ with news in another thread (web waits/badge.ts).
    func testUnreadWithoutANumberHasNoDot() throws {
        continueAfterFailure = true  // every place is checked and captured, whichever fails first
        let purple: [String: [Int]] = ["light": [0x6A, 0x58, 0xD6], "dark": [0xA5, 0x95, 0xFF]]  // Theme.unread
        let red: [String: [Int]] = ["light": [0xDF, 0x22, 0x25], "dark": [0xEE, 0x35, 0x33]]  // Theme.destructive
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme]
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            XCTAssertTrue(app.buttons["home.row.e557920a4fe6"].waitForExistence(timeout: 10))
            captureScreen("unread-home-\(theme)")
            XCTAssertFalse(app.descendants(matching: .any)["home.unread.e557920a4fe6"].exists, "a dot on a room only agents wrote in (\(theme))")

            // The folder keeps only the agents' news, closed.
            app.buttons["home.row.5eb8262ac56f"].press(forDuration: 1.0)
            app.buttons["home.markRead"].tap()
            app.buttons["home.order"].tap()
            let folder = app.buttons["home.folder.fclients0001"]
            XCTAssertTrue(folder.waitForExistence(timeout: 3), "no folder in Minha ordem")
            folder.tap()
            XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForNonExistence(timeout: 3), "the folder didn't close")
            captureScreen("unread-folder-\(theme)")
            let end = folder.frame.divided(atDistance: 90, from: .maxXEdge).slice
            XCTAssertEqual(try pixels(of: purple[theme]!, in: end), 0, "a dot on a folder with agents' news (\(theme))")

            _ = launch(app, accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f", pinTheme: false)
            XCTAssertTrue(app.descendants(matching: .any)["room.message.3"].waitForExistence(timeout: 10))
            captureScreen("unread-room-\(theme)")
            let more = app.buttons["pane.more"]
            XCTAssertEqual(try pixels(of: red[theme]!, in: more.frame.insetBy(dx: -8, dy: -8)), 0, "a dot on ⋯ (\(theme))")
            app.terminate()
        }
    }

    /// How many pixels of `rect` (in points) are `color`, give or take the display's rounding.
    private func pixels(of color: [Int], in rect: CGRect) throws -> Int {
        let shot = XCUIScreen.main.screenshot().image
        let scale = shot.scale
        let area = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale).integral
        let image = try XCTUnwrap(shot.cgImage?.cropping(to: area))
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8,
                                              bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return stride(from: 0, to: bytes.count, by: 4).filter { i in (0 ..< 3).allSatisfy { abs(Int(bytes[i + $0]) - color[$0]) <= 12 } }.count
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
        // sent_via: the app on its own line under the name, with the agent's model (its name line shows only the @name).
        XCTAssertEqual(app.staticTexts["room.sentVia.3"].label, "via Decochat CLI · Claude Opus 5.5", "no sent via under the agent's name")
        XCTAssertEqual(app.staticTexts["room.sentVia.4"].label, "via Decochat for Android", "no sent via under Rafael's name")
        XCTAssertFalse(app.staticTexts["room.sentVia.2"].exists, "sent via on a message without one")
        captureScreen("room-sent-via")
        // WhatsApp-like: others on the left in a bubble beside their 28 face, yours on the right with ✓✓ in the corner.
        let face = app.buttons["room.avatar.4"], file = app.buttons["room.file.f1"]
        let any = app.descendants(matching: .any), mid = app.frame.midX
        XCTAssertTrue(file.waitForExistence(timeout: 5), "no file chip")
        XCTAssertEqual(face.frame.width, 28, accuracy: 1, "the face is not 28")
        XCTAssertGreaterThanOrEqual(file.frame.minX, face.frame.maxX, "the message's parts aren't in the bubble beside the face")
        let theirs = any["room.bubble.4"], yours = any["room.bubble.2"]
        XCTAssertLessThan(theirs.frame.minX, mid, "Rafael's bubble isn't on the left")
        XCTAssertGreaterThan(yours.frame.maxX, theirs.frame.maxX, "your bubble isn't on the right")
        XCTAssertGreaterThan(yours.frame.minX, app.frame.minX + 40, "your bubble starts at the left edge")
        XCTAssertFalse(app.buttons["room.avatar.2"].exists, "a face on your own message")
        XCTAssertTrue(any["room.checks.read.2"].exists || any["room.checks.sent.2"].exists, "no ✓✓ on your message")
        XCTAssertFalse(any["room.checks.read.4"].exists || any["room.checks.sent.4"].exists, "✓✓ on Rafael's message")
        XCTAssertTrue(any["room.stamp.4"].exists, "no time in Rafael's bubble")
        // chat.reply: the quote is a block in the bubble, over the message's parts.
        let quote = app.buttons["room.quote.4"]
        XCTAssertTrue(quote.exists, "no quote on the reply")
        XCTAssertLessThan(quote.frame.maxY, file.frame.minY, "the quote is not above the message")
        XCTAssertGreaterThanOrEqual(quote.frame.minX, theirs.frame.minX, "the quote is outside the bubble")
        XCTAssertTrue(app.staticTexts["Hoje"].exists, "no day separator")
        XCTAssertTrue(any["room.dayPill"].exists, "the day isn't a pill")

        let composer = app.textFields["room.composer"]
        XCTAssertFalse(app.buttons["room.send"].exists, "send shown with an empty draft (the mic takes its place)")
        XCTAssertTrue(app.buttons["room.dictate"].exists, "no mic with an empty draft")
        composer.tap()
        // Trailing space: the iPhone keyboard leaves one after autocorrect.
        composer.typeText("oi do iPhone ")
        app.buttons["room.send"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.message.6"].waitForExistence(timeout: 5), "posted message not shown")
        XCTAssertFalse((composer.value as? String ?? "").contains("oi do iPhone"), "composer not cleared after sending")
        captureScreen("room")
    }

    /// room-shell.top-bar: a long room name fits between the back button and
    /// Busca/⋮ (a room's main, deco.chat msg 3328) instead of running under them.
    func testLongRoomTitleDoesNotOverlapButtons() {
        let app = launch(accessToken: "test-token")
        let row = app.buttons["home.row.e557920a4fe6"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        app.showMainChat()
        let title = app.descendants(matching: .any)["room.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "no room title")
        captureScreen("room-long-title")
        let search = app.navigationBars.buttons["pane.open.search"]
        XCTAssertLessThanOrEqual(title.frame.maxX, search.frame.minX + 1, "title runs under the Busca button")
        XCTAssertGreaterThanOrEqual(title.frame.minX, 44, "title runs under the back button")
        XCTAssertTrue(app.navigationBars.buttons["pane.more"].isHittable, "⋮ pushed into the overflow menu")
    }

    /// navigation.favorites: "Favoritar sala" in a room's menu puts it in Favoritos, on top of the rail behind a star
    /// that closes and opens; "Tirar dos favoritos" takes it out, and with no star there's no folder.
    func testFavoritesFolder() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.buttons["home.order"].waitForExistence(timeout: 10))
        app.buttons["home.order"].tap()
        let favorites = app.buttons["home.favorites"]
        XCTAssertFalse(favorites.waitForExistence(timeout: 1), "Favoritos without a star")
        let room = app.buttons["home.row.5eb8262ac56f"]
        XCTAssertTrue(room.waitForExistence(timeout: 3))
        room.press(forDuration: 1.0)
        app.buttons["home.room.favorite"].tap()
        XCTAssertTrue(favorites.waitForExistence(timeout: 3), "starred room but no Favoritos")
        XCTAssertEqual(app.buttons.matching(identifier: "home.row.5eb8262ac56f").count, 2, "starred room not in Favoritos")
        favorites.tap()
        XCTAssertEqual(app.buttons.matching(identifier: "home.row.5eb8262ac56f").count, 1, "closed Favoritos still shows its rooms")
        favorites.tap()
        room.press(forDuration: 1.0)
        app.buttons["home.room.favorite"].tap()
        XCTAssertFalse(favorites.waitForExistence(timeout: 2), "Favoritos stays with no star")
    }

    /// navigation.reorder + navigation.folders: Minha ordem shows your folders; a folder closes; "Mover para pasta"
    /// puts a room in it; "Renomear pasta" renames it in its row; "Nova pasta…" opens with the name field; "Excluir
    /// pasta" frees its rooms and Desfazer brings it back.
    func testRailOrderAndFolders() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.buttons["home.order"].waitForExistence(timeout: 10))
        app.buttons["home.order"].tap()
        let folder = app.buttons["home.folder.fclients0001"]
        XCTAssertTrue(folder.waitForExistence(timeout: 3), "no folder in Minha ordem")
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].exists, "open folder hides its rooms")
        folder.tap()
        XCTAssertFalse(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 1), "closed folder still shows its rooms")
        folder.tap()

        // chat-ux sits low, under the tab bar: lift the list a little (not so far the folder slides under the header).
        let ux = app.buttons["home.row.f94aedb83899"], list = app.descendants(matching: .any)["home.list"]
        if ux.frame.maxY > app.tabBars.firstMatch.frame.minY - 90 {
            list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
                .press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
        }
        ux.press(forDuration: 1.0)
        app.buttons["home.move"].tap()
        let into = app.buttons["home.move.to.fclients0001"]
        XCTAssertTrue(into.waitForExistence(timeout: 3), "no folder in the Mover para pasta sheet")
        into.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == '3 salas'")).firstMatch.waitForExistence(timeout: 3),
                      "room didn't join the folder")

        // Renomear pasta: the name opens in the folder's own row.
        folder.press(forDuration: 1.0)
        app.buttons["home.folder.rename"].tap()
        let name = app.textFields["home.folder.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 3), "no name field in the row")
        name.clearAndType("Apps")
        app.buttons["home.folder.save"].tap()
        XCTAssertTrue(app.buttons["home.folder.fclients0001"].staticTexts["Apps"].waitForExistence(timeout: 3), "folder not renamed")

        // Excluir pasta: its rooms stay on the list, and Desfazer brings the folder back with its name.
        app.buttons["home.folder.more.fclients0001"].tap()
        app.buttons["home.folder.delete"].tap()
        XCTAssertFalse(app.buttons["home.folder.fclients0001"].waitForExistence(timeout: 1), "deleted folder still listed")
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].exists, "a deleted folder's room left the list")
        app.buttons["home.folder.undo"].tap()
        XCTAssertTrue(app.buttons["home.folder.fclients0001"].staticTexts["Apps"].waitForExistence(timeout: 3), "Desfazer didn't bring it back")

        // Organizar: drag a room alone above the folder.
        app.buttons["home.row.f94aedb83899"].press(forDuration: 1.0)
        app.buttons["home.move"].tap()
        app.buttons["home.move.out"].tap()
        // The taller WhatsApp-like header leaves Organizar past the chips' edge.
        if !app.buttons["home.organize"].isHittable { app.buttons["home.order"].swipeLeft() }
        app.buttons["home.organize"].tap()
        let handle = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reordenar chat-ux'")).firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 3), "no drag handle while organizing")
        handle.press(forDuration: 0.6, thenDragTo: folder)
        app.buttons["home.organize"].tap()
        XCTAssertLessThan(app.buttons["home.row.f94aedb83899"].frame.minY, folder.frame.minY, "drag didn't move the room up")
        captureScreen("rail")

        // Nova pasta…: the field opens empty with the room's name as the hint; Salvar empty keeps that name.
        app.buttons["home.row.f94aedb83899"].press(forDuration: 1.0)
        app.buttons["home.move"].tap()
        app.buttons["home.move.newFolder"].tap()
        let field = app.textFields["home.folder.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 3), "a new folder opened no name field")
        captureScreen("rail-new-folder")
        app.buttons["home.folder.save"].tap()
        // Its row: the room's name and "1 sala" (not "1 salas"); never an unnamed "Pasta".
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == '1 sala'")).firstMatch.waitForExistence(timeout: 3),
                      "no new folder with one room")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'home.folder.f'")).matching(
            NSPredicate(format: "label CONTAINS 'chat-ux'")).count, 1, "a new folder isn't named after its room")
        XCTAssertFalse(app.staticTexts["Pasta"].exists, "an unnamed \"Pasta\"")
    }

    /// onboarding.welcome: someone else's room greets you in four steps, once.
    func testWelcome() {
        let app = XCUIApplication()
        app.launchArguments += ["-welcomed.gui@deco.cx", "NO"]
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR", "-prefs.theme", "auto"]
        app.launchEnvironment["DECO_ACCESS_TOKEN"] = "test-token"
        app.launchEnvironment["DECO_SAMPLE_DATA"] = "1"
        app.launchEnvironment["DECO_OPEN_URL"] = "https://chat.decocms.com/b/e557920a4fe6"
        app.launch()
        let next = app.buttons["room.welcome.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 10), "no welcome in someone else's room")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Rafael'")).firstMatch.exists, "doesn't say who called you")
        next.tap(); next.tap(); next.tap()
        XCTAssertTrue(app.buttons["room.welcome.copy"].exists, "no setup line on the last step")
        captureScreen("welcome")
        app.buttons["Entrar na sala"].tap()
        XCTAssertFalse(next.waitForExistence(timeout: 2), "welcome didn't close")
    }

    /// inbox.workspace: an Inbox item opens its thread with the thing it's about one tap away.
    func testMessageLinkOffersItsArtifact() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f#m4")
        let bar = app.descendants(matching: .any)["room.artifact"]
        XCTAssertTrue(bar.waitForExistence(timeout: 8), "no artifact offered")
        XCTAssertTrue(bar.staticTexts["briefing.pdf"].exists, "wrong artifact")
        captureScreen("link-artifact")
    }

    /// In a thread linked straight to, back opens the room's threads list (decocms/chat#1522); there, back goes home.
    func testBackFromAThreadGoesToMain() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=a5671a52")
        let back = app.buttons["room.backToMain"]
        XCTAssertTrue(back.waitForExistence(timeout: 10), "no back to main in a thread")
        XCTAssertTrue(back.label.hasPrefix("Voltar para os threads da sala"), "← in a thread: \(back.label)")
        back.tap()
        XCTAssertTrue(app.otherElements["room.threadsPanel"].waitForExistence(timeout: 5), "didn't open the threads list")
        XCTAssertFalse(back.exists, "back-to-main still shown on main")
        app.showAllThreads()
        // A thread opened from the list: ← comes back to the list, not to the main chat.
        app.buttons["room.thread.d3d3d3d3"].tap()
        XCTAssertTrue(back.waitForExistence(timeout: 5), "the list's row didn't open its thread")
        back.tap()
        XCTAssertTrue(app.otherElements["room.threadsPanel"].waitForExistence(timeout: 5), "← didn't return to the list")
        app.goBack()
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 5), "back on main didn't go home")
    }

    func testEdgeSwipeGoesBackFromThreadAndRoom() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=a5671a52")
        XCTAssertTrue(app.buttons["room.backToMain"].waitForExistence(timeout: 10))
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.55))
            .withOffset(CGVector(dx: 3, dy: 0))
        let destination = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.55))
        edge.press(forDuration: 0.05, thenDragTo: destination)
        XCTAssertTrue(app.descendants(matching: .any)["room.message.3"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["room.replyBar"].exists)
        edge.press(forDuration: 0.05, thenDragTo: destination)
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 5))
    }

    /// navigation.history (web router.ts): a thread, its room's list (the room's icon), another thread; ← goes back the
    /// same way: the list, the thread before, then (a link's thread, nothing before) its room's list.
    func testBackFromAThreadReturnsToTheThreadBefore() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=a5671a52")
        let roomIcon = app.buttons["room.threadsLink"]
        XCTAssertTrue(roomIcon.waitForExistence(timeout: 10), "no room icon in the thread's title")
        roomIcon.tap()
        app.showAllThreads()
        let other = app.buttons["room.thread.d3d3d3d3"]
        XCTAssertTrue(other.waitForExistence(timeout: 5))
        other.tap()
        let back = app.buttons["room.backToMain"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(back.label.hasPrefix("Voltar para os threads da sala"), "← doesn't name the list: \(back.label)")
        back.tap()
        XCTAssertTrue(app.otherElements["room.threadsPanel"].waitForExistence(timeout: 5), "didn't go back to the list")
        let fromList = app.buttons["room.back"]
        XCTAssertTrue(fromList.label.hasPrefix("Voltar à thread anterior"), "← on the list doesn't name the thread before")
        fromList.tap()
        XCTAssertTrue(app.staticTexts["Implementar o app iOS"].waitForExistence(timeout: 5), "← didn't return to the thread before")
        XCTAssertTrue(back.label.hasPrefix("Voltar para os threads da sala"), "a link's thread doesn't go back to its room")
        back.tap()
        XCTAssertTrue(app.otherElements["room.threadsPanel"].waitForExistence(timeout: 5), "didn't open the threads list")
        XCTAssertFalse(back.exists, "back-to-main still shown on main")
    }

    /// A vertical drag on a message scrolls the timeline.
    func testTimelineScrollsUpAfterReplying() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=d3d3d3d3")
        let option = app.buttons["interactive.option.-5.Z3b"].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 10))
        // The question can be below the poll and chart during initial layout.
        app.scrollTo(option, attempts: 4)
        XCTAssertTrue(option.isHittable, "reply choice is offscreen")
        option.tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.replyBar"].firstMatch.waitForExistence(timeout: 3))
        app.buttons["room.send"].firstMatch.tap()
        let approve = app.buttons["interactive.option.-4.Aprovar"].firstMatch
        for _ in 0 ..< 4 {
            if approve.exists && approve.frame.minY > 200 && approve.frame.intersects(app.frame) { break }
            app.swipeDown(velocity: .slow)
        }
        XCTAssertTrue(approve.exists && approve.isHittable, "approval did not return to view")
        XCTAssertGreaterThan(approve.frame.minY, 200, "the timeline didn't scroll back up")
    }

    /// chat.attachments: audio plays in the message.
    func testAudioPlaysInline() {
        let app = openSampleRoom()
        let play = app.buttons["room.audio.a1"]
        app.scrollTo(play)
        XCTAssertTrue(play.waitForExistence(timeout: 5), "no inline audio player")
        play.tap()
        XCTAssertTrue(app.buttons["Pausar"].waitForExistence(timeout: 5), "audio didn't start")
    }

    /// call.start-join / stage / mic / persist (samples: no media): start from ⋮,
    /// see who's in and who's speaking, mute, minimize to the strip, hang up.
    func testCallStageMuteMinimizeHangUp() {
        let app = openSampleRoom()
        app.buttons["pane.more"].tap()
        app.buttons["call.start"].tap()
        let stage = app.descendants(matching: .any)["call.stage"]
        XCTAssertTrue(stage.waitForExistence(timeout: 5), "no call stage")
        let rafael = app.descendants(matching: .any)["call.tile.rafael@deco.cx"]
        XCTAssertTrue(rafael.exists, "the other person isn't on the stage")
        XCTAssertEqual(rafael.value as? String, "falando", "speaking not shown")
        app.buttons["call.mic"].tap()
        XCTAssertEqual(app.buttons["call.mic"].label, "Ligar microfone", "mute didn't take")
        XCTAssertTrue(app.descendants(matching: .any)["call.output"].exists, "no audio output picker")
        XCTAssertTrue(app.buttons["call.more"].exists, "no Mais opções (mic)")
        // call.per-person: silence Rafael for me only.
        rafael.press(forDuration: 1.0)
        app.buttons["call.silence.rafael@deco.cx"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["call.silenced.rafael@deco.cx"].waitForExistence(timeout: 3), "no silenced mark")
        app.buttons["call.minimize"].tap()
        let strip = app.buttons["call.strip"]
        XCTAssertTrue(strip.waitForExistence(timeout: 5), "no 'Na call' strip after minimizing")
        captureScreen("call-strip")
        strip.tap()
        XCTAssertTrue(stage.waitForExistence(timeout: 5))
        captureScreen("call-stage")
        app.buttons["call.hangUp"].tap()
        XCTAssertFalse(stage.waitForExistence(timeout: 2), "stage still up after hanging up")
        XCTAssertFalse(strip.exists, "strip still up after hanging up")
    }

    /// Entering a room brings its last page only; older lines come one page per
    /// scroll to the top (it used to pull the whole history in a cascade).
    func testOlderPagesOnlyWhenScrolledToTheTop() {
        let app = openSampleRoom()
        sleep(2)
        XCTAssertFalse(app.descendants(matching: .any)["room.message.-1001"].exists, "older lines loaded on the way in")
        let timeline = app.scrollViews["room.timeline"]
        let firstOlder = app.descendants(matching: .any)["room.message.-1001"]
        // Once the first page appears, another swipe can request a second page.
        for _ in 0 ..< 8 {
            timeline.swipeDown(velocity: .slow)
            if firstOlder.waitForExistence(timeout: 2) { break }
        }
        XCTAssertTrue(firstOlder.waitForExistence(timeout: 5), "no older page at the top")
        XCTAssertFalse(app.descendants(matching: .any)["room.message.-1011"].waitForExistence(timeout: 2),
                       "loaded a second page without another swipe")
        XCTAssertFalse(app.descendants(matching: .any)["room.message.-1040"].exists, "loaded far more than one page")
    }

    /// agents.personas: an agent of yours can be renamed and removed.
    func testRenameAndRemoveYourAgent() {
        let app = openSampleRoom()
        openPane(app, "agents")
        let row = app.switches["agents.delivery.a1"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.press(forDuration: 1.0)
        app.buttons["agents.rename.a1"].tap()
        let field = app.alerts.firstMatch.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3), "no rename field")
        field.clearAndType("revisor")
        app.alerts.firstMatch.buttons["Salvar"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '@revisor'")).firstMatch.waitForExistence(timeout: 3),
                      "not renamed")
        row.press(forDuration: 1.0)
        app.buttons["agents.remove.a1"].tap()
        app.buttons["agents.removeConfirm"].firstMatch.tap()
        XCTAssertFalse(row.waitForExistence(timeout: 2), "removed agent still listed")
    }

    /// dms.conversation: a DM shows the person's face and status on top, no Doc or Pessoas, and search.
    func testOfficialChatChannelIsReceiveOnlyAndOpensAnApp() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchEnvironment["DECO_SAMPLE_CHAT_CHANNEL"] = "1"
            // chat's channel is a conversation: it is in the DMs tab (web #1489).
            app.launchArguments += ["-prefs.theme", theme, "-home.tab", "dms"]
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            let channel = app.buttons["home.row.ch0123456789abcdef0123"]
            XCTAssertTrue(channel.waitForExistence(timeout: 10))
            channel.tap()
            XCTAssertTrue(app.staticTexts["room.receiveOnly"].waitForExistence(timeout: 10))
            XCTAssertFalse(app.descendants(matching: .any)["room.composer"].exists)
            XCTAssertFalse(app.buttons["pane.open.people"].exists)
            XCTAssertFalse(app.buttons["pane.open.doc"].exists)
            captureScreen("chat-channel-\(theme)")

            let attachment = app.buttons["room.file.f2"]
            XCTAssertTrue(attachment.waitForExistence(timeout: 5))
            attachment.tap()
            XCTAssertTrue(app.webViews.staticTexts["sala: chat"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["apps.closeDocument"].exists)
            captureScreen("chat-channel-app-\(theme)")
            app.buttons["apps.closeDocument"].tap()

            let avatar = app.buttons["room.avatar.1"]
            XCTAssertTrue(avatar.waitForExistence(timeout: 5))
            avatar.tap()
            let profile = app.descendants(matching: .any)["account.profile"]
            XCTAssertTrue(profile.waitForExistence(timeout: 5))
            XCTAssertTrue(profile.staticTexts["Perfil oficial do deco.chat"].exists)
            captureScreen("chat-official-profile-\(theme)")
            app.terminate()
        }
    }

    func testOfficialChatMentionSuggestionInsertsHandle() {
        let app = openSampleRoom()
        let composer = app.descendants(matching: .any)["room.composer"]
        composer.tap()
        composer.typeText("@ch")
        let suggestion = app.buttons["interactive.mention.ai"]
        XCTAssertTrue(suggestion.waitForExistence(timeout: 5))
        suggestion.tap()
        XCTAssertEqual((composer.value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), "@chat")
    }

    func testDMIsASimplerRoom() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/dm0123456789abcdef0123")
        let search = app.buttons["pane.open.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10), "no search in the DM's bar")
        XCTAssertFalse(app.buttons["pane.open.doc"].exists, "a DM shows Doc")
        XCTAssertFalse(app.buttons["pane.open.people"].exists, "a DM shows Pessoas")
        search.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pane.searchField"].waitForExistence(timeout: 5), "search didn't open")
    }

    /// account.signout-all: confirm, then you're out (samples skip the server call).
    func testSignOutOfAllDevices() {
        let app = launch(accessToken: "test-token")
        app.openYou()
        let all = app.buttons["account.signOutAll"]
        app.scrollTo(all)
        XCTAssertTrue(all.waitForExistence(timeout: 5), "no Sair de todos os aparelhos")
        all.tap()
        app.buttons["account.confirmSignOutAll"].firstMatch.tap()
        XCTAssertTrue(app.buttons["login.signin"].waitForExistence(timeout: 5) || app.buttons.matching(NSPredicate(format: "label CONTAINS 'Entrar'")).firstMatch.waitForExistence(timeout: 5),
                      "still signed in")
    }

    /// navigation.room-badges: a room with a call on shows a green phone and who's in it.
    /// room-sidebar.agent-presence: your agents' chip in Pessoas opens their card with the plan usage.
    func testCallBadgeAndAgentLimitsInPeople() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.descendants(matching: .any)["home.call.f94aedb83899"].waitForExistence(timeout: 10), "no call mark on the room")
        XCTAssertTrue(app.staticTexts["home.preview.f94aedb83899"].label.contains("Na call"), "the line doesn't say who's in the call")
        app.buttons["home.row.5eb8262ac56f"].tap()
        app.showMainChat()
        // A room's main: Equipe is in ⋮ (deco.chat msg 3328).
        XCTAssertTrue(app.buttons["pane.more"].waitForExistence(timeout: 10))
        app.buttons["pane.more"].tap()
        let people = app.buttons["pane.open.people"]
        XCTAssertTrue(people.waitForExistence(timeout: 5))
        people.tap()
        let chip = app.buttons["pane.teamChip.gui@deco.cx"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        chip.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pane.teamUsage"].firstMatch.waitForExistence(timeout: 3), "no plan usage in your agents' card")
    }

    /// navigation.guide: Você's "Guia do deco.chat" (the old header's 📖, web #1484) opens your guide room.
    func testGuideOpensItsRoom() {
        let app = launch(accessToken: "test-token")
        app.openYou()
        let guide = app.buttons["home.guide"]
        XCTAssertTrue(guide.waitForExistence(timeout: 10), "no guide on Você")
        captureScreen("you-places")
        guide.tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.title"].waitForExistence(timeout: 5), "guide room didn't open")
    }

    /// Profiling only (DECO_PROFILE=1 in the test's environment): a busy room
    /// opened and scrolled, for Time Profiler to attach to.
    func testProfileBusyRoom() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DECO_PROFILE"] != nil, "profiling only")
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-welcomed.gui@deco.cx", "YES"]
        app.launchEnvironment["DECO_ACCESS_TOKEN"] = "test-token"
        app.launchEnvironment["DECO_SAMPLE_DATA"] = "1"
        app.launchEnvironment["DECO_SAMPLE_HEAVY"] = "1"
        app.launch()
        sleep(8)  // time for the profiler to attach
        for _ in 0 ..< 3 {
            app.buttons["home.row.5eb8262ac56f"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["room.timeline"].waitForExistence(timeout: 10))
            let timeline = app.scrollViews["room.timeline"]
            for _ in 0 ..< 6 { timeline.swipeDown(velocity: .fast) }
            for _ in 0 ..< 6 { timeline.swipeUp(velocity: .fast) }
            app.goBack()
        }
    }

    /// Profiling only: how long a busy room takes to open, and how much scrolling it hitches.
    func testMeasureBusyRoom() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["DECO_PROFILE"] != nil, "profiling only")
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-welcomed.gui@deco.cx", "YES"]
        app.launchEnvironment["DECO_ACCESS_TOKEN"] = "test-token"
        app.launchEnvironment["DECO_SAMPLE_DATA"] = "1"
        app.launchEnvironment["DECO_SAMPLE_HEAVY"] = "1"
        for key in ["DECO_EXP_WINDOW", "DECO_EXP_PLAIN", "DECO_EXP_NOMENU"] where ProcessInfo.processInfo.environment[key] != nil {
            app.launchEnvironment[key] = "1"
        }
        app.launch()
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 10))
        let open = XCTOSSignpostMetric(subsystem: "cx.deco.ios", category: "perf", name: "RoomOpen")
        let openOptions = XCTMeasureOptions()
        openOptions.iterationCount = 4
        openOptions.invocationOptions = [.manuallyStop]
        measure(metrics: [open], options: openOptions) {
            app.buttons["home.row.5eb8262ac56f"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["room.timeline"].waitForExistence(timeout: 20))
            stopMeasuring()
            app.goBack()
            XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 10))
        }
    }

    /// navigation.room-switcher: ⋮ › Trocar de sala jumps to another room
    /// without the home; Início goes back to the list.
    func testRoomSwitcher() {
        let app = openSampleRoom()
        app.buttons["pane.more"].tap()
        app.buttons["home.switcher.open"].tap()
        let other = app.buttons["home.switcher.room.f94aedb83899"]
        XCTAssertTrue(other.waitForExistence(timeout: 5), "switcher doesn't list the rooms")
        XCTAssertTrue(app.buttons["home.switcher.room.5eb8262ac56f"].isSelected, "open room not marked")
        // inbox.wait-badges: conversations unread for you (1), not the asks waiting on you (2).
        XCTAssertTrue(app.buttons["home.switcher.home"].label.contains("1 conversa não lida pra você"), app.buttons["home.switcher.home"].label)
        other.tap()
        let switched = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'room.title' AND label CONTAINS 'chat-ux'")).firstMatch
        XCTAssertTrue(switched.waitForExistence(timeout: 5), "didn't switch rooms")
        app.buttons["pane.more"].tap()
        app.buttons["home.switcher.open"].tap()
        app.buttons["home.switcher.home"].tap()
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 5), "Início didn't go home")
    }

    /// Threads: the drawer lists them with progress and news; opening one shows
    /// only its messages and writes into it. The top bar's title is only a label: it opens nothing (deco.chat msg 3135).
    func testThreadDrawerOpensAThread() {
        let app = openSampleRoom()
        XCTAssertFalse(app.descendants(matching: .any)["room.message.5"].exists, "a thread's line leaked into main")
        let title = app.descendants(matching: .any)["room.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5), "no room title")
        XCTAssertFalse(app.buttons["room.title"].exists, "the room title is still a button")
        title.tap()
        XCTAssertFalse(app.otherElements["room.threadTabs"].waitForExistence(timeout: 2), "the title opened the threads")
        app.buttons["threadBar.threads"].tap()
        app.showAllThreads()
        let thread = app.buttons["room.thread.a5671a52"]
        XCTAssertTrue(thread.waitForExistence(timeout: 5), "thread missing from the drawer")
        XCTAssertTrue(app.staticTexts["1/2 tarefas"].exists, "no task progress")
        captureScreen("threads")
        thread.tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.message.5"].waitForExistence(timeout: 5), "thread's message not shown")
        XCTAssertFalse(app.descendants(matching: .any)["room.message.2"].exists, "main's lines shown in a thread")
        XCTAssertTrue(app.staticTexts["Implementar o app iOS"].exists, "header doesn't name the thread")
    }

    /// The Escada: a thread's bar has no Threads; its ‹ goes up to the room's list (a link's thread has nothing before),
    /// with Threads the open item; a row opens its thread. ⋮ has no Threads; a DM has no foot bar.
    func testFootBarThreadsOpensTheRoomsThreads() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=a5671a52")
        let bar = app.descendants(matching: .any)["threadBar"]
        let up = bar.buttons["threadBar.back"].firstMatch
        XCTAssertTrue(up.waitForExistence(timeout: 10), "no back slot in the foot bar")
        XCTAssertFalse(bar.buttons["threadBar.threads"].exists, "Threads in a thread's bar")
        XCTAssertEqual(up.label, "Voltar para deco.chat iOS (Swift)")
        app.navigationBars.buttons["pane.more"].tap()
        XCTAssertTrue(app.buttons["pane.open.apps"].waitForExistence(timeout: 3), "⋮ didn't open")
        XCTAssertFalse(app.buttons["room.threads"].exists, "Threads still in ⋮")
        app.buttons["pane.open.apps"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pane.view.apps"].waitForExistence(timeout: 5), "⋮ › Apps opened no pane")
        bar.buttons["threadBar.chat"].firstMatch.tap()
        XCTAssertTrue(app.buttons["room.backToMain"].waitForExistence(timeout: 5), "Chat didn't come back")
        up.tap()
        XCTAssertTrue(app.otherElements["room.threadsPanel"].waitForExistence(timeout: 5), "‹ didn't go up to the room's list")
        XCTAssertTrue(bar.buttons["threadBar.threads"].firstMatch.isSelected, "Threads isn't the open item")
        app.showAllThreads()
        let other = app.buttons["room.thread.d3d3d3d3"]
        XCTAssertTrue(other.waitForExistence(timeout: 5), "no thread in the list")
        captureScreen("threadbar-threads")
        other.tap()
        XCTAssertTrue(other.waitForNonExistence(timeout: 5), "the list stayed open")

        let dm = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/dm0123456789abcdef0123")
        XCTAssertTrue(dm.buttons["pane.more"].waitForExistence(timeout: 10))
        XCTAssertFalse(dm.descendants(matching: .any)["threadBar"].exists, "a foot bar in a DM")
    }

    func testThreadDrawerShowsMostRecentActivityFirst() {
        let app = openSampleRoom()
        app.buttons["threadBar.threads"].tap()
        app.showAllThreads()
        let newest = app.buttons["room.thread.d3d3d3d3"]
        let older = app.buttons["room.thread.a5671a52"]
        XCTAssertTrue(newest.waitForExistence(timeout: 5))
        XCTAssertTrue(older.exists)
        XCTAssertLessThan(newest.frame.minY, older.frame.minY)
    }

    func testForYouShowsServerMentionOutsideTheLoadedMessages() {
        let app = openSampleRoom()
        app.buttons["threadBar.threads"].tap()
        let forYou = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Pra você")).firstMatch
        XCTAssertTrue(forYou.waitForExistence(timeout: 5))
        forYou.tap()
        XCTAssertTrue(app.buttons["room.thread.b1b1b1b1"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["room.thread.8fc27f3c"].exists)
        XCTAssertFalse(app.buttons["room.thread.c2c2c2c2"].exists)
        captureScreen("threads-for-you")
    }

    /// composer.drafts (web OrphanDrafts.svelte): a draft whose thread is gone shows under the composer; its review
    /// shows it read-only and discards it.
    func testOrphanDraftInTheComposer() {
        let app = XCUIApplication()
        app.launchEnvironment["DECO_SAMPLE_ORPHAN"] = "1"
        _ = launch(app, accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f")
        let strip = app.descendants(matching: .any)["room.orphans"]
        XCTAssertTrue(strip.waitForExistence(timeout: 10), "no Rascunhos de conversas removidas")
        XCTAssertTrue(app.staticTexts["Rascunhos de conversas removidas: 1"].exists)
        let review = app.buttons["room.orphan.0rphan00"]
        XCTAssertEqual(review.label, "Revisar rascunho: 0rphan00")
        review.tap()
        let discard = app.buttons["room.orphanDiscard"]
        XCTAssertTrue(discard.waitForExistence(timeout: 3), "no review")
        XCTAssertTrue(app.buttons["room.orphanCopy"].exists, "no Copiar")
        XCTAssertTrue(app.descendants(matching: .any)["room.orphanText"].exists, "the review doesn't show the draft")
        captureScreen("orphan-review")
        discard.tap()
        XCTAssertTrue(strip.waitForNonExistence(timeout: 3), "the discarded draft stayed")
    }

    /// Reply by swiping left, then the posted reply quotes the original.
    func testSwipeToReplyQuotesTheOriginal() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=a5671a52")
        let message = app.descendants(matching: .any)["room.message.5"]
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        let rightwardStart = message.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        let leftwardStart = rightwardStart.withOffset(CGVector(dx: 140, dy: 0))
        rightwardStart.press(forDuration: 0.05, thenDragTo: leftwardStart)
        XCTAssertFalse(app.descendants(matching: .any)["room.replyBar"].exists, "right swipe started a reply")
        leftwardStart.press(forDuration: 0.05, thenDragTo: rightwardStart)
        XCTAssertTrue(app.descendants(matching: .any)["room.replyBar"].waitForExistence(timeout: 3), "swipe didn't start a reply")
        captureScreen("swipe-reply")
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

    // MARK: Epic 1 — Base

    /// auth.login-error: when the sign-in page itself can't load, the button
    /// offers "Tentar de novo" and the error is on screen.
    func testLoginPageUnreachableOffersRetry() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR"]
        app.launchEnvironment["DECO_LOGIN_UNREACHABLE"] = "1"
        app.launch()
        let button = app.buttons["auth.signIn"]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        XCTAssertEqual(button.label, "Entrar com a deco")
        button.tap()
        XCTAssertTrue(app.descendants(matching: .any)["auth.error"].waitForExistence(timeout: 5), "no error shown")
        XCTAssertEqual(app.buttons["auth.signIn"].label, "Tentar de novo")
    }

    /// auth.access-request: a non-member opens the room's link, asks, sees it sent.
    func testRoomLinkAsksForAccess() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/askroom0001")
        let ask = app.buttons["gate.ask"]
        XCTAssertTrue(ask.waitForExistence(timeout: 10), "no Pedir acesso")
        ask.tap()
        XCTAssertTrue(app.descendants(matching: .any)["gate.asked"].waitForExistence(timeout: 5), "no Pedido enviado")
    }

    /// auth.invite-accept: an invited person sees Entrar na sala and Recusar; accepting opens the room.
    func testInviteLinkAcceptOpensTheRoom() {
        let app = launch(accessToken: "test-token", url: "cx.deco.ios://b/invited0001")
        let accept = app.buttons["gate.accept"]
        XCTAssertTrue(accept.waitForExistence(timeout: 10), "no Entrar na sala")
        XCTAssertTrue(app.buttons["gate.decline"].exists, "no Recusar")
        accept.tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.timeline"].waitForExistence(timeout: 10), "room didn't open")
    }

    /// auth.room-missing: a link to a room that doesn't exist says so.
    func testLinkToMissingRoom() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/nope00000000")
        XCTAssertTrue(app.staticTexts["gate.missing"].waitForExistence(timeout: 10), "no Sala não encontrada")
    }

    /// navigation.deep-links: a link to a room you're in opens it on the thread it names.
    func testLinkOpensRoomOnItsThread() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=a5671a52")
        XCTAssertTrue(app.descendants(matching: .any)["room.message.5"].waitForExistence(timeout: 10), "thread not opened")
    }

    /// account.settings: Configurações with Perfil, Este aparelho and Conta, and the theme applies at once.
    func testSettingsHaveTheirSectionsAndThemeSwitches() {
        let app = launch(accessToken: "test-token", pinTheme: false)
        app.openYou()
        XCTAssertTrue(app.staticTexts["PERFIL"].waitForExistence(timeout: 5) || app.staticTexts["Perfil"].exists, "no Perfil")
        XCTAssertTrue(app.textFields["account.name"].exists, "no name field")
        XCTAssertTrue(app.textFields["account.handle"].exists, "no @handle field")
        captureScreen("settings")
        app.scrollTo(app.buttons["account.theme"])
        app.buttons["account.theme"].tap()
        app.buttons["Escuro"].tap()
        XCTAssertTrue(app.buttons["account.theme"].label.contains("Escuro"), "theme didn't change")
        app.buttons["account.theme"].tap()
        app.buttons["Automático"].tap()
        // The form re-renders dark: its cell background is no longer light.
        XCTAssertTrue(app.buttons["account.theme"].label.contains("Automático"), "theme didn't go back")
        // notifications.blocked-help: Notificações in Este aparelho (samples: allowed, so no Como permitir).
        let notifications = app.descendants(matching: .any).matching(identifier: "account.notifications").firstMatch
        app.scrollTo(notifications)
        XCTAssertTrue(notifications.exists, "no Notificações row")
        XCTAssertFalse(app.buttons["account.notificationsAllow"].exists, "Como permitir while allowed")
        app.scrollTo(app.switches["account.faceID"])
        XCTAssertTrue(app.switches["account.faceID"].waitForExistence(timeout: 3), "no Face ID lock switch")
        // account.auto-approve: "Aprovar tudo", on by default (web AutoApproveSetting).
        let autoApprove = app.switches["account.autoApprove"]
        app.scrollTo(autoApprove)
        XCTAssertTrue(autoApprove.waitForExistence(timeout: 3), "no Aprovar tudo switch")
        XCTAssertEqual(autoApprove.value as? String, "1", "Aprovar tudo is not on by default")
        // account.settings: Nível de notificações in Conta (web NotificationLevelSetting).
        let level = app.descendants(matching: .any).matching(identifier: "account.notificationLevel").firstMatch
        app.scrollTo(level)
        XCTAssertTrue(level.exists, "no Nível de notificações")
        let email = app.descendants(matching: .any).matching(identifier: "account.email").firstMatch
        app.scrollTo(email)
        XCTAssertTrue(email.exists, "no account email")
        let logins = app.descendants(matching: .any).matching(identifier: "account.logins").firstMatch
        app.scrollTo(logins)
        XCTAssertTrue(logins.exists, "no sign-in methods in Account")
        XCTAssertFalse(app.switches["account.readReceipts"].exists, "read receipts switch is still shown")
        XCTAssertFalse(app.switches["account.messageVia"].exists, "message source switch is still shown")
        captureScreen("settings-account")
        // The footer names the build: "deco.chat <version> (<build>)".
        let version = app.staticTexts["account.version"]
        app.scrollTo(version)
        XCTAssertNotNil(version.label.range(of: #"^deco\.chat [0-9.]+ \([0-9.]+\)$"#, options: .regularExpression),
                        "no version footer: \(version.label)")
        captureScreen("settings-version")
    }

    /// profile.agent-card: a tap on an agent's face opens its own card, by its full form, with "de @dono" that opens
    /// its person's card.
    func testTappingAnAgentFaceOpensTheAgentCard() {
        let app = openSampleRoom()
        app.buttons["room.avatar.3"].tap()
        let card = app.descendants(matching: .any)["profile.agentCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "no agent card")
        XCTAssertTrue(app.staticTexts["@gui-claude-2"].waitForExistence(timeout: 5), "card has no full form")
        captureScreen("agent-card")
        app.buttons["profile.agentOwner"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["account.profile"].waitForExistence(timeout: 5), "owner opens no person card")
    }

    /// profile.person-card: a tap on someone's face opens their card.
    func testTappingAFaceOpensThePersonCard() {
        let app = openSampleRoom()
        app.buttons["room.avatar.4"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["account.profile"].waitForExistence(timeout: 5), "no person card")
        XCTAssertTrue(app.staticTexts["@rafael"].waitForExistence(timeout: 5), "card has no handle")
        captureScreen("person-card")
        // profile.page: 30 days of tokens and the limits, further down the sheet.
        app.descendants(matching: .any)["account.profile"].swipeUp()
        XCTAssertTrue(app.descendants(matching: .any)["account.usage"].waitForExistence(timeout: 3), "no 30-day chart")
        XCTAssertTrue(app.descendants(matching: .any)["account.limits"].waitForExistence(timeout: 3), "no limits")
        captureScreen("profile-usage")
    }

    /// system.i18n: with the app in English, the interface is English.
    func testEnglishInterface() {
        let app = XCUIApplication()
        app.launchEnvironment["DECO_ACCESS_TOKEN"] = "test-token"
        app.launchEnvironment["DECO_SAMPLE_DATA"] = "1"
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-home.tab", "rooms"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Rooms"].waitForExistence(timeout: 10), "home title not in English")
        XCTAssertTrue(app.buttons["home.chip.unread"].label.hasPrefix("Unread"), "chip not in English")
    }

    // MARK: Epic 2 — Home, inbox, navigation, DMs

    /// home.chat-list + dms.list: who wrote last and what; a DM by the person's name with presence.
    func testListShowsPreviewsAndDMs() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.staticTexts["home.preview.5eb8262ac56f"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts["home.preview.5eb8262ac56f"].label, "Rafael: faz mais simétrico aí")
        // An agent at work here: the line says so instead of the last message (web ChatList).
        XCTAssertEqual(app.staticTexts["home.preview.e557920a4fe6"].label, "Claude está trabalhando…")
        XCTAssertTrue(app.staticTexts["home.busy.e557920a4fe6"].exists, "no agent-working mark")
        XCTAssertEqual(app.staticTexts["home.waits.5eb8262ac56f"].label, "1 conversa não lida pra você")
        // One count for every tab (decocms/chat#1503): the sample's one thread unread for you is on Pra você (a chip of
        // Salas now) and on Inbox (the sum); Salas and DMs have no unread main. Você is your face, with no number.
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(tabBadge(bar.buttons["Inbox"], is: 1), "Inbox isn't the tabs summed: \(bar.buttons["Inbox"].label)")
        let forYou = app.buttons["home.chip.waiting"]
        XCTAssertTrue(forYou.label.contains("1"), "Pra você doesn't count its thread: \(forYou.label)")
        XCTAssertFalse(tabBadge(bar.buttons["Você"], is: 1), "Você has a number: \(bar.buttons["Você"].label)")
        // Conversas is your rooms (web #1489): the DMs are the DMs tab.
        XCTAssertFalse(app.buttons["home.row.dm0123456789abcdef0123"].exists, "a DM in Conversas")
        captureScreen("home")
        app.tabBars.buttons["DMs"].tap()
        XCTAssertTrue(app.staticTexts["home.preview.dm0123456789abcdef0123"].waitForExistence(timeout: 5), "no DM in DMs")
        XCTAssertEqual(app.staticTexts["home.preview.dm0123456789abcdef0123"].label, "bora amanhã?", "a DM repeats the name")
        XCTAssertTrue(app.staticTexts["Rafael Valls"].exists, "DM not titled by the person")
        XCTAssertTrue(app.descendants(matching: .any)["home.offline.dm0123456789abcdef0123"].exists, "no presence dot")
        XCTAssertFalse(app.buttons["home.row.5eb8262ac56f"].exists, "a room in DMs")
        captureScreen("home-dms")
    }

    /// dms.requests: Aceitar/Recusar on a request; yours show esperando resposta.
    func testMessageRequests() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.buttons["home.accept.ana@cliente.com"].waitForExistence(timeout: 10), "no Aceitar")
        XCTAssertTrue(app.buttons["home.decline.ana@cliente.com"].exists, "no Recusar")
        let sent = app.descendants(matching: .any)["home.sent.joao@parceiro.com"]
        app.scrollTo(sent)
        XCTAssertTrue(sent.label.contains("esperando resposta"))
    }

    /// dms.new-message: someone from your rooms opens the DM; an unknown email goes as a request.
    func testNewMessage() {
        let app = launch(accessToken: "test-token")
        app.buttons["home.plus"].tap()
        app.buttons["home.newMessage"].tap()
        let search = app.textFields["home.newMessageSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("x@fora.com")
        app.buttons["home.writeTo"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["home.requestSent"].waitForExistence(timeout: 5), "no Pedido enviado")
        search.tap()
        search.clearAndType("")
        app.buttons["home.person.rafael@deco.cx"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.timeline"].waitForExistence(timeout: 10), "DM didn't open")
    }

    /// "Novo comunicado" (web NewMessage's `data-new-broadcast`): the floating + opens the composer, a person from your
    /// rooms joins the draft as a chip, and "Escrever" waits for the server's list.
    func testNewBroadcast() {
        let app = launch(accessToken: "test-token")
        app.buttons["home.plus"].tap()
        app.buttons["home.newBroadcast"].tap()
        let search = app.textFields["home.broadcast.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), "no composer")
        XCTAssertTrue(app.staticTexts["home.broadcast.count"].exists, "no Quem recebe")
        XCTAssertFalse(app.buttons["home.broadcast.next"].isEnabled, "Escrever with nobody picked")
        search.tap()
        search.typeText("rafael")
        app.buttons["home.broadcast.add.rafael@deco.cx"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["home.broadcast.chips"].waitForExistence(timeout: 5), "no chip")
    }

    /// dms.group: "+" adds people as chips; with one the button waits with a hint; with two
    /// "Criar grupo com 2 pessoas" makes the group and opens it with a DM's bar.
    func testNewGroupFromNewMessage() {
        let app = launch(accessToken: "test-token")
        app.buttons["home.plus"].tap()
        app.buttons["home.newMessage"].tap()
        let addRafael = app.buttons["home.addToGroup.rafael@deco.cx"]
        XCTAssertTrue(addRafael.waitForExistence(timeout: 5), "no + on a person's row")
        XCTAssertFalse(app.buttons["home.createGroup"].exists, "Criar grupo before anyone is picked")
        addRafael.tap()
        XCTAssertTrue(app.buttons["home.groupChip.rafael@deco.cx"].waitForExistence(timeout: 5), "no chip for the person added")
        XCTAssertFalse(app.descendants(matching: .any)["room.timeline"].exists, "the + opened the DM")
        let create = app.buttons["home.createGroup"]
        XCTAssertFalse(create.isEnabled, "a group of one")
        XCTAssertTrue(app.staticTexts["home.groupHint"].exists, "no hint to add one more")
        app.buttons["home.addToGroup.valls@deco.cx"].tap()
        XCTAssertTrue(create.isEnabled)
        XCTAssertTrue(create.label.contains("2"), "the button doesn't count the people: \(create.label)")
        XCTAssertFalse(app.staticTexts["home.groupHint"].exists)
        captureScreen("new-group")
        create.tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.timeline"].waitForExistence(timeout: 10), "group didn't open")
        XCTAssertTrue(app.descendants(matching: .any)["room.groupFace"].waitForExistence(timeout: 5), "no group face in the bar")
        captureScreen("group-room")
        // A DM's bar (web RoomHeader): search and ⋮ in the bar itself, not folded by iOS into its overflow
        // ("TopOverflowBarButtonItem"); no Doc and no Equipe.
        XCTAssertTrue(app.navigationBars.buttons["pane.open.search"].waitForExistence(timeout: 5), "no search in the group's bar")
        XCTAssertFalse(app.buttons["TopOverflowBarButtonItem"].exists, "iOS folded the group's bar into its overflow")
        XCTAssertFalse(app.buttons["pane.open.doc"].exists, "a group shows Doc")
        XCTAssertFalse(app.navigationBars.buttons["pane.open.people"].exists, "a group shows Equipe in the bar")
        // Who's in it (and inviting one more) is under ⋮.
        app.buttons["pane.more"].tap()
        XCTAssertTrue(app.buttons["pane.open.people"].waitForExistence(timeout: 5), "no Pessoas under ⋮ in a group")
    }

    /// inbox.send-to-top: a DM you send in goes to the top of the read DMs at once (web personal.ts `sent`), before
    /// /api/me has it. Bia's DM is the oldest of the samples; after a send it is above Rafael's.
    func testSendingMovesTheConversationToTheTop() {
        let pre = XCUIApplication()
        pre.launchArguments += ["-home.tab", "dms"]
        let app = launch(pre, accessToken: "test-token")
        let bia = app.buttons["home.row.dmbia0000000000000000"], rafael = app.buttons["home.row.dm0123456789abcdef0123"]
        XCTAssertTrue(rafael.waitForExistence(timeout: 10), "no Rafael DM")
        app.scrollTo(bia)
        XCTAssertGreaterThan(bia.frame.minY, rafael.frame.minY, "Bia's DM is not below Rafael's before the send")
        bia.tap()
        let composer = app.textFields["room.composer"]
        XCTAssertTrue(composer.waitForExistence(timeout: 10), "no composer in Bia's DM")
        composer.tap()
        composer.typeText("chegou? ")
        app.buttons["room.send"].tap()
        app.goBack()
        XCTAssertTrue(bia.waitForExistence(timeout: 5), "back didn't go home")
        XCTAssertLessThan(bia.frame.minY, rafael.frame.minY, "the DM you sent in did not go to the top")
    }

    /// dms.group: the group sits in the DMs tab with the DMs, with its group face and author in the
    /// last line, no presence dot, and never in Conversas or on the rail of your rooms.
    func testGroupIsListedWithTheDMs() {
        let app = launch(accessToken: "test-token")
        let face = app.descendants(matching: .any)["home.groupFace.grp0123456789"]
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["home.row.grp0123456789"].exists, "a group in Conversas")
        app.tabBars.buttons["DMs"].tap()
        XCTAssertTrue(app.buttons["home.row.grp0123456789"].waitForExistence(timeout: 5), "no group in DMs")
        app.scrollTo(face)
        XCTAssertTrue(face.exists, "no group face in DMs")
        XCTAssertEqual(app.staticTexts["home.preview.grp0123456789"].label, "Valls: fechado, sexta então")
        XCTAssertFalse(app.descendants(matching: .any)["home.offline.grp0123456789"].exists, "a group has a presence dot")
        XCTAssertFalse(app.descendants(matching: .any)["home.online.grp0123456789"].exists, "a group has a presence dot")
        captureScreen("group-dms")
        XCTAssertFalse(app.buttons["home.order"].exists, "DMs has an order of its own: no Minha ordem")
        app.tabBars.buttons["Salas"].tap()
        app.buttons["home.order"].tap()  // Minha ordem: the rail of your rooms, no DMs or groups
        XCTAssertTrue(app.buttons["home.folder.fclients0001"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["home.row.grp0123456789"].exists, "a group on the rail")
    }

    /// home.new-room: one sentence makes the room and opens it.
    func testNewRoom() {
        let app = launch(accessToken: "test-token")
        app.buttons["home.plus"].tap()
        app.buttons["home.newRoom"].tap()
        let text = app.textViews["home.newRoomText"].exists ? app.textViews["home.newRoomText"] : app.textFields["home.newRoomText"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap()
        text.typeText("lançar o app com a ana@x.com")
        app.buttons["home.newRoomCreate"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.timeline"].waitForExistence(timeout: 10), "room didn't open")
    }

    /// home.ask-router is gone (as on the web): the home has no "O que vamos resolver?" composer.
    func testHomeHasNoAskRouter() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.buttons["home.row.f94aedb83899"].waitForExistence(timeout: 10), "home didn't load")
        XCTAssertFalse(app.descendants(matching: .any)["home.ask"].exists, "the ask field is still on the home")
        XCTAssertFalse(app.descendants(matching: .any)["home.askSend"].exists, "the ask button is still on the home")
    }

    /// inbox.threads: Pra você lists the threads that are for you in every room, newest first, with no action on the
    /// dms.broadcasts: the sender's tracking card in the Inbox (Feito, Pendentes, Leram, Responderam, Faltam) and its
    /// "Ver todos" with one row per person, filters and Dispensar with Desfazer.
    func testBroadcastTrackerInInbox() {
        let app = launch(accessToken: "test-token")
        let inbox = app.tabBars.firstMatch.buttons["Inbox"]
        XCTAssertTrue(inbox.waitForExistence(timeout: 10))
        inbox.tap()
        let card = app.descendants(matching: .any)["room.broadcast.track.bsample"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), "no tracking card in the Inbox")
        XCTAssertEqual(app.staticTexts["room.broadcast.track.counts"].label, "1 feito · 2 pendentes")
        XCTAssertTrue(app.buttons["room.broadcast.track.nudge"].exists, "no Lembrar pendentes")
        app.buttons["room.broadcast.track.all"].tap()
        let rafael = app.buttons["room.broadcast.person.rafael@deco.cx"]
        XCTAssertTrue(rafael.waitForExistence(timeout: 5), "Ver todos doesn't list the pending person")
        app.buttons["room.broadcast.dismiss.rafael@deco.cx"].tap()
        XCTAssertTrue(app.buttons["room.broadcast.dismiss.undo"].waitForExistence(timeout: 3), "no Desfazer after Dispensar")
        app.buttons["room.broadcast.filter.done"].tap()
        XCTAssertTrue(app.buttons["room.broadcast.person.ana@deco.cx"].waitForExistence(timeout: 3), "Feitos doesn't list Ana")
        captureScreen("broadcast-tracker")
    }

    /// row; the red number is the thread's, in /api/me's counts; a tap opens the thread and back returns to the list.
    func testInboxListsThreadsForYou() {
        for theme in ["dark", "light"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme]
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            // Pra você is a chip of Salas (the Escada's tab bar), with the threads unread for you as its count.
            let tab = app.buttons["home.chip.waiting"]
            // The count comes with the list: read it once the rooms are there.
            XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 10), "no rooms")
            XCTAssertTrue(tab.label.contains("1"), "the chip doesn't count the threads unread for you: \(tab.label)")
            tab.tap()
            let rows = ["5eb8262ac56f/a5671a52", "5eb8262ac56f/c2c2c2c2", "f94aedb83899/d4d4d4d4", "e557920a4fe6/e5e5e5e5"]
                .map { app.buttons["inbox.item.\($0)"] }
            XCTAssertTrue(rows[0].waitForExistence(timeout: 5), "no thread")
            XCTAssertEqual(rows.map(\.frame.minY), rows.map(\.frame.minY).sorted(), "not the latest first")
            XCTAssertTrue(rows[0].label.contains("Média"), rows[0].label)
            XCTAssertFalse(rows[1].label.contains("Média"), rows[1].label)
            XCTAssertTrue(rows[0].label.contains("deco.chat iOS (Swift) · Rafael Valls: pode revisar o ícone?"), rows[0].label)
            XCTAssertTrue(rows[0].label.contains("1 conversa não lida pra você"), "no red number: \(rows[0].label)")
            XCTAssertTrue(rows[1].label.contains("claude-2: Todas as tarefas feitas"), rows[1].label)
            XCTAssertFalse(rows[1].label.contains("não lida"), "a number on a thread you read")
            XCTAssertTrue(rows[2].label.contains("Você: manda o link"), rows[2].label)
            captureScreen("inbox-\(theme)")
        }
        let app = XCUIApplication()
        app.buttons["inbox.item.5eb8262ac56f/a5671a52"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.message.5"].waitForExistence(timeout: 10), "didn't open the thread")
        // A thread opened from Pra você goes back there (the Escada), not to its room.
        app.buttons["room.backToMain"].tap()
        XCTAssertTrue(app.buttons["inbox.item.5eb8262ac56f/a5671a52"].waitForExistence(timeout: 5), "back doesn't return to the list")
    }

    /// inbox.threads: ten threads at a time, the next ones as you scroll.
    func testInboxLoadsMoreAsYouScroll() {
        let app = XCUIApplication()
        app.launchEnvironment["DECO_SAMPLE_HEAVY"] = "1"
        _ = launch(app, accessToken: "test-token")
        XCTAssertTrue(app.buttons["home.chip.waiting"].waitForExistence(timeout: 10))
        app.buttons["home.chip.waiting"].tap()
        XCTAssertTrue(app.buttons["inbox.item.5eb8262ac56f/a5671a52"].waitForExistence(timeout: 5))
        let last = app.buttons["inbox.item.f94aedb83899/fill25"]
        for _ in 0 ..< 10 where !last.exists { app.swipeUp() }
        XCTAssertTrue(last.exists, "the next pages never loaded")
        XCTAssertFalse(app.descendants(matching: .any)["inbox.more"].exists, "still loading at the end")
    }

    /// The Inbox (decocms/chat #1254, #1267, #1270, #1274): the tab bar starts with Inbox, which opens your own room over
    /// the bar (as any room) and leaves the tab you were on picked; the room has its doc ("Hoje") at hand and no Pessoas;
    /// "Seus agents" has each agent's logo and switch, "Ligar como @nome", and Uso e ritmo with a quiet pace that is red
    /// only when the week runs out first. Back returns to the tab you were on, which the app keeps (`home.tab`).
    func testInboxRoomAndSeusAgents() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme, "-home.tab", "dms"]
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            let bar = app.tabBars.firstMatch
            let inbox = bar.buttons["Inbox"]
            XCTAssertTrue(inbox.waitForExistence(timeout: 10), "no Inbox on the tab bar")
            XCTAssertEqual(bar.buttons.element(boundBy: 0).label, "Inbox", "Inbox isn't the first tab")
            XCTAssertTrue(bar.buttons["DMs"].isSelected, "the app didn't come back to the tab it was on")
            XCTAssertTrue(app.buttons["home.row.dm0123456789abcdef0123"].waitForExistence(timeout: 5), "DMs isn't the DMs")
            captureScreen("smart-threads-\(theme)")

            inbox.tap()
            let doc = app.buttons["pane.open.doc"]
            XCTAssertTrue(doc.waitForExistence(timeout: 10), "the Inbox room didn't open, or has no doc")
            XCTAssertFalse(app.buttons["pane.open.people"].exists, "Pessoas (Equipe) in a room of one")
            XCTAssertFalse(bar.isHittable, "the tab bar shows over the Inbox room")
            // inbox.chat-room (web #1379): the Inbox is the conversation "chat"; chat's notice is an "Aviso oficial"
            // and its summary "só você vê", each with its own header (not one run).
            let title = app.descendants(matching: .any)["room.title"]
            XCTAssertTrue(title.label.hasPrefix("chat"), title.label)
            XCTAssertTrue(title.label.contains("Seu Inbox · resumo só seu"), title.label)
            XCTAssertTrue(app.descendants(matching: .any)["room.chatNotice.1"].waitForExistence(timeout: 5), "no Aviso oficial")
            XCTAssertTrue(app.descendants(matching: .any)["room.chatPrivate.2"].exists, "no só você vê on the summary")
            XCTAssertFalse(app.descendants(matching: .any)["room.chatPrivate.1"].exists, "the notice is marked só você vê")
            // inbox.agent-off-composer: Claude is on in the sample, so the composer talks to it.
            let field = app.textViews["room.composer"].exists ? app.textViews["room.composer"] : app.textFields["room.composer"]
            XCTAssertTrue(field.waitForExistence(timeout: 5), "no composer with an agent on")
            XCTAssertEqual(field.placeholderValue, "Fale com @claude…")
            XCTAssertFalse(app.descendants(matching: .any)["room.agentOff"].exists, "Ligue seu agent with an agent on")
            captureScreen("smart-inbox-\(theme)")

            app.buttons["inboxAgents.open"].tap()
            let claude = app.switches["inboxAgents.toggle.a_claude"]
            XCTAssertTrue(claude.waitForExistence(timeout: 5), "no switch for your agent")
            XCTAssertEqual(claude.value as? String, "1", "Claude is on in the sample")
            XCTAssertEqual(app.switches["inboxAgents.toggle.a_codex"].value as? String, "0", "Codex is off in the sample")
            XCTAssertTrue(app.staticTexts["Desligado nesta sala não gasta plano."].exists, "no hint on the plan")
            let ligar = app.buttons["inboxAgents.ligar.claude-2"]
            XCTAssertTrue(ligar.exists, "no Ligar como for the Mac mini's Claude")
            XCTAssertTrue(ligar.label.contains("Ligar como @claude-2"), ligar.label)
            captureScreen("smart-agents-\(theme)")
            app.buttons["Uso e ritmo"].tap()
            let ok = app.staticTexts["inboxAgents.pace.m1:claude"], out = app.staticTexts["inboxAgents.pace.m1:codex"]
            XCTAssertTrue(ok.waitForExistence(timeout: 5), "no usage line")
            XCTAssertTrue(ok.label.hasPrefix("no ritmo atual, sobra"), ok.label)
            XCTAssertTrue(out.label.hasPrefix("no ritmo atual, acaba"), out.label)
            captureScreen("smart-usage-\(theme)")
            app.buttons["inboxAgents.close"].tap()

            app.goBack()
            XCTAssertTrue(bar.buttons["DMs"].waitForExistence(timeout: 5), "back didn't return to the tab bar")
            XCTAssertTrue(bar.buttons["DMs"].isSelected, "Inbox took the tab you were on")
            bar.buttons["Salas"].tap()
            XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 5), "Conversas isn't the rooms")
            app.terminate()
        }
    }

    /// Você's "Seus agents" (the old header's ⋯, web #1484) opens your Inbox's agents without leaving the tab.
    func testSeusAgentsFromYou() {
        let app = launch(accessToken: "test-token")
        app.openYou()
        let agents = app.buttons["home.agents"]
        XCTAssertTrue(agents.waitForExistence(timeout: 5), "no Seus agents on Você")
        agents.tap()
        XCTAssertTrue(app.switches["inboxAgents.toggle.a_claude"].waitForExistence(timeout: 5), "Seus agents didn't open")
        app.buttons["inboxAgents.close"].tap()
        XCTAssertTrue(agents.waitForExistence(timeout: 5), "not back on Você")
    }

    /// chat.call-lines, room-shell.skeleton, ds.*: what the look is made of, in light and dark (the captures are for the eye).
    func testLookInLightAndDark() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme]
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 10))
            captureScreen("look-home-\(theme)")
            _ = launch(app, accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f", pinTheme: false)
            XCTAssertTrue(app.descendants(matching: .any)["room.message.3"].waitForExistence(timeout: 10))
            captureScreen("look-room-\(theme)")
            _ = launch(app, accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=d3d3d3d3", pinTheme: false)
            let ended = app.staticTexts["interactive.call.-1"]
            XCTAssertTrue(ended.waitForExistence(timeout: 10), "no call line")
            XCTAssertTrue(ended.label.hasPrefix("Rafael iniciou uma call. · Call de 12 min "), ended.label)
            XCTAssertEqual(ended.frame.minX, 72, accuracy: 1, "the call line isn't beside its phone")
            captureScreen("look-call-ended-\(theme)")
            app.scrollTo(app.staticTexts["interactive.call.-7"])
            XCTAssertTrue(app.staticTexts["interactive.call.-7"].label.hasPrefix("Você perdeu uma call de Rafael. "), "missed call")
            XCTAssertTrue(app.staticTexts["interactive.call.-6"].label.hasPrefix("Você iniciou uma call. "), "your call")
            app.swipeDown()
            captureScreen("look-call-\(theme)")
            app.launchEnvironment["DECO_SAMPLE_SLOW"] = "2"
            app.launchEnvironment["DECO_OPEN_URL"] = nil
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            app.buttons["home.row.5eb8262ac56f"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["room.skeleton"].waitForExistence(timeout: 5), "no skeleton")
            captureScreen("look-skeleton-\(theme)")
            app.terminate()
        }
    }

    /// The Escada (Gui, 27/12): the home's tab bar is Inbox · Salas · DMs · Você, with Pra você a chip of Salas; inside
    /// a room and a thread the bar is `[‹ where you came from] [views of this place] [Mais]`. A room opens on Threads:
    /// ‹ Salas · Threads · Chat · Doc · Mais. A thread: ‹ <room> · Chat · Doc · Tarefas · Mais. ‹ goes up one level, a
    /// thread opened from Pra você back to Pra você. Mais holds the link, the call and Apps, Arquivos, Equipe, Lembretes.
    func testEscadaBar() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme]
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            let tabs = app.tabBars.firstMatch
            XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 10), "no rooms")
            let labels = tabs.buttons.allElementsBoundByIndex.map(\.label)
            XCTAssertEqual(labels.count, 4, "the tab bar isn't four places: \(labels)")
            for (label, name) in zip(labels, ["Inbox", "Salas", "DMs", "Você"]) {
                XCTAssertTrue(label.hasPrefix(name), "tabs aren't Inbox · Salas · DMs · Você: \(labels)")
            }
            XCTAssertTrue(tabBadge(tabs.buttons["Inbox"], is: 1), "Inbox lost its count: \(tabs.buttons["Inbox"].label)")
            XCTAssertTrue(tabs.buttons["Salas"].isSelected, "Salas isn't the open tab")
            captureScreen("escada-home-\(theme)")

            // A room opens on its Threads, the list before the chat.
            app.buttons["home.row.5eb8262ac56f"].tap()
            let bar = app.descendants(matching: .any)["threadBar"]
            XCTAssertTrue(app.otherElements["room.threadsPanel"].waitForExistence(timeout: 10), "the room didn't open on Threads")
            let roomOrder = ["threadBar.back", "threadBar.threads", "threadBar.chat", "pane.open.doc", "threadBar.more"]
                .map { bar.buttons[$0].firstMatch }
            XCTAssertTrue(roomOrder[0].waitForExistence(timeout: 5), "no back slot")
            for (a, b) in zip(roomOrder, roomOrder.dropFirst()) {
                XCTAssertLessThan(a.frame.midX, b.frame.midX, "the room's bar isn't ‹ · Threads · Chat · Doc · Mais")
            }
            XCTAssertEqual(roomOrder[0].label, "Voltar para Salas")
            XCTAssertTrue(roomOrder[1].isSelected, "Threads isn't open")
            XCTAssertFalse(bar.buttons["threadBar.tasks"].exists, "Tarefas in a room's bar")
            captureScreen("escada-room-threads-\(theme)")
            roomOrder[2].tap()
            XCTAssertTrue(app.descendants(matching: .any)["room.message.3"].waitForExistence(timeout: 5), "Chat isn't the room's chat")
            XCTAssertTrue(roomOrder[2].isSelected, "Chat isn't open")
            captureScreen("escada-room-chat-\(theme)")
            roomOrder[4].tap()
            for id in ["threadBar.link", "threadBar.call", "pane.open.apps", "pane.open.files", "pane.open.people", "pane.open.reminders"] {
                XCTAssertTrue(app.buttons[id].firstMatch.waitForExistence(timeout: 3), "\(id) isn't in Mais")
            }
            captureScreen("escada-more-\(theme)")
            app.buttons["pane.open.apps"].firstMatch.tap()
            XCTAssertTrue(app.descendants(matching: .any)["pane.view.apps"].waitForExistence(timeout: 5), "Mais › Apps opened nothing")
            bar.buttons["threadBar.chat"].firstMatch.tap()

            // Down to a thread, from the room's list: ‹ names the room.
            roomOrder[1].tap()
            app.showAllThreads()
            app.buttons["room.thread.a5671a52"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["room.message.5"].waitForExistence(timeout: 5), "the thread didn't open")
            let threadOrder = ["threadBar.back", "threadBar.chat", "pane.open.doc", "threadBar.tasks", "threadBar.more"]
                .map { bar.buttons[$0].firstMatch }
            XCTAssertTrue(threadOrder[3].waitForExistence(timeout: 5), "no Tarefas in the thread's bar")
            for (a, b) in zip(threadOrder, threadOrder.dropFirst()) {
                XCTAssertLessThan(a.frame.midX, b.frame.midX, "the thread's bar isn't ‹ · Chat · Doc · Tarefas · Mais")
            }
            XCTAssertFalse(bar.buttons["threadBar.threads"].exists, "Threads in a thread's bar")
            XCTAssertEqual(threadOrder[0].label, "Voltar para deco.chat iOS (Swift)")
            sleep(1)
            captureScreen("escada-thread-from-room-\(theme)")
            threadOrder[3].tap()
            XCTAssertTrue(app.descendants(matching: .any)["pane.view.tasks"].waitForExistence(timeout: 5), "Tarefas opened nothing")
            XCTAssertTrue(bar.buttons["threadBar.tasks"].firstMatch.isSelected, "Tarefas isn't open in its pane")
            bar.buttons["threadBar.chat"].firstMatch.tap()
            // Mais in a thread: Threads first (as the web's), then the link and the call.
            bar.buttons["threadBar.more"].firstMatch.tap()
            XCTAssertTrue(app.buttons["threadBar.threads"].firstMatch.waitForExistence(timeout: 3), "no Threads in a thread's Mais")
            XCTAssertTrue(app.buttons["threadBar.link"].firstMatch.exists, "no Link in a thread's Mais")
            app.buttons["threadBar.threads"].firstMatch.tap()
            XCTAssertTrue(app.otherElements["room.threadsPanel"].waitForExistence(timeout: 5), "Mais › Threads didn't open the list")
            // History: ‹ on that list names the thread it came from and goes back to it.
            XCTAssertEqual(bar.buttons["threadBar.back"].firstMatch.label, "Voltar para Implementar o app iOS")
            bar.buttons["threadBar.back"].firstMatch.tap()
            XCTAssertTrue(bar.buttons["threadBar.tasks"].firstMatch.waitForExistence(timeout: 5), "‹ didn't go back to the thread")
            XCTAssertEqual(bar.buttons["threadBar.back"].firstMatch.label, "Voltar para deco.chat iOS (Swift)")

            // Up: ‹ returns to the room's list, then home.
            bar.buttons["threadBar.back"].firstMatch.tap()
            XCTAssertTrue(app.otherElements["room.threadsPanel"].waitForExistence(timeout: 5), "‹ didn't go up to the room's Threads")
            XCTAssertEqual(bar.buttons["threadBar.back"].firstMatch.label, "Voltar para Salas")
            sleep(1)
            captureScreen("escada-back-up-\(theme)")
            bar.buttons["threadBar.back"].firstMatch.tap()
            XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 5), "‹ didn't go home")

            // Pra você, a chip of Salas now: a thread from there goes back there.
            app.buttons["home.chip.waiting"].tap()
            let item = app.buttons["inbox.item.5eb8262ac56f/a5671a52"]
            XCTAssertTrue(item.waitForExistence(timeout: 5), "Pra você doesn't list the threads for you")
            captureScreen("escada-for-you-\(theme)")
            item.tap()
            let back = bar.buttons["threadBar.back"].firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 10), "no back slot in the thread")
            XCTAssertEqual(back.label, "Voltar para Pra você")
            captureScreen("escada-thread-from-inbox-\(theme)")
            back.tap()
            XCTAssertTrue(item.waitForExistence(timeout: 5), "‹ didn't go back to Pra você")
            app.terminate()
        }
    }

    /// room-shell.top-bar (web RoomHeader, phone layout B): ← "Voltar para os threads da sala" in a thread and "Suas salas"
    /// in the main one; in a room's thread the title says the room over the thread, then only Busca and ⋮ (deco.chat
    /// msg 3279). The foot bar is the Escada's ‹ · Chat · Doc · Tarefas · Mais, Chat open: Doc opens its pane and becomes
    /// open, Chat comes back, Mais › Link copies the thread's link. A room's main has ‹ · Threads · Chat · Doc · Mais:
    /// Chat open, Mais › Link copies the room's link, and the top bar is ← title · Busca · ⋮.
    func testPhoneTopBar() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=a5671a52")
        let back = app.buttons["room.backToMain"]
        XCTAssertTrue(back.waitForExistence(timeout: 10), "no ← in a thread")
        XCTAssertTrue(back.label.hasPrefix("Voltar para os threads da sala"), "← in a thread: \(back.label)")
        let title = app.descendants(matching: .any)["room.title"]
        XCTAssertTrue(title.label.contains("deco.chat iOS"), "no room crumb before the thread's title: \(title.label)")
        for id in ["pane.open.doc", "pane.open.people"] {
            XCTAssertFalse(app.navigationBars.buttons[id].exists, "\(id) in a thread's top bar")
        }
        let search = app.navigationBars.buttons["pane.open.search"], more = app.navigationBars.buttons["pane.more"]
        XCTAssertTrue(search.exists, "no Busca in a thread's top bar")
        XCTAssertTrue(more.exists, "no ⋮ in a thread's top bar")
        XCTAssertLessThan(title.frame.midX, search.frame.midX, "Busca isn't after the title")
        XCTAssertLessThan(search.frame.midX, more.frame.midX, "Busca isn't before ⋮")
        let bar = app.descendants(matching: .any)["threadBar"]
        XCTAssertTrue(bar.exists, "no thread bar")
        // The Escada: ‹ · Chat · Doc · Tarefas · Mais; the link and the call are Mais's.
        let order = ["threadBar.back", "threadBar.chat", "pane.open.doc", "threadBar.tasks", "threadBar.more"]
            .map { bar.buttons[$0].firstMatch }
        for (a, b) in zip(order, order.dropFirst()) {
            XCTAssertLessThan(a.frame.midX, b.frame.midX, "not ‹ · Chat · Doc · Tarefas · Mais")
        }
        XCTAssertFalse(bar.buttons["pane.open.search"].exists, "Busca still in the foot bar")
        XCTAssertFalse(bar.buttons["pane.more"].exists, "⋮ in the foot bar")
        XCTAssertTrue(order[1].isSelected, "Chat isn't open with the conversation")
        captureScreen("topbar-thread")

        // Mais › Link: copies, says so, and Chat stays the open item.
        order[4].tap()
        let threadLink = app.buttons["threadBar.link"].firstMatch
        XCTAssertTrue(threadLink.waitForExistence(timeout: 3), "no Link in Mais")
        XCTAssertEqual(threadLink.label, "Copiar link da thread")
        XCTAssertTrue(app.buttons["threadBar.call"].firstMatch.isEnabled, "Chamada disabled in a room with calls")
        threadLink.tap()
        XCTAssertTrue(app.staticTexts["room.notice"].waitForExistence(timeout: 2), "Link copied nothing")
        XCTAssertTrue(order[1].isSelected, "Chat isn't open after Link")

        let chat = order[1]
        order[2].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pane.view.doc"].waitForExistence(timeout: 5), "Doc opened nothing")
        XCTAssertTrue(app.descendants(matching: .any)["threadBar"].buttons["pane.open.doc"].firstMatch.isSelected,
                      "Doc isn't open in its pane")
        captureScreen("threadbar-doc")
        chat.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Chat didn't go back to the conversation")

        // Busca, on top, opens the search.
        search.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pane.searchField"].waitForExistence(timeout: 5), "Busca opened nothing")
        chat.tap()
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Chat didn't go back from the search")
        back.tap()
        app.showMainChat()
        let home = app.buttons["room.back"]
        XCTAssertTrue(home.waitForExistence(timeout: 5), "no ← in the main thread")
        XCTAssertTrue(home.label.hasPrefix("Suas salas"), "← in the main thread: \(home.label)")
        XCTAssertFalse(back.exists)
        // A room's main (msg 3328): the same foot bar, Chat open, Link the room's; on top only Busca and ⋮.
        let mainBar = app.descendants(matching: .any)["threadBar"]
        XCTAssertTrue(mainBar.waitForExistence(timeout: 5), "no foot bar in a room's main")
        let mainOrder = ["threadBar.back", "threadBar.threads", "threadBar.chat", "pane.open.doc", "threadBar.more"]
            .map { mainBar.buttons[$0].firstMatch }
        for (a, b) in zip(mainOrder, mainOrder.dropFirst()) {
            XCTAssertLessThan(a.frame.midX, b.frame.midX, "the main's bar isn't ‹ · Threads · Chat · Doc · Mais")
        }
        XCTAssertTrue(mainBar.buttons["threadBar.chat"].firstMatch.isSelected, "Chat isn't open in the main")
        mainBar.buttons["threadBar.more"].firstMatch.tap()
        let roomLink = app.buttons["threadBar.link"].firstMatch
        XCTAssertTrue(roomLink.waitForExistence(timeout: 3), "no Link in Mais")
        XCTAssertEqual(roomLink.label, "Copiar link da sala")
        XCTAssertTrue(roomLink.isEnabled, "the main's Link is disabled")
        for id in ["pane.open.doc", "pane.open.people", "room.threads"] {
            XCTAssertFalse(app.navigationBars.buttons[id].exists, "\(id) in a room main's top bar")
        }
        XCTAssertTrue(app.navigationBars.buttons["pane.open.search"].exists, "no Busca in a room main's top bar")
        XCTAssertTrue(app.navigationBars.buttons["pane.more"].exists, "no ⋮ in a room main's top bar")
        captureScreen("topbar-main")
        roomLink.tap()
        XCTAssertTrue(app.staticTexts.matching(identifier: "room.notice").matching(NSPredicate(format: "label == 'Link da sala copiado'"))
            .firstMatch.waitForExistence(timeout: 2), "the main's Link copied nothing")
        home.tap()
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 5), "← didn't go home")
    }

    /// The thread bar's Mais › Chamada starts the call (the Escada moved it from the bar into Mais).
    func testThreadBarCallStartsTheCall() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=a5671a52")
        let mais = app.descendants(matching: .any)["threadBar"].buttons["threadBar.more"].firstMatch
        XCTAssertTrue(mais.waitForExistence(timeout: 10), "no Mais in the thread bar")
        mais.tap()
        let call = app.buttons["threadBar.call"].firstMatch
        XCTAssertTrue(call.waitForExistence(timeout: 3), "no Chamada in Mais")
        call.tap()
        XCTAssertTrue(app.descendants(matching: .any)["call.stage"].waitForExistence(timeout: 5), "Chamada started no call")
    }

    /// room-sidebar.thread-copy-link: inside a thread, the foot bar's Link copies its link (with a "copied" notice;
    /// deco.chat msg 3268) and ⋮ marks it done, with no second "Copiar link da thread"; in the main conversation
    /// neither shows.
    func testThreadMenuCopiesLink() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=a5671a52")
        let more = app.buttons["pane.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        XCTAssertTrue(app.buttons["room.threadDoneMenu"].waitForExistence(timeout: 3), "no Marcar como feita in a thread's ⋮")
        XCTAssertFalse(app.buttons["room.copyThreadLink"].exists, "Copiar link da thread in a thread's ⋮ (it is the bar's Link)")
        app.buttons["room.threadDoneMenu"].firstMatch.tap()
        XCTAssertTrue(app.buttons["room.threadDoneMenu"].waitForNonExistence(timeout: 3), "⋮ stayed open")
        XCTAssertTrue(app.staticTexts["room.notice"].waitForNonExistence(timeout: 6))
        app.descendants(matching: .any)["threadBar"].buttons["threadBar.more"].firstMatch.tap()
        let copy = app.buttons["threadBar.link"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 3), "no Link in Mais")
        copy.tap()
        XCTAssertTrue(app.staticTexts["room.notice"].waitForExistence(timeout: 2), "no copied notice")
        // room-sidebar.thread-copy-link: and 🔗 right after the status.
        XCTAssertTrue(app.staticTexts["room.notice"].waitForNonExistence(timeout: 6))
        let link = app.buttons["room.threadLink"]
        XCTAssertGreaterThan(link.frame.minX, app.buttons["room.status"].frame.maxX - 1, "🔗 isn't after the status")
        captureScreen("thread-link")
        link.tap()
        XCTAssertTrue(app.staticTexts["room.notice"].waitForExistence(timeout: 2), "🔗 copied nothing")
        app.buttons["room.backToMain"].tap()
        XCTAssertFalse(link.exists, "🔗 in the main conversation")
        more.tap()
        XCTAssertTrue(app.buttons["pane.open.files"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["room.copyThreadLink"].exists, "thread link offered in the main conversation")
    }

    /// room-shell.rename-thread + room-sidebar.kill-thread, in light and dark: the open thread's ⋮ starts with
    /// "Renomear thread" and "Deletar thread"; the dialog opens with the title selected and saves only a new one;
    /// "Deletar thread" leaves for main with "Thread deletada · Desfazer", and Desfazer brings it back; a row's long press
    /// offers it only on a thread you may delete, and the thread sheet shows the notice, its button gone after its
    /// window (20 s here, not 5: the CI runner took 4.5 s from the tap to Desfazer; the unit tests hold the 5 s).
    /// "Thread de volta" stays 15 s here, not 3: on the runner the app once answered no query for 5.6 s right after
    /// Desfazer (run 50314896166), and the notice was gone before one could read it.
    func testDeleteAndRenameThread() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchEnvironment["DECO_SAMPLE_UNDO"] = "20"
            app.launchEnvironment["DECO_SAMPLE_NOTICE"] = "15"
            app.launchArguments += ["-prefs.theme", theme]
            _ = launch(app, accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=c2c2c2c2", pinTheme: false)
            let more = app.buttons["pane.more"]
            XCTAssertTrue(more.waitForExistence(timeout: 10))
            more.tap()
            // .firstMatch: iOS 26 may draw a menu twice while it opens; one is enough to read.
            let rename = app.buttons["room.renameThread"].firstMatch, kill = app.buttons["room.killThreadMenu"].firstMatch
            XCTAssertTrue(rename.waitForExistence(timeout: 3), "no Renomear thread in a thread's ⋮")
            XCTAssertTrue(kill.exists, "no Deletar thread in your thread's ⋮")
            XCTAssertEqual(kill.label, "Deletar thread")
            // A thread's ⋮ (deco.chat msg 3325): Apps, Arquivos, Equipe, Lembretes, then Renomear thread, Deletar thread,
            // then the rest. Threads, the link and the call are the foot bar's. Every item at least 44pt tall (msg 3266).
            let order = ["pane.open.apps", "pane.open.files", "pane.open.people", "pane.open.reminders", "room.renameThread",
                         "room.threadReadMenu", "room.killThreadMenu", "room.threadDoneMenu"].map { app.buttons[$0].firstMatch }
            for (a, b) in zip(order, order.dropFirst()) {
                XCTAssertTrue(a.exists && b.exists, "\(a.identifier) or \(b.identifier) missing from a thread's ⋮")
                XCTAssertLessThan(a.frame.minY, b.frame.minY, "\(a.identifier) isn't before \(b.identifier)")
            }
            for item in order { XCTAssertGreaterThanOrEqual(item.frame.height, 44, "\(item.identifier) under 44pt") }
            for id in ["room.copyThreadLink", "call.start", "room.threads", "pane.open.doc"] {
                XCTAssertFalse(app.buttons[id].exists, "\(id) in a thread's ⋮")
            }
            captureScreen("thread-menu-\(theme)")

            rename.tap()
            let alert = app.alerts["Renomear thread"].firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 3), "no rename dialog")
            let field = alert.textFields.firstMatch, save = alert.buttons["Salvar"].firstMatch
            XCTAssertEqual(field.value as? String, "Testes do login", "the field isn't filled with the title")
            XCTAssertFalse(save.isEnabled, "Salvar enabled with nothing to save")
            captureScreen("rename-dialog-\(theme)")
            // The title is selected: typing replaces it.
            field.typeText("Login no iPhone")
            XCTAssertTrue(save.isEnabled, "Salvar disabled with a new title")
            // Salvar in light; the keyboard's return in dark.
            if theme == "light" { save.tap() } else { field.typeText("\n") }
            XCTAssertTrue(alert.waitForNonExistence(timeout: 3), "the dialog didn't close")
            XCTAssertTrue(app.staticTexts["Login no iPhone"].waitForExistence(timeout: 3), "the bar doesn't show the new title")
            XCTAssertFalse(app.staticTexts["Testes do login"].exists, "the old title is still shown")

            more.tap()
            XCTAssertTrue(kill.waitForExistence(timeout: 3))
            kill.tap()
            let notice = app.staticTexts["room.notice"].firstMatch, undo = app.buttons["room.noticeUndo"].firstMatch
            XCTAssertTrue(undo.waitForExistence(timeout: 3), "no Desfazer after Deletar thread")
            XCTAssertEqual(notice.label, "Thread deletada")
            XCTAssertFalse(app.buttons["room.backToMain"].exists, "the deleted thread stayed open")
            captureScreen("thread-deleted-\(theme)")
            undo.tap()
            XCTAssertTrue(app.staticTexts.matching(identifier: "room.notice").matching(NSPredicate(format: "label == 'Thread de volta'"))
                .firstMatch.waitForExistence(timeout: 3), "no Thread de volta")
            XCTAssertFalse(undo.exists, "Desfazer stayed")

            app.buttons["threadBar.threads"].tap()
            app.showAllThreads()
            let row = app.buttons["room.thread.c2c2c2c2"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "Desfazer didn't bring the thread back")
            XCTAssertTrue(row.label.contains("Login no iPhone"), "the list doesn't show the new title: \(row.label)")
            row.press(forDuration: 1.2)
            let killRow = app.buttons["room.killThread.c2c2c2c2"].firstMatch
            XCTAssertTrue(killRow.waitForExistence(timeout: 3), "no Deletar thread in your thread's long press")
            // By id: the room's 🔗 chip has the same label as the menu's item.
            let copyRow = app.buttons["room.threadCopyLink.c2c2c2c2"].firstMatch
            XCTAssertTrue(copyRow.exists, "no Copiar link da thread in the long press")
            XCTAssertGreaterThan(killRow.frame.minY, copyRow.frame.minY, "Deletar thread isn't last")
            captureScreen("row-menu-\(theme)")
            killRow.tap()
            XCTAssertTrue(row.waitForNonExistence(timeout: 2), "the row stayed")
            let sheetUndo = app.buttons["room.threadsNoticeUndo"].firstMatch
            XCTAssertTrue(sheetUndo.waitForExistence(timeout: 3), "the thread sheet doesn't show Thread deletada · Desfazer")
            XCTAssertEqual(app.staticTexts["room.threadsNotice"].firstMatch.label, "Thread deletada")
            captureScreen("row-deleted-\(theme)")
            XCTAssertTrue(sheetUndo.waitForNonExistence(timeout: 25), "Desfazer outlived its window")
            XCTAssertFalse(row.exists, "the thread came back by itself")

            // Rafael's thread: no Deletar thread.
            let rafaels = app.buttons["room.thread.b1b1b1b1"].firstMatch
            XCTAssertTrue(rafaels.waitForExistence(timeout: 3))
            rafaels.press(forDuration: 1.2)
            XCTAssertTrue(app.buttons["room.threadCopyLink.b1b1b1b1"].firstMatch.waitForExistence(timeout: 3), "no menu on Rafael's thread")
            XCTAssertFalse(app.buttons["room.killThread.b1b1b1b1"].exists, "Deletar thread on a thread you can't delete")
            app.terminate()
        }
    }

    /// deco.chat thread 04b8d09e msgs 6263/6266, in light and dark: a thread's menus (a card's and a row's long press, the
    /// open thread's ⋮) have "Renomear thread", which opens the rename dialog on that thread, and one read item, never
    /// disabled: "Marcar como lida" on a thread with something new for you, else "Marcar como não lida", which brings
    /// back its red 1; from the open thread it goes back to the room's list.
    func testThreadMenuRenameAndRead() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme]
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            let room = app.buttons["home.row.5eb8262ac56f"]
            XCTAssertTrue(room.waitForExistence(timeout: 10))
            room.tap()
            app.showMainChat()

            // A card (unread in the samples): Marcar como lida, then Marcar como não lida.
            let card = app.buttons["room.threadCard.a5671a52"]
            XCTAssertTrue(card.waitForExistence(timeout: 10), "no thread card")
            card.press(forDuration: 1.2)
            let cardRead = app.buttons["room.threadCardRead.a5671a52"].firstMatch
            XCTAssertTrue(cardRead.waitForExistence(timeout: 3), "no read item in a card's long press")
            XCTAssertEqual(cardRead.label, "Marcar como lida")
            XCTAssertTrue(app.buttons["room.threadCardRename.a5671a52"].firstMatch.exists, "no Renomear thread in a card's long press")
            XCTAssertTrue(cardRead.isEnabled)
            captureScreen("card-menu-\(theme)")
            cardRead.tap()
            card.press(forDuration: 1.2)
            XCTAssertTrue(cardRead.waitForExistence(timeout: 3))
            XCTAssertEqual(cardRead.label, "Marcar como não lida", "a read card still offers Marcar como lida")
            cardRead.tap()

            app.buttons["threadBar.threads"].tap()
            // The panel opens on Pra você (#250); the rows below include a read one, so Todas.
            app.showAllThreads()
            // The card's Marcar como não lida: its row has the red 1 again.
            XCTAssertTrue(app.staticTexts["room.threadWaits.a5671a52"].waitForExistence(timeout: 5), "Marcar como não lida left it read")

            // A row with something new: Marcar como lida takes its number; then Marcar como não lida brings a 1 back.
            let row = app.buttons["room.thread.b1b1b1b1"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.press(forDuration: 1.2)
            let read = app.buttons["room.threadRead.b1b1b1b1"].firstMatch
            XCTAssertTrue(read.waitForExistence(timeout: 3), "no read item in a row's long press")
            XCTAssertEqual(read.label, "Marcar como lida")
            let rename = app.buttons["room.threadRename.b1b1b1b1"].firstMatch
            XCTAssertTrue(rename.exists, "no Renomear thread in a row's long press")
            XCTAssertLessThan(rename.frame.minY, read.frame.minY, "Renomear thread isn't before the read item")
            captureScreen("row-menu-unread-\(theme)")
            read.tap()
            row.press(forDuration: 1.2)
            XCTAssertTrue(read.waitForExistence(timeout: 3))
            XCTAssertEqual(read.label, "Marcar como não lida", "a read row still offers Marcar como lida")
            captureScreen("row-menu-read-\(theme)")
            read.tap()
            XCTAssertTrue(app.staticTexts["room.threadWaits.b1b1b1b1"].waitForExistence(timeout: 3), "no red 1 after Marcar como não lida")

            // A row's Renomear thread: the ⋮'s dialog, on that thread (not the open one), saving only a new title.
            let mine = app.buttons["room.thread.c2c2c2c2"].firstMatch
            XCTAssertTrue(mine.waitForExistence(timeout: 3))
            mine.press(forDuration: 1.2)
            let renameMine = app.buttons["room.threadRename.c2c2c2c2"].firstMatch
            XCTAssertTrue(renameMine.waitForExistence(timeout: 3))
            renameMine.tap()
            let alert = app.alerts["Renomear thread"].firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 3), "a row's Renomear thread opened no dialog")
            let field = alert.textFields.firstMatch, save = alert.buttons["Salvar"].firstMatch
            XCTAssertEqual(field.value as? String, "Testes do login", "the field isn't filled with the row's title")
            XCTAssertFalse(save.isEnabled, "Salvar enabled with nothing to save")
            field.typeText("Login no iPhone")
            save.tap()
            XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
            let renamed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Login no iPhone'"), object: mine)
            XCTAssertEqual(XCTWaiter().wait(for: [renamed], timeout: 3), .completed, "the row doesn't show the new title: \(mine.label)")

            // The open thread's ⋮: Marcar como não lida goes back to the list, its row with a red 1.
            mine.tap()
            let more = app.buttons["pane.more"]
            XCTAssertTrue(more.waitForExistence(timeout: 5))
            more.tap()
            let menuRead = app.buttons["room.threadReadMenu"].firstMatch
            XCTAssertTrue(menuRead.waitForExistence(timeout: 3), "no read item in the thread's ⋮")
            XCTAssertEqual(menuRead.label, "Marcar como não lida")
            captureScreen("thread-more-read-\(theme)")
            menuRead.tap()
            // It leaves the thread, for the room's list or its main (as ←); the list then shows its red 1.
            XCTAssertTrue(more.waitForExistence(timeout: 5))
            let threadsTab = app.buttons["threadBar.threads"].firstMatch
            if threadsTab.waitForExistence(timeout: 3), !app.staticTexts["room.threadWaits.c2c2c2c2"].exists { threadsTab.tap() }
            app.showAllThreads()
            XCTAssertTrue(app.staticTexts["room.threadWaits.c2c2c2c2"].waitForExistence(timeout: 3), "the thread stayed read")
            app.terminate()
        }
    }

    /// deco.chat thread 04b8d09e msg 6983: the same menus in a DM. Its row's long press has the read item (a read DM:
    /// "Marcar como não lida"); a thread card under a message has "Renomear thread" and the read item; the open thread's
    /// ⋮ too, and its "Marcar como não lida" goes back to the DM's chat. A DM has no threads list.
    func testDMThreadMenus() {
        let pre = XCUIApplication()
        pre.launchArguments += ["-home.tab", "dms"]
        let app = launch(pre, accessToken: "test-token")
        let row = app.buttons["home.row.dm0123456789abcdef0123"]
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no Rafael DM")
        row.press(forDuration: 1.2)
        let unread = app.buttons["home.markUnread"].firstMatch
        XCTAssertTrue(unread.waitForExistence(timeout: 3), "no Marcar como não lida on a read DM")
        XCTAssertEqual(unread.label, "Marcar como não lida")
        captureScreen("dm-row-menu")
        unread.tap()
        XCTAssertTrue(app.descendants(matching: .any)["home.waits.dm0123456789abcdef0123"].waitForExistence(timeout: 3),
                      "Marcar como não lida left the DM read")
        row.press(forDuration: 1.2)
        let read = app.buttons["home.markRead"].firstMatch
        XCTAssertTrue(read.waitForExistence(timeout: 3), "no Marcar como lida on an unread DM")
        XCTAssertEqual(read.label, "Marcar como lida")
        read.tap()

        row.tap()
        let card = app.buttons["room.threadCard.a5671a52"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), "no thread card in the DM")
        card.press(forDuration: 1.2)
        let cardRead = app.buttons["room.threadCardRead.a5671a52"].firstMatch
        XCTAssertTrue(cardRead.waitForExistence(timeout: 3), "no read item in a DM card's long press")
        XCTAssertEqual(cardRead.label, "Marcar como lida")
        let cardRename = app.buttons["room.threadCardRename.a5671a52"].firstMatch
        XCTAssertTrue(cardRename.exists, "no Renomear thread in a DM card's long press")
        captureScreen("dm-card-menu")
        cardRename.tap()
        let alert = app.alerts["Renomear thread"].firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 3), "a DM card's Renomear thread opened no dialog")
        alert.buttons["Cancelar"].firstMatch.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))

        card.tap()
        let more = app.buttons["pane.more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        XCTAssertTrue(app.buttons["room.renameThread"].firstMatch.waitForExistence(timeout: 3), "no Renomear thread in a DM thread's ⋮")
        let menuRead = app.buttons["room.threadReadMenu"].firstMatch
        XCTAssertTrue(menuRead.exists, "no read item in a DM thread's ⋮")
        XCTAssertEqual(menuRead.label, "Marcar como não lida")
        captureScreen("dm-thread-more")
        menuRead.tap()
        // Back on the DM's chat, the card's thread unread again.
        XCTAssertTrue(card.waitForExistence(timeout: 5), "Marcar como não lida didn't go back to the DM's chat")
        card.press(forDuration: 1.2)
        XCTAssertTrue(cardRead.waitForExistence(timeout: 3))
        XCTAssertEqual(cardRead.label, "Marcar como lida", "the DM's thread stayed read")
    }

    /// navigation.room-menu + inbox.mark-read + leave-archive.
    func testRoomMenu() {
        let app = launch(accessToken: "test-token")
        let row = app.buttons["home.row.5eb8262ac56f"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.press(forDuration: 1.2)
        XCTAssertFalse(app.buttons["home.markUnread"].exists, "Marcar como não lida on an unread room")
        app.buttons["home.markRead"].tap()
        XCTAssertFalse(app.staticTexts["home.unread.5eb8262ac56f"].waitForExistence(timeout: 2), "still unread")
        XCTAssertFalse(app.descendants(matching: .any)["home.waits.5eb8262ac56f"].exists, "a red number on a read room")
        // A read room's menu has "Marcar como não lida" in its place, never a disabled item (deco.chat 04b8d09e msg 6266).
        row.press(forDuration: 1.2)
        let unread = app.buttons["home.markUnread"].firstMatch
        XCTAssertTrue(unread.waitForExistence(timeout: 3), "no Marcar como não lida on a read room")
        XCTAssertEqual(unread.label, "Marcar como não lida")
        XCTAssertFalse(app.buttons["home.markRead"].exists, "Marcar como lida on a read room")
        unread.tap()
        XCTAssertTrue(app.descendants(matching: .any)["home.waits.5eb8262ac56f"].waitForExistence(timeout: 3),
                      "Marcar como não lida left the room read")
        row.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["home.markRead"].firstMatch.waitForExistence(timeout: 3), "the unread room has no Marcar como lida")
        app.buttons["home.markRead"].firstMatch.tap()

        row.press(forDuration: 1.2)
        app.buttons["home.archive"].tap()
        // leave-archive: "Arquivar" asks first; a room (not a DM or a group) is archived for everyone (web
        // shared/roomArchive.ts), so the button says "Arquivar sala".
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].exists, "archived before the confirmation")
        app.buttons["home.confirmArchive"].firstMatch.tap()
        XCTAssertFalse(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 2), "archived room still listed")

        app.scrollTo(app.buttons["home.row.e557920a4fe6"])
        app.buttons["home.row.e557920a4fe6"].press(forDuration: 1.2)
        app.buttons["home.leave"].tap()
        app.buttons["home.confirmLeave"].firstMatch.tap()
        XCTAssertFalse(app.buttons["home.row.e557920a4fe6"].waitForExistence(timeout: 2), "left room still listed")
    }

    /// navigation.room-menu, navigation.folders, room-sidebar.thread-menu: the long-press menus of a room, a folder and
    /// a thread, and the home's + menu, work while the home or the room changes under them.
    func testListMenusWorkWhileTheyChange() {
        let app = XCUIApplication()
        app.launchEnvironment["DECO_SAMPLE_BUSY"] = "0.5"
        _ = launch(app, accessToken: "test-token")
        XCTAssertTrue(app.buttons["home.order"].waitForExistence(timeout: 10))
        app.buttons["home.order"].tap()
        let line = app.staticTexts["home.preview.5eb8262ac56f"]
        func hold(_ menu: XCUIElement, by press: TimeInterval, _ item: XCUIElement, what: String) {
            XCTAssertTrue(menu.waitForExistence(timeout: 5), "no \(what)")
            menu.press(forDuration: press)
            XCTAssertTrue(item.waitForExistence(timeout: 3), "no menu on \(what)")
            // UIKit can expose the action while its menu is still moving into place.
            let hittable = NSPredicate { element, _ in
                guard let button = element as? XCUIElement else { return false }
                return button.exists && !button.frame.isEmpty && button.isHittable
            }
            let ready = expectation(for: hittable, evaluatedWith: item)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed, "menu action unreachable on \(what)")
            // Held for longer than the list stays still.
            item.press(forDuration: 0.7)
            XCTAssertTrue(item.waitForNonExistence(timeout: 3), "\(what): the touch was dropped")
        }
        let before = line.label
        hold(app.buttons["home.row.5eb8262ac56f"], by: 1.2, app.buttons["Copiar link"], what: "the room")
        XCTAssertNotEqual(line.label, before, "the home sat still")
        hold(app.buttons["home.folder.fclients0001"], by: 1.2, app.buttons["home.folder.settings"], what: "the folder")
        app.terminate()

        for (menu, item) in [("home.plus", "home.newRoom")] {
            _ = launch(app, accessToken: "test-token")
            hold(app.buttons.matching(identifier: menu).firstMatch, by: 0.1, app.buttons.matching(identifier: item).firstMatch, what: menu)
            app.terminate()
        }

        _ = launch(app, accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f")
        XCTAssertTrue(app.buttons["threadBar.threads"].waitForExistence(timeout: 10))
        app.buttons["threadBar.threads"].tap()
        app.showAllThreads()
        // By id: the room's 🔗 chip has the same label, and on the CI runner the label found the chip, not the menu's item.
        hold(app.buttons["room.thread.b1b1b1b1"], by: 1.2, app.buttons["room.threadCopyLink.b1b1b1b1"], what: "the thread")
    }

    /// The room's own menus (⋮, the composer's +, a thread's status) work while the room changes under them, as the
    /// message menu does: each event used to replace their items, dropping the touch on them.
    func testRoomMenusWorkWhileTheRoomChanges() {
        for (menu, item, thread, then) in [("pane.more", "pane.open.tasks", "", "pane.view.tasks"),
                                           ("room.attach", "interactive.pollCreate", "", "Nova votação"),
                                           ("room.status", "Feito", "?t=a5671a52", "Thread feita. Escreva aqui pra continuar.")] {
            let app = XCUIApplication()
            app.launchEnvironment["DECO_SAMPLE_BUSY"] = "0.5"
            _ = launch(app, accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f\(thread)")
            XCTAssertTrue(app.buttons[menu].waitForExistence(timeout: 10))
            app.buttons[menu].tap()
            let button = app.buttons[item]
            XCTAssertTrue(button.waitForExistence(timeout: 3), "no \(menu) menu")
            // Held for longer than the room stays still.
            button.press(forDuration: 0.7)
            XCTAssertTrue(app.descendants(matching: .any)[then].waitForExistence(timeout: 3), "\(menu): the touch was dropped")
            // Back and forth: what redraws the room from outside (the home behind it) dropped one touch in five.
            for n in 0 ..< 6 where menu == "room.status" {
                let (icon, name) = n % 2 == 0 ? ("circle.lefthalf.filled", "Fazendo") : ("checkmark.circle.fill", "Feito")
                app.buttons[menu].tap()
                let next = app.buttons.matching(identifier: icon).firstMatch
                XCTAssertTrue(next.waitForExistence(timeout: 3), "no \(menu) menu")
                next.press(forDuration: 0.7)
                XCTAssertTrue(next.waitForNonExistence(timeout: 3), "\(menu): the touch was dropped, time \(n + 2)")
                XCTAssertEqual(app.buttons[menu].label, name)
            }
            app.terminate()
        }
    }

    /// Apagar sala (decocms/chat#1147): only on your own room, never in a DM or group; a confirm with the web's words,
    /// then the room leaves the list.
    func testDeleteRoomForEveryone() {
        let app = launch(accessToken: "test-token")
        // Someone else's room, a DM, a group: archive is there, delete isn't.
        for id in ["e557920a4fe6", "dm0123456789abcdef0123", Self.sampleGroupID] {
            let row = app.buttons["home.row.\(id)"]
            app.scrollTo(row)
            XCTAssertTrue(row.waitForExistence(timeout: 10), "no row \(id)")
            row.press(forDuration: 1.2)
            XCTAssertTrue(app.buttons["home.archive"].waitForExistence(timeout: 3), "no room menu on \(id)")
            XCTAssertFalse(app.buttons["home.delete"].exists, "Apagar sala offered on \(id), not yours to delete")
            app.buttons["Copiar link"].tap()
            XCTAssertFalse(app.buttons["home.archive"].waitForExistence(timeout: 2), "menu stayed open")
        }

        app.swipeDown(velocity: .fast)
        let mine = app.buttons["home.row.5eb8262ac56f"]
        app.scrollTo(mine)
        XCTAssertTrue(mine.waitForExistence(timeout: 5))
        mine.press(forDuration: 1.2)
        let delete = app.buttons["home.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 3), "no Apagar sala on your own room")
        captureScreen("delete-room-menu")
        delete.tap()

        XCTAssertTrue(app.staticTexts["Apagar “deco.chat iOS (Swift)” pra todos?"].waitForExistence(timeout: 3), "no confirm title")
        XCTAssertTrue(app.staticTexts["Todo mundo perde o acesso às mensagens, docs e arquivos da sala, e os agents e webhooks dela param. Não dá pra desfazer."].exists,
                      "no confirm text")
        captureScreen("delete-room-confirm")
        app.buttons["home.confirmDelete"].firstMatch.tap()
        XCTAssertFalse(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 2), "deleted room still listed")
        XCTAssertTrue(app.buttons["home.row.e557920a4fe6"].exists, "another room went with it")
    }

    /// A refused delete keeps the room and says why, in the home's snackbar.
    func testDeleteRoomRefusedKeepsTheRoom() {
        let app = XCUIApplication()
        app.launchEnvironment["DECO_SAMPLE_DELETE_STATUS"] = "403"
        _ = launch(app, accessToken: "test-token")
        let mine = app.buttons["home.row.5eb8262ac56f"]
        XCTAssertTrue(mine.waitForExistence(timeout: 10))
        mine.press(forDuration: 1.2)
        app.buttons["home.delete"].tap()
        app.buttons["home.confirmDelete"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.snack"].waitForExistence(timeout: 3), "no error after a refusal")
        XCTAssertTrue(app.staticTexts["Só o dono da sala pode apagar a sala."].exists, "the error doesn't say why")
        captureScreen("delete-room-error")
        XCTAssertTrue(mine.waitForExistence(timeout: 2), "a refused delete dropped the room")
    }

    private static let sampleGroupID = "grp0123456789"

    /// home.archived: the archived list restores a room.
    func testArchivedRestores() {
        let app = launch(accessToken: "test-token")
        app.openYou()
        app.buttons["home.archived"].tap()
        let restore = app.buttons["home.restore.old0000001"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        restore.tap()
        XCTAssertFalse(restore.waitForExistence(timeout: 2))
    }

    /// WhatsApp-like home: ✓✓ only on a line you wrote, a folder as a chip narrows the list, "Arquivadas" over it.
    func testWhatsAppHomeSentMarkFolderChipAndArchived() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 10))
        let any = app.descendants(matching: .any)
        app.tabBars.buttons["DMs"].tap()
        XCTAssertTrue(app.buttons["home.row.dm0123456789abcdef0123"].waitForExistence(timeout: 5))
        app.scrollTo(app.buttons["home.row.dmbia0000000000000000"])
        XCTAssertTrue(any["home.sentMark.dmbia0000000000000000"].exists, "no ✓✓ on your own last line")
        XCTAssertFalse(any["home.sentMark.dm0123456789abcdef0123"].exists, "✓✓ on Rafael's line")
        XCTAssertEqual(app.staticTexts["home.preview.dmbia0000000000000000"].label, "te mando amanhã")
        captureScreen("home-whatsapp")

        app.tabBars.buttons["Salas"].tap()
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 5))
        let folderChip = app.buttons["home.chip.folder.fclients0001"]
        if !folderChip.isHittable { app.buttons["home.order"].swipeLeft() }
        folderChip.tap()
        XCTAssertTrue(app.buttons["home.chip.folder.fclients0001"].isSelected, "folder chip not marked")
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["home.row.f94aedb83899"].exists, "a room outside the folder under its chip")
        XCTAssertFalse(app.buttons["home.row.dm0123456789abcdef0123"].exists, "a DM under a folder's chip")

        app.buttons["home.chip.all"].tap()
        XCTAssertTrue(app.buttons["home.row.f94aedb83899"].waitForExistence(timeout: 3))
        let archived = app.buttons["home.archivedEntry"]
        for _ in 0 ..< 3 where !(archived.exists && archived.isHittable) { app.swipeDown(velocity: .fast) }
        archived.tap()
        XCTAssertTrue(app.buttons["home.restore.old0000001"].waitForExistence(timeout: 5), "Arquivadas didn't open the archive")
    }

    /// The tab bar (the Escada): Inbox · Salas with its unread rooms · DMs · Você with your settings; a room covers it.
    func testTabBar() {
        let app = launch(accessToken: "test-token")
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "no tab bar")
        // The badge comes with the list: read it once the rooms are there.
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 10), "no rooms")
        let chats = bar.buttons["Salas"]
        XCTAssertTrue(tabBadge(chats, is: 2), "Salas doesn't count the rooms with news: \(chats.label) / \(String(describing: chats.value))")
        // DMs (web #1489): beside Salas, with the DMs and groups; the samples' are all read, so no number. No Pra você
        // tab (the Escada): it is a chip of Salas.
        let dms = bar.buttons["DMs"]
        XCTAssertTrue(dms.exists, "no DMs tab")
        XCTAssertLessThan(chats.frame.minX, dms.frame.minX, "DMs before Salas")
        XCTAssertLessThan(dms.frame.minX, bar.buttons["Você"].frame.minX, "DMs after Você")
        XCTAssertFalse(bar.buttons["Pra você"].exists, "Pra você is still a tab")
        dms.tap()
        XCTAssertTrue(app.buttons["home.row.dm0123456789abcdef0123"].waitForExistence(timeout: 5), "no DM under DMs")
        XCTAssertTrue(app.staticTexts["DMs"].exists, "the DMs list isn't titled DMs")
        captureScreen("tab-dms")
        bar.buttons["Você"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["account.version"].waitForExistence(timeout: 5) || app.staticTexts["Perfil"].exists,
                      "Você doesn't show your settings")
        XCTAssertFalse(app.buttons["account.done"].exists, "an OK to close a tab")
        captureScreen("tab-you")
        bar.buttons["Salas"].tap()
        let row = app.buttons["home.row.5eb8262ac56f"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.message.3"].waitForExistence(timeout: 10))
        XCTAssertFalse(bar.isHittable, "the tab bar shows over a room")
    }

    /// dms.group: archived DMs and groups sit under "Conversas", after the rooms, not mixed with them.
    func testArchivedConversationsHaveTheirOwnSection() {
        let app = launch(accessToken: "test-token")
        app.openYou()
        app.buttons["home.archived"].tap()
        let rooms = app.staticTexts["home.archivedRooms"]
        let conversations = app.staticTexts["home.archivedConversations"]
        XCTAssertTrue(conversations.waitForExistence(timeout: 5), "no Conversas heading in the archive")
        XCTAssertTrue(rooms.exists, "no Salas heading in the archive")
        let room = app.descendants(matching: .any)["home.archivedRow.old0000001"]
        let group = app.descendants(matching: .any)["home.archivedRow.grpold00001"]
        let dm = app.descendants(matching: .any)["home.archivedRow.dmold000001"]
        XCTAssertTrue(room.exists && group.exists && dm.exists)
        XCTAssertLessThan(room.frame.minY, conversations.frame.minY, "a room under Conversas")
        XCTAssertGreaterThan(group.frame.minY, conversations.frame.minY, "the group is with the rooms")
        XCTAssertGreaterThan(dm.frame.minY, conversations.frame.minY, "the DM is with the rooms")
        captureScreen("archived-conversations")
    }

    /// home.company-rooms: rooms of your domain with Entrar, from Você (the old header's ⋯).
    func testCompanyRooms() {
        let app = launch(accessToken: "test-token")
        app.openYou()
        app.buttons["home.company"].tap()
        XCTAssertTrue(app.buttons["home.join.org0000001"].waitForExistence(timeout: 5), "no Entrar")
    }

    /// The phone home (web #1484, #1485): only the search on top, no title and no header buttons; a floating + at the
    /// bottom right over the tab bar with the new-message menu; Você is the tab bar's last item; two notice cards at most
    /// (the request, then the newest company room), and "Salas da empresa · Ver todas (2)" opens the rest.
    func testHomeTopIsSearchWithFloatingPlusAndNotices() {
        let app = launch(accessToken: "test-token")
        let search = app.textFields["home.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10), "no search")
        XCTAssertFalse(app.buttons["home.account"].exists, "the old ⋯ is still there")
        XCTAssertFalse(app.buttons["home.guide"].exists, "the old 📖 is still in the header")
        let bar = app.tabBars.firstMatch
        XCTAssertEqual(bar.buttons.allElementsBoundByIndex.last?.label.hasPrefix("Você"), true, "Você isn't the last tab")

        let plus = app.buttons["home.plus"]
        XCTAssertTrue(plus.exists, "no floating +")
        XCTAssertGreaterThan(plus.frame.minY, search.frame.maxY + 200, "+ is not at the bottom")
        XCTAssertLessThanOrEqual(plus.frame.maxY, bar.frame.minY, "+ is under the tab bar")
        XCTAssertGreaterThan(plus.frame.midX, app.frame.width * 0.75, "+ is not at the right")
        XCTAssertEqual(plus.frame.width, 56, accuracy: 1)

        XCTAssertTrue(app.buttons["home.accept.ana@cliente.com"].exists, "the request isn't the first card")
        XCTAssertTrue(app.buttons["home.decline.ana@cliente.com"].exists, "the request has no ✕")
        XCTAssertTrue(app.buttons["home.companyJoin.org0000001"].exists, "the new company room isn't the second card")
        XCTAssertFalse(app.buttons["home.companyJoin.org0000002"].exists, "more than two cards")
        captureScreen("home-search-fab")
        let more = app.buttons["home.companyMore"]
        XCTAssertTrue(more.exists, "no Salas da empresa · Ver todas")
        XCTAssertTrue(more.label.contains("(2)"), more.label)
        more.tap()
        XCTAssertTrue(app.buttons["home.join.org0000002"].waitForExistence(timeout: 5), "Ver todas didn't open the company rooms")
    }

    /// navigation.search: threads and messages from the server, opening where they are.
    func testSearchFindsThreadsAndMessages() {
        let app = launch(accessToken: "test-token")
        let search = app.textFields["home.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("app")
        let thread = app.buttons["home.searchThread.a5671a52"]
        XCTAssertTrue(thread.waitForExistence(timeout: 5), "no thread hit")
        XCTAssertTrue(app.buttons["home.searchMessage.5"].exists, "no message hit")
        thread.tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.message.5"].waitForExistence(timeout: 10))
    }

    /// navigation.search-paste-link: a link to a room pasted in the search (no scheme) is one row that opens it there.
    func testSearchOpensPastedLink() {
        let app = launch(accessToken: "test-token")
        let search = app.textFields["home.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("chat.decocms.com/b/5eb8262ac56f?t=a5671a52#m5")
        let row = app.buttons["home.searchLink"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "no link row")
        XCTAssertFalse(app.buttons["home.searchThread.a5671a52"].exists, "a link is not searched")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.message.5"].waitForExistence(timeout: 10))
    }

    /// onboarding.welcome-chat: @chat asks which AI you use; picked, the prompt to copy and the wait until your agent is
    /// online; then the company's rooms, how it works and the first room, which opens with the landing card.
    func testOnboarding() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR", "-onboarding.done", "NO"]
        app.launchEnvironment["DECO_ACCESS_TOKEN"] = "test-token"
        app.launchEnvironment["DECO_SAMPLE_DATA"] = "1"
        app.launchEnvironment["DECO_SAMPLE_EMPTY"] = "1"
        // The sample agent comes online 5 s after the pick: long enough to see the wait on a slow simulator.
        app.launchEnvironment["DECO_SAMPLE_ONLINE_MS"] = "5000"
        app.launchEnvironment["DECO_WELCOME_FRESH"] = "1"
        app.launch()
        let claude = app.buttons["onboarding.agent.claude"]
        XCTAssertTrue(claude.waitForExistence(timeout: 15), "no Qual IA você usa?")
        XCTAssertTrue(app.buttons["onboarding.skip"].exists, "no Conectar depois")
        XCTAssertTrue(app.buttons["Conectar depois"].exists, "skip is not Conectar depois")
        claude.tap()
        XCTAssertTrue(app.buttons["onboarding.copyPrompt"].waitForExistence(timeout: 10), "no Copiar prompt")
        XCTAssertTrue(app.buttons["onboarding.later"].exists, "no Conectar depois while waiting")
        app.buttons["onboarding.copyPrompt"].tap()
        XCTAssertTrue(app.staticTexts["Online"].waitForExistence(timeout: 15), "agent never online")
        captureScreen("welcome-online")
        let join = app.buttons["onboarding.org.org0000001"]
        XCTAssertTrue(join.waitForExistence(timeout: 20), "no company rooms")
        let idea = app.textFields["onboarding.idea"]
        XCTAssertTrue(idea.waitForExistence(timeout: 20), "no first room")
        idea.tap()
        idea.typeText("Lançamento do Q1, com a bia")
        XCTAssertTrue(app.staticTexts["Nome: Lançamento do Q1"].exists, "no suggested name")
        app.buttons["onboarding.create"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.timeline"].waitForExistence(timeout: 15), "first room didn't open")
        XCTAssertTrue(app.descendants(matching: .any)["onboarding.landing"].waitForExistence(timeout: 5), "no landing card")
    }

    /// onboarding.welcome-chat, "Conectar depois" while waiting (deco.chat thread 84a670d1): after a pick, the button
    /// under the waiting card lets you go on without your agent, and the AI you picked stays picked.
    func testOnboardingConnectLater() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR", "-onboarding.done", "NO"]
        app.launchEnvironment["DECO_ACCESS_TOKEN"] = "test-token"
        app.launchEnvironment["DECO_SAMPLE_DATA"] = "1"
        app.launchEnvironment["DECO_SAMPLE_EMPTY"] = "1"
        // The sample agent stays away for a minute: the wait lasts while the test looks at it.
        app.launchEnvironment["DECO_SAMPLE_ONLINE_MS"] = "60000"
        app.launchEnvironment["DECO_WELCOME_FRESH"] = "1"
        app.launch()
        let claude = app.buttons["onboarding.agent.claude"]
        XCTAssertTrue(claude.waitForExistence(timeout: 15), "no Qual IA você usa?")
        claude.tap()
        let later = app.buttons["onboarding.later"]
        // From the first second of the wait.
        XCTAssertTrue(later.waitForExistence(timeout: 10), "no Conectar depois while waiting")
        later.tap()
        XCTAssertFalse(later.waitForExistence(timeout: 2), "Conectar depois stays after a tap")
        XCTAssertTrue(app.textFields["onboarding.idea"].waitForExistence(timeout: 20), "the guide did not go on")
        XCTAssertTrue(claude.isSelected, "the AI you picked is no longer picked")
    }

    // MARK: Epic 3 — room shell, threads, people

    /// room-shell.top-bar + panes + phone-sheet: Doc and Pessoas in sight, the
    /// rest under ⋮; a pane replaces the chat and ← goes back to it.
    func testTopBarAndPanes() {
        let app = openSampleRoom()
        captureScreen("room-top-bar")
        let bar = app.navigationBars
        print("Room navigation bars: \(bar.count), buttons: \(bar.buttons.allElementsBoundByIndex.map { $0.identifier })")
        XCTAssertTrue(app.buttons["pane.open.doc"].exists, "no Doc button")
        app.buttons["pane.open.doc"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pane.docText"].waitForExistence(timeout: 5), "doc didn't open")
        app.goBack()
        XCTAssertTrue(app.descendants(matching: .any)["room.timeline"].waitForExistence(timeout: 5), "← didn't go back")
        for (pane, item) in [("files", "pane.file.f1"), ("pins", "pane.pin.p1"), ("decisions", "pane.decision.1"), ("reminders", "pane.reminder.r1")] {
            app.buttons["pane.more"].tap()
            app.buttons["pane.open.\(pane)"].tap()
            XCTAssertTrue(app.descendants(matching: .any)[item].waitForExistence(timeout: 5), "\(pane) pane empty")
            app.goBack()
        }
    }

    /// people.*: members by presence with their agents, invite, guests, requests, remove.
    func testPeoplePane() {
        let app = openSampleRoom()
        app.buttons["pane.more"].tap()
        app.buttons["pane.open.people"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pane.person.rafael@deco.cx"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["pane.teamChip.rafael@deco.cx"].exists, "no agent chip on the person's row")
        XCTAssertTrue(app.descendants(matching: .any)["pane.guest.ana@cliente.com"].exists, "no Convidados")
        XCTAssertTrue(app.buttons["pane.allow.joao@parceiro.com"].exists, "no Pedindo pra entrar")
        let email = app.textFields["pane.inviteEmail"]
        email.tap()
        email.typeText("nova@x.com")
        app.buttons["pane.invite"].tap()
        XCTAssertTrue(app.staticTexts["Convite enviado pra nova@x.com. A instrução foi copiada."].waitForExistence(timeout: 3))
        app.buttons["pane.personMenu.rafael@deco.cx"].tap()
        XCTAssertTrue(app.buttons["pane.dm.rafael@deco.cx"].waitForExistence(timeout: 3), "no Abrir conversa")
        app.buttons["pane.remove.rafael@deco.cx"].tap()
        XCTAssertTrue(app.buttons["pane.confirmRemove"].firstMatch.waitForExistence(timeout: 3), "no confirmation")
        captureScreen("people")
    }

    /// Pessoas, design "B" (decocms/chat#1374): one chip per person (the lead's mark, "+N"); a tap opens "Agents de
    /// <Nome> · N" with the lead expanded; the plan usage (Uso, pace, projection) only on your own agents; ⋮ stays on
    /// other people's rows. Light and dark.
    func testTeamChipAndAgentsSheet() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme]
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            let row = app.buttons["home.row.5eb8262ac56f"]
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            // A room's main: Equipe is in ⋮ (deco.chat msg 3328).
            XCTAssertTrue(app.buttons["pane.more"].waitForExistence(timeout: 10))
            app.buttons["pane.more"].tap()
            let people = app.buttons["pane.open.people"]
            XCTAssertTrue(people.waitForExistence(timeout: 5))
            people.tap()
            let theirs = app.buttons["pane.teamChip.rafael@deco.cx"]
            XCTAssertTrue(theirs.waitForExistence(timeout: 5), "no chip on Rafael's row")
            XCTAssertTrue(theirs.label.contains("2"), "the chip doesn't count Rafael's agents: \(theirs.label)")
            captureScreen("team-list-\(theme)")

            theirs.tap()
            let sheet = app.descendants(matching: .any)["pane.teamSheet.rafael@deco.cx"]
            XCTAssertTrue(sheet.waitForExistence(timeout: 5), "the chip didn't open the agents' card")
            XCTAssertFalse(app.descendants(matching: .any)["pane.teamUsage"].exists, "someone else's agents show plan usage")
            captureScreen("team-sheet-\(theme)")
            app.swipeDown(velocity: .fast)
            XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))

            app.buttons["pane.teamChip.gui@deco.cx"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["pane.teamUsage"].firstMatch.waitForExistence(timeout: 5), "your agents' card has no Uso")
            XCTAssertTrue(app.descendants(matching: .any)["pane.teamStatus.agent:a1"].label.contains("trabalhando"), "the lead isn't working")
            captureScreen("team-mine-\(theme)")
            app.swipeDown(velocity: .fast)

            let menu = app.buttons["pane.personMenu.rafael@deco.cx"]
            XCTAssertTrue(menu.waitForExistence(timeout: 5), "no ⋮ on Rafael's row")
            menu.tap()
            XCTAssertTrue(app.buttons["pane.remove.rafael@deco.cx"].waitForExistence(timeout: 3), "⋮ lost Remover da sala")
            captureScreen("team-menu-\(theme)")
            app.terminate()
        }
    }

    /// room-shell.room-search: words or a person, results open in place.
    func testRoomSearch() {
        let app = openSampleRoom()
        // The search is in the bar (web RoomHeader `data-phone-search`).
        app.buttons["pane.open.search"].tap()
        let field = app.textFields["pane.searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("simétrico\n")
        XCTAssertTrue(app.buttons["pane.searchHit.4"].waitForExistence(timeout: 5), "no hit")
        app.buttons["pane.searchPerson.rafael@deco.cx"].tap()
        XCTAssertTrue(app.buttons["pane.searchHit.4"].waitForExistence(timeout: 5), "person filter lost the hit")
        app.buttons["pane.searchHit.4"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.message.4"].waitForExistence(timeout: 5))
    }

    /// room-shell.room-search: an empty search repeats its words, or names the room when only a person was picked (or a
    /// person and one letter); typing doesn't change the line before the next answer; a long term stops at two lines.
    /// Light and dark.
    func testRoomSearchEmptySaysWhatItSearched() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme]
            // chat-ux has no messages in the samples, so every search there comes back empty.
            _ = launch(app, accessToken: "test-token", url: "https://chat.decocms.com/b/f94aedb83899", pinTheme: false)
            XCTAssertTrue(app.buttons["pane.open.search"].waitForExistence(timeout: 10))
            app.buttons["pane.open.search"].tap()
            let field = app.textFields["pane.searchField"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText("boleto\n")
            let empty = app.staticTexts["pane.searchEmpty"]
            XCTAssertTrue(empty.waitForExistence(timeout: 5), "no empty line")
            XCTAssertEqual(empty.label, "Nada encontrado para \u{201C}boleto\u{201D}")
            captureScreen("room-search-empty-words-\(theme)")

            app.buttons["pane.searchPerson.rafael@deco.cx"].tap()
            XCTAssertTrue(wait(empty, label: "Nada encontrado para \u{201C}boleto\u{201D}"), "words and a person: \(empty.label)")
            captureScreen("room-search-empty-words-person-\(theme)")

            field.tap()
            field.clearAndType("pix")
            XCTAssertEqual(empty.label, "Nada encontrado para \u{201C}boleto\u{201D}", "the line followed the field before the answer")
            field.clearAndType("\n")
            XCTAssertTrue(wait(empty, label: "Nada encontrado nesta sala"), "only a person: \(empty.label)")
            captureScreen("room-search-empty-person-\(theme)")
            let one = empty.frame

            // The server leaves out one-letter words: a person and "a" is the person alone.
            field.tap()  // the search dismissed the keyboard
            field.typeText("a\n")
            XCTAssertFalse(wait(empty, label: "Nada encontrado para \u{201C}a\u{201D}", timeout: 2), "a one-letter word named")
            XCTAssertEqual(empty.label, "Nada encontrado nesta sala", "a person and one letter")

            let long = String(repeating: "<b>%s{q}</b> ", count: 10) + "fim"
            field.tap()
            field.clearAndType(long + "\n")
            XCTAssertTrue(wait(empty, label: "Nada encontrado para \u{201C}\(long)\u{201D}"), "the term isn't literal: \(empty.label)")
            captureScreen("room-search-empty-long-\(theme)")
            // The row is 44 pt with one line and about 20 pt more per line: two lines, not one or three.
            let line = empty.frame
            XCTAssertGreaterThan(line.height - one.height, 10, "a long term on one line")
            XCTAssertLessThan(line.height - one.height, 30, "more than two lines")
            XCTAssertLessThanOrEqual(line.maxX, app.windows.firstMatch.frame.maxX, "the line runs off the screen")
        }
    }

    /// Waits for `element`'s label to become `label`.
    private func wait(_ element: XCUIElement, label: String, timeout: TimeInterval = 5) -> Bool {
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        return XCTWaiter().wait(for: [done], timeout: timeout) == .completed
    }

    /// room-sidebar.thread-cards + status: the card under the origin message opens
    /// the thread; its status pill changes it.
    func testThreadCardAndStatus() {
        let app = openSampleRoom()
        let card = app.buttons["room.threadCard.a5671a52"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "no thread card under its message")
        card.tap()
        let status = app.buttons["room.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5), "no status pill in the thread")
        XCTAssertTrue(status.label.contains("Fazendo"), status.label)
        status.tap()
        app.buttons["Feito"].tap()
        XCTAssertTrue(app.buttons["room.status"].label.contains("Feito"), "status didn't change")
    }

    /// room-sidebar thread-row + thread-menu + suggestions in the phone's threads panel (web #1481).
    func testDrawer() {
        let app = openSampleRoom()
        app.buttons["threadBar.threads"].tap()
        // The panel opens on Pra você (deco.chat thread c0078524); Todas, right above the list, shows every thread.
        let forYou = app.buttons["room.threadPill.you"], all = app.buttons["room.threadPill.all"]
        XCTAssertTrue(forYou.waitForExistence(timeout: 5), "the panel has no Pra você pill")
        XCTAssertTrue(forYou.isSelected, "the panel didn't open on Pra você")
        XCTAssertFalse(all.isSelected, "the panel opened on Todas")
        XCTAssertFalse(app.buttons["room.thread.c2c2c2c2"].exists, "a thread not for you in the panel's first list")
        captureScreen("threads-opened")
        all.tap()
        XCTAssertTrue(all.isSelected, "Todas didn't take")
        XCTAssertFalse(forYou.isSelected, "Pra você stayed chosen")
        XCTAssertTrue(app.buttons["room.thread.c2c2c2c2"].waitForExistence(timeout: 5), "Todas doesn't list every thread")
        XCTAssertTrue(app.buttons["room.thread.b1b1b1b1"].waitForExistence(timeout: 5), "sub-thread missing")
        XCTAssertTrue(app.staticTexts["room.threadWaits.a5671a52"].exists, "no waiting count on the thread")
        // Version B (decocms/chat#1564): the search always open, +, and the pills Pra você, Todas, Não lidas; no Done
        // chip, no Fixados on a phone.
        XCTAssertEqual(app.otherElements["room.threadTabs"].buttons.count, 3, "the panel's pills aren't Pra você, Todas, Não lidas")
        XCTAssertTrue(app.buttons["room.threadPill.unread"].exists, "the panel has no Não lidas pill")
        XCTAssertFalse(app.buttons["room.threadPill.pins"].exists, "Fixados in the phone's panel")
        XCTAssertTrue(app.textFields["room.threadsSearch"].exists, "the panel's search isn't open")
        XCTAssertTrue(app.buttons["room.newThread"].exists, "the panel has no + (Nova thread)")
        // web #1481: a panel in the chat's place, with the foot bar and Threads open.
        XCTAssertTrue(app.otherElements["room.threadsPanel"].exists, "Threads isn't a panel")
        XCTAssertTrue(app.buttons["threadBar.threads"].isSelected, "Threads isn't the open item")
        captureScreen("drawer")
        app.buttons["room.thread.b1b1b1b1"].press(forDuration: 1.2)
        app.buttons["room.threadDone.b1b1b1b1"].tap()
        // A done thread stays in Todas, muted, and its menu reopens it.
        XCTAssertFalse(app.buttons["room.threadDone.b1b1b1b1"].waitForExistence(timeout: 1), "the menu stayed open")
        XCTAssertTrue(app.buttons["room.thread.b1b1b1b1"].exists, "a done thread left Todas")
        app.buttons["room.thread.b1b1b1b1"].press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Reabrir"].waitForExistence(timeout: 3), "a done thread's menu has no Reabrir")
        app.buttons["Reabrir"].tap()
        app.scrollTo(app.buttons["room.suggestion.0"])
        app.buttons["room.suggestion.0"].tap()
        let dismiss = app.buttons["room.suggestionDismiss"]
        XCTAssertTrue(dismiss.waitForExistence(timeout: 3), "no suggestion preview")
        XCTAssertTrue(app.buttons["room.suggestionAccept"].exists)
        dismiss.tap()
        XCTAssertFalse(app.buttons["room.suggestion.0"].waitForExistence(timeout: 2), "dismissed suggestion still there")
        // No Fixados on a phone (msg 3381).
        XCTAssertFalse(app.buttons["pane.pin.p1"].exists, "Fixados in the threads panel")
        // Over main the list is the room's page: Chat swaps it back for the main chat (decocms/chat#1522).
        app.buttons["threadBar.chat"].firstMatch.tap()
        XCTAssertFalse(app.otherElements["room.threadsPanel"].waitForExistence(timeout: 1), "Chat didn't close the panel")
    }

    /// room-shell.skeleton while it loads; onboarding.room-start in a room without threads.
    func testSkeletonThenStartChecklist() {
        let sample = XCUIApplication()
        sample.launchEnvironment["DECO_SAMPLE_SLOW"] = "5"
        let app = launch(sample, accessToken: "test-token")
        // Open the empty room from Salas so the search keyboard cannot cover the row.
        let room = app.buttons["home.row.f94aedb83899"]
        XCTAssertTrue(room.waitForExistence(timeout: 10), "empty room missing from Salas")
        app.scrollTo(room)
        XCTAssertTrue(room.isHittable, "empty room is offscreen")
        room.tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.skeleton"].waitForExistence(timeout: 2), "no skeleton")
        XCTAssertTrue(app.descendants(matching: .any)["room.start"].waitForExistence(timeout: 8), "no start checklist")
        XCTAssertFalse(app.descendants(matching: .any)["room.skeleton"].exists)
    }

    /// chat.scroll-anchor: a room whose lines come after the skeleton (no cache, a slow socket) opens at its last
    /// message, not ~200pt short of it under the composer (the CI runner opened every room that way).
    func testRoomOpensAtTheEndAfterTheSkeleton() {
        let app = XCUIApplication()
        app.launchEnvironment["DECO_SAMPLE_SLOW"] = "1"
        _ = launch(app, accessToken: "test-token")
        let row = app.buttons["home.row.5eb8262ac56f"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        app.showMainChat()
        // No check for the skeleton itself: it lasts DECO_SAMPLE_SLOW's 2s, and the CI runner can spend those on the tap
        // (testSkeletonThenStartChecklist covers it).
        let last = app.descendants(matching: .any)["room.message.4"]
        XCTAssertTrue(last.waitForExistence(timeout: 5), "messages never appeared")
        let composer = app.textFields["room.composer"]
        let atEnd = NSPredicate { _, _ in last.frame.maxY <= composer.frame.minY }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: atEnd, object: nil)], timeout: 3), .completed,
                       "the last message runs under the composer: \(last.frame) / \(composer.frame)")
    }

    /// room-shell.access-lost
    func testRemovedFromRoom() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR", "-prefs.theme", "auto"]
        app.launchEnvironment["DECO_ACCESS_TOKEN"] = "test-token"
        app.launchEnvironment["DECO_SAMPLE_DATA"] = "1"
        app.launchEnvironment["DECO_SAMPLE_LOST"] = "1"
        app.launch()
        app.buttons["home.row.5eb8262ac56f"].tap()
        XCTAssertTrue(app.staticTexts["Você foi removido desta sala."].waitForExistence(timeout: 5))
    }

    /// user-center.agent-ask: as on the web's phone, your agent's question is not over the home's list (the bar's Inbox
    /// tab carries its number); your connected agent shows no box either.
    func testHomeHasNoAgentAskBox() {
        let app = launch(accessToken: "test-token")
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 10), "no rooms")
        XCTAssertFalse(app.descendants(matching: .any)["home.userCenter"].exists, "the agent's ask box is over the list")
        XCTAssertFalse(app.buttons["Aprovar"].exists, "an ask is answered from the home")
    }

    // MARK: Epic 4 — chat and composer

    private func longPress(_ app: XCUIApplication, message id: Int) {
        let row = app.descendants(matching: .any)["room.message.\(id)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 1.2)
    }

    private func send(_ app: XCUIApplication, _ text: String) {
        let composer = app.textFields["room.composer"]
        composer.tap()
        composer.typeText(text)
        app.buttons["room.send"].tap()
    }

    /// chat.message-actions: each action of the long-press menu does what it says (thread, select, forward, edit and
    /// delete have their own tests below), and the reactions sit on one row.
    func testMessageMenuActions() {
        let app = openSampleRoom()
        longPress(app, message: 4)
        let heart = app.buttons["❤️"], picker = app.buttons["Escolher emoji"]
        XCTAssertTrue(heart.waitForExistence(timeout: 3), "no menu")
        XCTAssertEqual(heart.frame.midY, picker.frame.midY, accuracy: 4, "the reactions wrap")
        heart.tap()
        XCTAssertTrue(app.buttons["room.reaction.4.❤️"].waitForExistence(timeout: 3), "didn't react")

        longPress(app, message: 4)
        picker.tap()
        let field = app.textFields["emoji.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no emoji picker")
        field.tap()
        field.typeText("party")
        app.buttons["emoji.🎉"].tap()
        XCTAssertTrue(app.buttons["room.reaction.4.🎉"].waitForExistence(timeout: 3), "didn't react from the picker")

        longPress(app, message: 4)
        app.buttons["room.action.reply"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.replyBar"].waitForExistence(timeout: 3), "didn't reply")

        for (action, copied) in [("copyText", "faz mais **simétrico** aí"), ("copyLink", "https://chat.decocms.com/b/5eb8262ac56f#m4")] {
            let app = openSampleRoom()
            longPress(app, message: 4)
            app.buttons["room.action.\(action)"].tap()
            let composer = app.textFields["room.composer"]
            composer.tap()
            composer.press(forDuration: 1.2)
            let paste = app.descendants(matching: .any)["Colar"].firstMatch
            XCTAssertTrue(paste.waitForExistence(timeout: 3), "no Colar")
            paste.tap()
            let pasted = composer.value as? String ?? ""
            XCTAssertTrue(pasted.contains(copied), "\(action) copied \(pasted)")
        }
    }

    /// The menu works while the room changes under it: every event used to replace its items, dropping the touch on them.
    func testMessageMenuWorksWhileTheRoomChanges() {
        let app = XCUIApplication()
        app.launchEnvironment["DECO_SAMPLE_BUSY"] = "0.5"
        // Anchor the view on a plain text message. New traffic can move the
        // attachment row behind the composer before the long press starts.
        _ = launch(app, accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f#m1")
        let row = app.descendants(matching: .any)["room.message.1"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "no text message")
        // Traffic can scroll the initial anchor away before XCTest finishes launching.
        for _ in 0 ..< 6 where !(row.exists && row.isHittable) { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(row.exists && row.isHittable, "text message is offscreen")
        row.press(forDuration: 1.2)
        let reply = app.buttons.matching(identifier: "room.action.reply").firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 5), "no menu")
        sleep(3)
        XCTAssertTrue(reply.waitForExistence(timeout: 5), "the menu closed by itself")
        captureScreen("message-menu-busy")
        // Held for longer than the room stays still.
        reply.press(forDuration: 0.7)
        XCTAssertTrue(app.descendants(matching: .any)["room.replyBar"].waitForExistence(timeout: 3), "the touch was dropped")
    }

    /// The lifted message has its own background: over the dimmed room, it's the only thing as light as the page.
    func testLiftedMessageIsOpaque() throws {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme]
            _ = launch(app, accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f", pinTheme: false)
            longPress(app, message: 3)
            XCTAssertTrue(app.buttons["room.action.reply"].waitForExistence(timeout: 3), "no menu")
            sleep(1)
            captureScreen("message-menu-\(theme)")
            XCTAssertTrue(try hasOpaquePreview(dark: theme == "dark"), "the lifted message is see-through (\(theme))")
            app.terminate()
        }
    }

    /// A lifted row has a wide band of undimmed wallpaper around the bubble.
    /// Check that local area so the height of the phone and menu do not set the result.
    private func hasOpaquePreview(dark: Bool) throws -> Bool {
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        let width = 100, height = 200
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let wallpaper = dark ? [11, 11, 11] : [244, 241, 234]
        let rows = (0 ..< height).map { y in
            (0 ..< width).filter { x in
                let i = 4 * (y * width + x)
                return (0 ..< 3).allSatisfy { abs(Int(pixels[i + $0]) - wallpaper[$0]) <= 1 }
            }.count
        }
        let band = height / 4
        let total = rows.reduce(0, +)
        return (0 ... height - band).contains { start in
            let region = rows[start ..< start + band]
            let area = region.reduce(0, +)
            // The rest of the page must be dimmed, unlike the normal room.
            return region.filter { $0 >= width / 2 }.count >= 3 && area > width * band / 5 && area * 10 >= total * 9
        }
    }

    /// chat.edit + chat.delete on your own message.
    func testEditAndDeleteYourMessage() {
        let app = openSampleRoom()
        send(app, "versão um")
        longPress(app, message: 6)
        app.buttons["room.action.edit"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.editBar"].waitForExistence(timeout: 3), "no Editando bar")
        let composer = app.textFields["room.composer"]
        composer.clearAndType("versão dois")
        app.buttons["room.send"].tap()
        XCTAssertTrue(app.staticTexts["(editada)"].waitForExistence(timeout: 3), "no (editada)")
        longPress(app, message: 6)
        app.buttons["interactive.actionHistory"].tap()
        XCTAssertTrue(app.staticTexts["primeira versão"].waitForExistence(timeout: 3), "no history")
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(app.staticTexts["primeira versão"].waitForNonExistence(timeout: 3), "history still up")
        longPress(app, message: 6)
        app.buttons["room.action.delete"].tap()
        app.buttons["room.confirmDelete"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Mensagem apagada"].waitForExistence(timeout: 3))
    }

    /// chat.create-thread: opens at once, Desfazer brings you back.
    func testCreateThreadFromAMessageWithUndo() {
        let app = openSampleRoom()
        longPress(app, message: 4)
        app.buttons["room.action.thread"].tap()
        let undo = app.buttons["room.undoThread"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3), "no Desfazer")
        XCTAssertTrue(app.descendants(matching: .any)["room.title"].label.contains("faz mais simétrico"), "thread not opened with the message's title")
        undo.tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.message.2"].waitForExistence(timeout: 3), "undo didn't go back to main")
    }

    /// chat.message-actions as the web's MessageActions.svelte: a message that started a thread offers "Abrir thread" and
    /// can't be deleted; nobody deletes or edits someone else's message, the room's owner neither (chat#1446). Light and dark.
    func testMessageMenuOpenThreadAndNoDeleteOfOthers() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme]
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            let row = app.buttons["home.row.5eb8262ac56f"]
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            // Message 2 started "Implementar o app iOS".
            longPress(app, message: 2)
            let open = app.buttons["room.action.openThread"]
            XCTAssertTrue(open.waitForExistence(timeout: 3), "no Abrir thread on a message with a thread")
            XCTAssertFalse(app.buttons["room.action.thread"].exists, "Criar thread on a message that has one")
            XCTAssertFalse(app.buttons["room.action.delete"].exists, "a thread's first message can be deleted")
            captureScreen("message-menu-open-thread-\(theme)")
            open.tap()
            let title = NSPredicate(format: "label CONTAINS %@", "Implementar o app iOS")
            XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: title, object: app.buttons["room.title"])], timeout: 5),
                           .completed, "Abrir thread didn't open it")
            app.terminate()
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()

            // Rafael's message, in Gui's room: neither Apagar nor Editar (not his; web canDelete is the author's only).
            longPress(app, message: 4)
            XCTAssertTrue(app.buttons["room.action.copyText"].waitForExistence(timeout: 3))
            XCTAssertFalse(app.buttons["room.action.delete"].exists, "Apagar on someone else's message")
            XCTAssertFalse(app.buttons["room.action.edit"].exists, "Editar on someone else's message")
            captureScreen("message-menu-others-\(theme)")
            app.terminate()
        }
    }

    /// chat-interactive.polls: Encerrar votação asks first (web PollView.svelte "Encerrar a votação?"). Light and dark.
    func testClosePollAsksFirst() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme]
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            let row = app.buttons["home.row.5eb8262ac56f"]
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            XCTAssertTrue(app.descendants(matching: .any)["room.message.3"].waitForExistence(timeout: 10))
            app.buttons["room.attach"].tap()
            app.buttons["interactive.pollCreate"].tap()
            let q = app.textFields["interactive.pollQuestion"]
            XCTAssertTrue(q.waitForExistence(timeout: 3))
            q.tap(); q.typeText("Almoço?")
            app.textFields["interactive.pollOption.0"].tap(); app.textFields["interactive.pollOption.0"].typeText("Sim")
            app.textFields["interactive.pollOption.1"].tap(); app.textFields["interactive.pollOption.1"].typeText("Não")
            app.buttons["interactive.pollPost"].tap()
            let close = app.buttons["interactive.closePoll.poll2"]
            app.scrollTo(close)
            XCTAssertTrue(close.waitForExistence(timeout: 5), "no Encerrar votação on your poll")
            close.tap()
            let confirm = app.alerts.buttons["Confirmar"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 3), "Encerrar votação didn't ask first")
            XCTAssertFalse(app.staticTexts["Votação encerrada"].exists, "closed before the confirmation")
            captureScreen("poll-close-confirm-\(theme)")
            confirm.tap()
            XCTAssertTrue(app.staticTexts["Votação encerrada"].waitForExistence(timeout: 3), "poll not closed")
            app.terminate()
        }
    }

    /// chat.jumbo-emoji
    func testEmojiOnlyMessageIsBig() {
        let app = openSampleRoom()
        app.buttons["room.emoji"].tap()
        let field = app.textFields["emoji.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("party")
        let party = app.buttons["emoji.🎉"]
        XCTAssertTrue(party.waitForExistence(timeout: 5), "no emoji grid")
        party.tap()
        XCTAssertEqual(app.textFields["room.composer"].value as? String, "🎉", "emoji not inserted")
        app.buttons["room.send"].tap()
        XCTAssertTrue(app.staticTexts["jumbo"].waitForExistence(timeout: 3), "emoji-only message not jumbo")
    }

    /// forward.select + copy + send.
    func testSelectCopyAndForward() {
        let app = openSampleRoom()
        longPress(app, message: 4)
        app.buttons["room.action.select"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["room.selectionBar"].waitForExistence(timeout: 3), "no selection bar")
        app.buttons["room.copySelection"].tap()
        XCTAssertTrue(app.staticTexts["Copiado"].waitForExistence(timeout: 3))
        app.buttons["room.forwardSelection"].tap()
        let target = app.buttons["forward.room.f94aedb83899"]
        XCTAssertTrue(target.waitForExistence(timeout: 5), "no destinations")
        target.tap()
        let text = app.textViews["forward.text"].exists ? app.textViews["forward.text"] : app.textFields["forward.text"]
        XCTAssertTrue((text.value as? String ?? "").contains("simétrico"), "quote not pre-filled")
        // Match the specific notice in one snapshot, even while the sheet dismisses.
        let sent = app.staticTexts.matching(NSPredicate(
            format: "identifier == %@ AND label == %@", "room.notice", "Encaminhado pra chat-ux"
        )).firstMatch
        app.buttons["forward.send"].tap()
        XCTAssertTrue(sent.waitForExistence(timeout: 3), "no forwarding confirmation for chat-ux")
    }

    /// rich-text.github-chips + mentions render; chat.attachments: the file card under the message.
    func testRichTextAndFileCard() {
        let app = openSampleRoom()
        XCTAssertTrue(app.buttons["room.file.f1"].exists, "no file card")
        let row = app.descendants(matching: .any)["room.message.4"]
        XCTAssertTrue(row.label.contains("decocms/chat-ios #3") || app.links["⌥ decocms/chat-ios #3"].exists
                      || app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'decocms/chat-ios #3'")).count > 0, "no GitHub chip")
    }

    /// A link to this room inside a message moves in it; the room isn't opened again on top of itself.
    func testLinkInAMessageStaysInTheRoom() {
        let app = openSampleRoom()
        send(app, "https://chat.decocms.com/b/5eb8262ac56f?t=a5671a52#doc")
        let link = app.descendants(matching: .any)["room.message.6"].links.firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5), "no link in the message")
        link.tap()
        XCTAssertTrue(app.descendants(matching: .any)["pane.view.doc"].waitForExistence(timeout: 5), "the link didn't open the doc")
        XCTAssertTrue(app.staticTexts["Implementar o app iOS"].exists, "not the thread's doc")
        app.goBack()
        app.buttons["room.backToMain"].tap()
        app.goBack()
        XCTAssertTrue(app.buttons["home.row.5eb8262ac56f"].waitForExistence(timeout: 5), "the room was opened twice")
    }

    /// A message link says where it is even without its thread, and says so when it isn't there.
    func testMessageLinkFindsItsThread() {
        var app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f#m5")
        XCTAssertTrue(app.descendants(matching: .any)["room.message.5"].waitForExistence(timeout: 10), "didn't open the message's thread")
        // Opened once the app is up, not at launch: the notice lasts 3s, and on the CI runner launching (and waiting for
        // the app to go idle) took 12s, so a launch link's notice came and went before the first look.
        app = launch(accessToken: "test-token")
        XCTAssertTrue(app.staticTexts["Salas"].waitForExistence(timeout: 10))
        app.open(URL(string: "cx.deco.ios://b/5eb8262ac56f#m999999")!)
        XCTAssertTrue(app.staticTexts["Mensagem não encontrada"].waitForExistence(timeout: 10), "a missing message says nothing")
        XCTAssertFalse(app.descendants(matching: .any)["room.artifact"].exists, "an artifact for a message that isn't there")
    }

    func testDoneThreadShowsItsEndNotice() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=8fc27f3c")
        XCTAssertTrue(app.descendants(matching: .any)["room.threadEnd"].waitForExistence(timeout: 10))
    }

    /// navigation.deep-links: each link opens in the right place, from the app's own scheme through iOS.
    func testLinksToDocFileAndApp() {
        let room = "cx.deco.ios://b/5eb8262ac56f"
        for (link, place) in [("#doc", "pane.view.doc"), ("#doc:a5671a52", "pane.view.doc"), ("#app:room/placar", "apps.web"),
                              ("#app:abc123abc123/board", "apps.web"), ("#ff5", "notas")] {
            let app = launch(accessToken: "test-token")
            XCTAssertTrue(app.staticTexts["Salas"].waitForExistence(timeout: 10))
            app.open(URL(string: room + link)!)
            let found = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ OR label == %@", place, place)).firstMatch
            XCTAssertTrue(found.waitForExistence(timeout: 10), "\(link) didn't open")
            if link == "#doc:a5671a52" {
                XCTAssertTrue(app.staticTexts["Implementar o app iOS"].waitForExistence(timeout: 3), "not the thread's doc")
            }
            captureScreen("link-\(link.filter(\.isLetter))")
            guard link == "#doc" else { continue }
            app.goBack()
            XCTAssertTrue(app.textFields["room.composer"].waitForExistence(timeout: 5), "back from the doc isn't the room")
            XCTAssertFalse(app.descendants(matching: .any)["pane.view.doc"].waitForExistence(timeout: 2), "the link was followed again")
        }
    }

    /// chat.scroll-anchor: #m<id> opens on that message.
    func testLinkToAMessage() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f#m1")
        XCTAssertTrue(app.descendants(matching: .any)["room.message.1"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["room.message.1"].isHittable, "not scrolled to the message")
    }

    /// chat-interactive.choices + permission + polls + cards; chat.acks; chat.call-lines.
    func testInteractiveMessages() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=d3d3d3d3")
        // Sending a reply scrolls to the newest message. Bring older choices back
        // into the lazy stack before tapping them or checking their disabled state.
        func revealEarlier(_ button: XCUIElement, needsTap: Bool = true) {
            let viewport = app.frame.insetBy(dx: 0, dy: 110)
            for attempt in 0 ... 4 {
                if button.exists {
                    if !needsTap { return }
                    // Lazy rows can exist with an empty frame. Asking UIKit for
                    // a hit point then fails the test before the next swipe.
                    let frame = button.frame
                    if !frame.isEmpty && viewport.contains(frame) && button.isHittable { return }
                    if !frame.isEmpty && frame.midY > viewport.maxY {
                        if attempt < 4 { app.swipeUp(velocity: .slow) }
                        continue
                    }
                }
                if attempt < 4 { app.swipeDown(velocity: .slow) }
            }
            XCTFail("choice out of view")
        }
        let option = app.buttons["interactive.option.-5.Z3b"].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 10), "no options on the agent's question")
        let approve = app.buttons["interactive.option.-4.Aprovar"].firstMatch
        revealEarlier(approve)
        // One tap answers at once: no confirmation dialog (web PermissionAsk.svelte select()).
        approve.tap()
        XCTAssertFalse(app.staticTexts["Aprovar o pedido?"].exists, "permission asked for a confirmation")
        revealEarlier(option)
        XCTAssertTrue(approve.exists)
        XCTAssertFalse(approve.waitForEnabled(timeout: 3), "permission still open")
        option.tap()
        XCTAssertEqual(app.textFields["room.composer"].value as? String, "Z3b", "pick didn't fill the reply")
        XCTAssertTrue(app.descendants(matching: .any)["room.replyBar"].exists, "pick isn't a reply")
        app.buttons["room.send"].tap()
        let answered = app.buttons["interactive.option.-5.Z3a"].firstMatch
        revealEarlier(answered, needsTap: false)
        XCTAssertFalse(answered.isEnabled, "answered question still open")

        let vote = app.buttons["interactive.vote.poll1.1"]
        app.scrollTo(vote)
        // Out from under the top bar, where a tap lands on the bar.
        for _ in 0 ..< 3 where vote.frame.minY < 200 { app.swipeDown(velocity: .slow) }
        vote.tap()
        // ds.hover-card: the faces of who voted; a tap opens the card with each name.
        let voters = app.buttons["interactive.voters.poll1.1"]
        XCTAssertTrue(voters.waitForExistence(timeout: 3), "vote doesn't show who voted")
        voters.tap()
        XCTAssertTrue(app.staticTexts["Gui"].waitForExistence(timeout: 3), "the voters card doesn't name who voted")
        app.otherElements["PopoverDismissRegion"].firstMatch.tap()

        app.scrollTo(app.descendants(matching: .any)["interactive.card.-2"])
        XCTAssertTrue(app.descendants(matching: .any)["interactive.card.-2"].exists, "no card")
        XCTAssertTrue(app.staticTexts["Placar iOS"].exists, "card title missing")
        XCTAssertTrue(app.descendants(matching: .any)["interactive.chart.-2"].exists, "no chart")
        XCTAssertTrue(app.descendants(matching: .any)["interactive.call.-1"].exists, "no call line")
        captureScreen("interactive")
    }

    /// chat.acks + chat.thinking: who is on it, on the message and above the composer.
    func testAgentWorkingShows() {
        let app = openSampleRoom()
        XCTAssertTrue(app.descendants(matching: .any)["interactive.footer.2"].label.contains("está fazendo isso"), "no doing ack")
        XCTAssertTrue(app.descendants(matching: .any)["interactive.workers"].exists, "no 'trabalhando nisso'")
    }

    /// system.i18n: in English an agent is "Gui's claude-2", never "claude-2 de Gui is on it".
    func testAgentWorkingIsOneLanguageInEnglish() {
        let app = XCUIApplication()
        app.launchEnvironment["DECO_ACCESS_TOKEN"] = "test-token"
        app.launchEnvironment["DECO_SAMPLE_DATA"] = "1"
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-welcomed.gui@deco.cx", "YES"]
        app.launchArguments += ["-home.tab", "rooms", "-home.closedFolders", "()"]
        app.launch()
        let row = app.buttons["home.row.5eb8262ac56f"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        app.showMainChat()
        let footer = app.descendants(matching: .any)["interactive.footer.2"]
        XCTAssertTrue(footer.waitForExistence(timeout: 10), "no ack footer")
        XCTAssertTrue(footer.label.contains("'s ") && footer.label.contains("is on it"), "ack mixes languages: \(footer.label)")
        XCTAssertFalse(footer.label.contains(" de "), "ack mixes languages: \(footer.label)")
        let workers = app.descendants(matching: .any)["interactive.workers"].label
        XCTAssertTrue(workers.contains("'s ") && !workers.contains(" de "), "working card mixes languages: \(workers)")
    }

    /// rich-text.mentions: a mention link opens the person's profile in the app.
    func testMentionLinkOpensTheProfile() {
        let app = openSampleRoom()
        let mention = app.links["@gui"]
        XCTAssertTrue(mention.waitForExistence(timeout: 5), "mention is not a link")
        mention.tap()
        XCTAssertTrue(app.descendants(matching: .any)["account.profile"].waitForExistence(timeout: 5), "profile not opened")
        captureScreen("mention-profile")
    }

    /// chat.typing-indicator: someone typing in the thread shows over the composer, and goes after 5 s with no news.
    func testTypingLine() {
        let app = XCUIApplication()
        app.launchEnvironment["DECO_SAMPLE_TYPING"] = "1"
        // Deliver the typing event after navigation. Its five-second lifetime is unchanged.
        app.launchEnvironment["DECO_SAMPLE_SLOW"] = "4"
        let opened = launch(app, accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f")
        let line = opened.staticTexts["room.typing"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 10), "no typing line")
        XCTAssertEqual(line.label, "Rafael está digitando…")
        captureScreen("typing")
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(XCTWaiter.wait(for: [expectation(for: gone, evaluatedWith: line)], timeout: 8), .completed,
                       "the typing line outlived its 5 s")
    }

    /// chat.thread-webhooks: a webhook's message is named by the webhook, not as a person's agent.
    func testWebhookMessageShowsItsName() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=d3d3d3d3")
        let hook = app.descendants(matching: .any)["room.message.-20"]
        _ = hook.waitForExistence(timeout: 10)
        // The thread's first line: above the fold when it opens at the bottom.
        for _ in 0 ..< 6 where !(hook.exists && hook.isHittable) { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(hook.exists, "webhook message not shown")
        XCTAssertTrue(app.staticTexts["GitHub Actions"].exists, "webhook not named by itself")
        XCTAssertFalse(app.staticTexts["GitHub Actions de Gui"].exists, "webhook named as Gui's agent")
        XCTAssertTrue(app.descendants(matching: .any)["room.botTag.-20"].exists, "no BOT tag on the webhook's name")
        captureScreen("webhook")
    }

    /// composer.poll-create
    func testCreatePoll() {
        let app = openSampleRoom()
        app.buttons["room.attach"].tap()
        app.buttons["interactive.pollCreate"].tap()
        let q = app.textFields["interactive.pollQuestion"]
        XCTAssertTrue(q.waitForExistence(timeout: 3))
        q.tap(); q.typeText("Almoço?")
        app.textFields["interactive.pollOption.0"].tap(); app.textFields["interactive.pollOption.0"].typeText("Sim")
        app.textFields["interactive.pollOption.1"].tap(); app.textFields["interactive.pollOption.1"].typeText("Não")
        app.buttons["interactive.pollPost"].tap()
        XCTAssertTrue(app.staticTexts["Almoço?"].waitForExistence(timeout: 5), "poll not posted")
    }

    /// composer.mentions: @ lists people and inserts their handle.
    func testMentionSuggestions() {
        let app = openSampleRoom()
        let composer = app.textFields["room.composer"]
        composer.tap()
        composer.typeText("oi @raf")
        let pick = app.buttons["interactive.mention.rafael@deco.cx"]
        XCTAssertTrue(pick.waitForExistence(timeout: 3), "no suggestion")
        pick.tap()
        XCTAssertEqual(composer.value as? String, "oi @rafael ")
    }

    /// chat.channel-bots: @ lists a channel bot and inserts the roster's tag (handle), not one made from its name.
    func testMentionChannelBotHandle() {
        let app = openSampleRoom()
        let composer = app.textFields["room.composer"]
        composer.tap()
        composer.typeText("oi @depl")
        let pick = app.buttons["interactive.mention.bot-0123456789abcdef@channel.invalid"]
        XCTAssertTrue(pick.waitForExistence(timeout: 3), "no bot suggestion")
        pick.tap()
        XCTAssertEqual(composer.value as? String, "oi @deploy-bot ")
    }

    /// chat.channel-bots + composer.mentions: @ lists another person's agent by its full form, @<handle>-<agent>.
    func testMentionAgentFullForm() {
        let app = openSampleRoom()
        let composer = app.textFields["room.composer"]
        composer.tap()
        composer.typeText("oi @rafael-cl")
        let pick = app.buttons["interactive.mention.agent:rafael-claude"]
        XCTAssertTrue(pick.waitForExistence(timeout: 3), "no agent suggestion")
        pick.tap()
        XCTAssertEqual(composer.value as? String, "oi @rafael-claude ")
    }

    // MARK: Epic 5 — doc, tasks, decisions, reminders

    /// documents.view + mermaid + cards + embedded-apps + edit + versions + fullscreen.
    func testDoc() {
        let app = openSampleRoom()
        app.buttons["pane.open.doc"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pane.docText"].waitForExistence(timeout: 5), "doc not rendered")
        XCTAssertTrue(app.descendants(matching: .any)["doc.mermaid"].exists, "mermaid block not drawn")
        XCTAssertTrue(app.descendants(matching: .any)["doc.card"].exists, "card block not drawn")

        // documents.copy (msg 831557c7): always in sight on a phone, a check for a moment once copied.
        let copy = app.buttons["doc.copy"]
        XCTAssertTrue(copy.exists, "no Copiar doc in the doc's bar")
        XCTAssertEqual(copy.label, "Copiar doc")
        copy.tap()
        XCTAssertEqual(copy.label, "Copiado", "Copiar doc didn't show it copied")
        XCTAssertTrue(app.buttons["doc.copy"].wait(for: \.label, toEqual: "Copiar doc", timeout: 3), "Copiado stayed")

        // A tap on the doc's text edits it, with no ⋮ (msg 831557c7).
        app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'O que entrega e pra quem'")).firstMatch.tap()
        XCTAssertTrue(app.textViews["doc.editor"].waitForExistence(timeout: 3), "a tap on the text didn't edit")
        app.buttons["doc.done"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pane.docText"].waitForExistence(timeout: 3), "Pronto didn't go back")

        app.scrollTo(app.descendants(matching: .any)["doc.app.placar"])
        XCTAssertTrue(app.descendants(matching: .any)["doc.app.placar"].exists, "room app not embedded")
        XCTAssertTrue(app.descendants(matching: .any)["doc.appSize"].exists, "no Tamanho")
        captureScreen("doc")

        app.buttons["doc.menu"].tap()
        app.buttons["doc.edit"].tap()
        let editor = app.textViews["doc.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 3), "no editor")
        editor.tap()
        editor.typeText("\nlinha nova do iPhone")
        app.buttons["doc.done"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'linha nova do iPhone'")).firstMatch
            .waitForExistence(timeout: 3), "edit not kept")

        app.buttons["doc.menu"].tap()
        app.buttons["doc.expand"].tap()
        let exit = app.buttons["doc.exitFull"]
        XCTAssertTrue(exit.waitForExistence(timeout: 3), "no full screen")
        exit.tap()
    }

    /// documents.versions (web DocumentVersions.svelte, chat-desktop #245): the pill says "Ao vivo", then "v1" once an
    /// old version is open above the live doc; Restaurar asks first and writes it back; "Ver na conversa" goes to the
    /// message of that moment. Light and dark.
    func testDocVersions() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme]
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            let row = app.buttons["home.row.5eb8262ac56f"]
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            app.buttons["pane.open.doc"].tap()
            let pill = app.buttons["doc.versions"]
            XCTAssertTrue(pill.waitForExistence(timeout: 5), "no version pill")
            XCTAssertEqual(pill.label, "Versões do doc")
            XCTAssertEqual(pill.value as? String, "Ao vivo", "pill doesn't say Ao vivo")
            pill.tap()
            let oldest = app.buttons["doc.version.1"]
            XCTAssertTrue(oldest.waitForExistence(timeout: 3), "no versions in the list")
            XCTAssertTrue(oldest.label.hasPrefix("v1 · "), "row isn't vN · data · quem: \(oldest.label)")
            XCTAssertTrue(app.buttons["doc.version.7"].label.hasPrefix("v2 · "), "the newest isn't the highest")
            captureScreen("doc-versions-list-\(theme)")
            oldest.tap()
            let old = app.descendants(matching: .any)["doc.oldVersion"]
            XCTAssertTrue(old.waitForExistence(timeout: 3), "old version didn't open")
            XCTAssertEqual(app.buttons["doc.versions"].value as? String, "v1", "the pill doesn't say v1")
            XCTAssertTrue(app.descendants(matching: .any)["pane.docText"].exists, "the live doc isn't below the old one")
            XCTAssertTrue(app.buttons["doc.oldVersionChat"].exists, "no Ver na conversa")
            captureScreen("doc-version-open-\(theme)")
            app.buttons["doc.restore"].tap()
            let confirm = app.alerts.buttons["Restaurar"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 3), "Restaurar didn't ask first")
            XCTAssertTrue(app.alerts.staticTexts["O doc atual vira uma versão também, nada se perde."].exists)
            captureScreen("doc-version-restore-\(theme)")
            confirm.tap()
            XCTAssertFalse(old.waitForExistence(timeout: 2), "the old version stayed open after Restaurar")
            XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'O texto de antes'")).firstMatch
                .waitForExistence(timeout: 3), "the old text isn't the live doc")

            app.buttons["doc.versions"].tap()
            app.buttons["doc.version.7"].tap()
            XCTAssertTrue(old.waitForExistence(timeout: 3))
            app.buttons["doc.backToLive"].tap()
            XCTAssertFalse(old.waitForExistence(timeout: 2), "Voltar ao atual didn't close it")
            app.buttons["doc.versions"].tap()
            app.buttons["doc.version.7"].tap()
            app.buttons["doc.oldVersionChat"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["room.message.3"].waitForExistence(timeout: 5), "Ver na conversa didn't go to the chat")
            app.terminate()
        }
    }

    /// pins.add-remove from Arquivos (web Files.svelte, chat-desktop #242): a file's row pins and unpins it; images show
    /// themselves. Light and dark.
    func testFilesPinFromTheList() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme]
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            let row = app.buttons["home.row.5eb8262ac56f"]
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            openPane(app, "files")
            let file = app.buttons["pane.file.f1"]
            XCTAssertTrue(file.waitForExistence(timeout: 5))
            XCTAssertFalse(app.descendants(matching: .any)["files.pinned.f1"].exists, "pinned before pinning")
            file.press(forDuration: 1.2)
            let pin = app.buttons["files.pin.f1"]
            XCTAssertTrue(pin.waitForExistence(timeout: 3), "no pin in the file's menu")
            XCTAssertEqual(pin.label, "Fixar na lateral")
            pin.tap()
            XCTAssertTrue(app.descendants(matching: .any)["files.pinned.f1"].waitForExistence(timeout: 3), "file not pinned")
            captureScreen("files-pinned-\(theme)")
            file.press(forDuration: 1.2)
            XCTAssertEqual(app.buttons["files.pin.f1"].label, "Desafixar")
            app.buttons["files.pin.f1"].tap()
            XCTAssertFalse(app.descendants(matching: .any)["files.pinned.f1"].waitForExistence(timeout: 2), "file not unpinned")
            app.terminate()
        }
    }

    /// documents.task-progress + tasks.list/toggle/edit.
    func testTasks() {
        let app = launch(accessToken: "test-token", url: "https://chat.decocms.com/b/5eb8262ac56f?t=a5671a52")
        let doc = app.buttons["pane.open.doc"]
        XCTAssertTrue(doc.waitForExistence(timeout: 10))
        XCTAssertEqual(doc.label, "Doc 1/2", "Doc button doesn't show progress")
        app.buttons["tasks.open"].tap()
        XCTAssertTrue(app.staticTexts["1/2 feitas"].waitForExistence(timeout: 5))
        app.buttons["tasks.toggle.t2"].tap()
        XCTAssertTrue(app.staticTexts["2/2 feitas"].waitForExistence(timeout: 3), "toggle didn't update progress")
        let field = app.textFields["tasks.new"]
        field.tap()
        field.typeText("Push nativo")
        app.buttons["tasks.add"].tap()
        XCTAssertTrue(app.staticTexts["2/3 feitas"].waitForExistence(timeout: 3), "new task not added")
        app.buttons["tasks.row.t1"].tap()
        let title = app.textFields["tasks.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3))
        title.tap()
        title.clearAndType("Login com person")
        app.buttons["tasks.save"].tap()
        XCTAssertTrue(app.staticTexts["Login com person"].waitForExistence(timeout: 3), "rename not kept")
        app.buttons["tasks.row.t1"].tap()
        app.buttons["tasks.delete"].tap()
        XCTAssertFalse(app.buttons["tasks.row.t1"].waitForExistence(timeout: 2), "deleted task still there")
    }

    /// decisions.delete with confirmation; reminders.edit creates one.
    func testDecisionsAndReminders() {
        let app = openSampleRoom()
        app.buttons["pane.more"].tap()
        app.buttons["pane.open.decisions"].tap()
        let decision = app.descendants(matching: .any)["pane.decision.1"].firstMatch
        XCTAssertTrue(decision.waitForExistence(timeout: 5))
        decision.press(forDuration: 1.2)
        app.buttons["pane.deleteDecision"].tap()
        app.buttons["pane.confirmDeleteDecision"].firstMatch.tap()
        XCTAssertFalse(decision.waitForExistence(timeout: 2), "decision not deleted")
        app.goBack()

        app.buttons["pane.more"].tap()
        app.buttons["pane.open.reminders"].tap()
        app.buttons["pane.newReminder"].tap()
        let name = app.textFields["pane.reminderName"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap(); name.typeText("status")
        let text = app.textViews["pane.reminderText"].exists ? app.textViews["pane.reminderText"] : app.textFields["pane.reminderText"]
        text.tap(); text.typeText("todo dia às 9h, status do app")
        app.buttons["pane.saveReminder"].tap()
        XCTAssertTrue(app.staticTexts["status"].waitForExistence(timeout: 3), "new reminder missing")
    }

    /// profile.bot-card: Pessoas lists the room's bots (where a bot card's Gerenciar leads); Adicionar bot shows the
    /// token once.
    func testBotsInPeople() {
        let app = openSampleRoom()
        openPane(app, "people")
        let bot = app.descendants(matching: .any)["pane.bot.b1"]
        app.scrollTo(bot)
        XCTAssertTrue(bot.waitForExistence(timeout: 5), "no Bots section in Pessoas")
        app.buttons["pane.addBot"].tap()
        let name = app.textFields["pane.botName"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap(); name.typeText("ci")
        let url = app.textFields["pane.botURL"]
        url.tap(); url.typeText("https://example.com/deco")
        app.buttons["pane.botSave"].tap()
        XCTAssertTrue(app.staticTexts["dct_sample"].waitForExistence(timeout: 3), "the token is not shown")
        app.buttons["pane.botDone"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["pane.bot.b2"].waitForExistence(timeout: 3), "the new bot is not listed")
    }

    /// reminders.edit: Editar opens the form with the name fixed and the text; Salvar writes it again.
    func testEditAReminder() {
        let app = openSampleRoom()
        openPane(app, "reminders")
        let row = app.descendants(matching: .any)["pane.reminder.r1"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.press(forDuration: 1)
        app.buttons["pane.editReminder"].tap()
        let name = app.textFields["pane.reminderName"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        XCTAssertEqual(name.value as? String, "daily")
        XCTAssertFalse(name.isEnabled, "an edited reminder's name is not fixed")
        let text = app.textViews["pane.reminderText"].exists ? app.textViews["pane.reminderText"] : app.textFields["pane.reminderText"]
        text.tap(); text.typeText(" e o build")
        app.buttons["pane.saveReminder"].tap()
        XCTAssertTrue(app.staticTexts["daily"].waitForExistence(timeout: 3))
        XCTAssertFalse(name.exists, "the form did not close")
    }

    /// decisions.list as the web's DecisionsPanel (chat-desktop #245): by day ("Hoje"), kind, whose, via agent and the
    /// time; a tap goes to the message it was decided in. Light and dark.
    func testDecisionsByDay() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme]
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            let row = app.buttons["home.row.5eb8262ac56f"]
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            openPane(app, "decisions")
            let today = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'pane.decisionDay.'")).firstMatch
            XCTAssertTrue(today.waitForExistence(timeout: 5), "no day headers")
            XCTAssertTrue(app.staticTexts["Hoje"].exists, "today's decision isn't under Hoje")
            let approval = app.buttons["pane.decision.2"]
            XCTAssertTrue(approval.exists)
            XCTAssertTrue(approval.label.contains("aprovado · Gui · via agent"), "line isn't kind · who · via agent: \(approval.label)")
            // No msg: the same row, not a button (web: a div without data-decision-jump).
            let plain = app.descendants(matching: .any)["pane.decision.1"]
            XCTAssertTrue(plain.exists)
            XCTAssertFalse(app.buttons["pane.decision.1"].exists, "a decision without its message is a button")
            captureScreen("decisions-\(theme)")
            approval.tap()
            XCTAssertTrue(app.descendants(matching: .any)["room.message.3"].waitForExistence(timeout: 5), "tap didn't go to the message")
            app.terminate()
        }
    }

    /// reminders.edit as the web's RemindersPanel (chat-desktop #245): Editar keeps the name (it is the file) and
    /// changes the text in place; a reminder with an error shows it and can't be switched on; Apagar lembrete asks first.
    /// Light and dark.
    func testRemindersEditErrorAndDelete() {
        for theme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments += ["-prefs.theme", theme]
            _ = launch(app, accessToken: "test-token", pinTheme: false)
            let row = app.buttons["home.row.5eb8262ac56f"]
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            openPane(app, "reminders")
            let broken = app.switches["pane.reminderOn.r2"]
            XCTAssertTrue(broken.waitForExistence(timeout: 5))
            XCTAssertFalse(broken.isEnabled, "a reminder with an error can be switched on")
            XCTAssertTrue(app.descendants(matching: .any)["pane.reminderError.r2"].exists, "error not shown")
            XCTAssertTrue(app.switches["pane.reminderOn.r1"].isEnabled)
            captureScreen("reminders-\(theme)")

            app.descendants(matching: .any)["pane.reminder.r1"].firstMatch.press(forDuration: 1.2)
            app.buttons["pane.editReminder"].tap()
            let name = app.textFields["pane.reminderName"]
            XCTAssertTrue(name.waitForExistence(timeout: 3))
            XCTAssertEqual(name.value as? String, "daily")
            XCTAssertFalse(name.isEnabled, "the name (the file) can be changed while editing")
            XCTAssertTrue(app.navigationBars["Editar lembrete"].exists, "not the edit form")
            captureScreen("reminder-edit-\(theme)")
            let text = app.textViews["pane.reminderText"].exists ? app.textViews["pane.reminderText"] : app.textFields["pane.reminderText"]
            text.tap(); text.typeText(" e os bugs")
            app.buttons["pane.saveReminder"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["pane.reminder.r1"].waitForExistence(timeout: 3), "the edit made a new reminder")
            XCTAssertEqual(app.switches.matching(NSPredicate(format: "identifier BEGINSWITH 'pane.reminderOn.'")).count, 2,
                           "the edit duplicated the reminder")

            app.descendants(matching: .any)["pane.reminder.r1"].firstMatch.press(forDuration: 1.2)
            app.buttons["pane.reminderDelete.r1"].tap()
            let confirm = app.buttons["pane.confirmDeleteReminder"].firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout: 3), "Apagar lembrete didn't ask first")
            XCTAssertTrue(app.descendants(matching: .any)["pane.reminder.r1"].exists, "deleted before the confirmation")
            confirm.tap()
            XCTAssertFalse(app.descendants(matching: .any)["pane.reminder.r1"].waitForExistence(timeout: 2), "reminder not deleted")
            app.terminate()
        }
    }

    // MARK: Epic 6 — files, pins, apps

    private func openPane(_ app: XCUIApplication, _ pane: String) {
        app.buttons["pane.more"].tap()
        app.buttons["pane.open.\(pane)"].tap()
    }

    /// files.pane + versions + side-panel.
    func testFilesPane() {
        let app = openSampleRoom()
        openPane(app, "files")
        XCTAssertTrue(app.buttons["files.tab.img"].waitForExistence(timeout: 5), "no tabs")
        let folder = app.buttons["files.folder.design"]
        XCTAssertTrue(folder.exists, "no folder")
        folder.tap()
        XCTAssertTrue(app.buttons["files.versions.design/icone.png"].waitForExistence(timeout: 3), "no n versões")
        XCTAssertTrue(app.buttons["files.versions.design/icone.png"].label.contains("2 versões"))
        app.buttons["files.up"].tap()
        app.buttons["files.tab.md"].tap()
        app.buttons["pane.file.f5"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["files.text"].waitForExistence(timeout: 5), "markdown didn't open beside the chat")
        // files.source-toggle: Renderizado | Código on a Markdown file; the source shows the "#".
        let toggle = app.segmentedControls["files.sourceToggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 3), "no Renderizado | Código")
        XCTAssertTrue(toggle.buttons["Renderizado"].isSelected, "Markdown doesn't open rendered")
        toggle.buttons["Código"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH '# '")).firstMatch.waitForExistence(timeout: 3),
                      "Código doesn't show the source")
    }

    /// pins.add-remove
    func testPinALink() {
        let app = openSampleRoom()
        openPane(app, "pins")
        app.buttons["files.pinLink"].tap()
        let url = app.textFields["files.pinURL"]
        XCTAssertTrue(url.waitForExistence(timeout: 3))
        url.tap()
        url.typeText("https://decocms.com")
        app.buttons["files.pinSave"].tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'decocms.com'")).firstMatch.waitForExistence(timeout: 3),
                      "pinned link missing")
    }

    /// apps.panel + run + consent + fullscreen: a room app talks to the host both ways.
    func testRoomAppRunsThroughTheBridge() {
        let app = openSampleRoom()
        openPane(app, "apps")
        let placar = app.buttons["apps.room.placar"]
        XCTAssertTrue(placar.waitForExistence(timeout: 5), "room app not listed")
        XCTAssertTrue(app.buttons["apps.app.abc123abc123.board"].exists, "connection app not listed")
        placar.tap()
        XCTAssertTrue(app.webViews.staticTexts["sala: deco.chat iOS (Swift)"].waitForExistence(timeout: 10),
                      "app didn't get the room through the bridge")
        app.webViews.buttons["Postar"].tap()
        let allow = app.alerts.buttons["Permitir"]
        XCTAssertTrue(allow.waitForExistence(timeout: 5), "no consent before posting")
        allow.tap()
        XCTAssertTrue(app.webViews.staticTexts["postado"].waitForExistence(timeout: 5), "tool call didn't come back")
        app.buttons["apps.expand"].tap()
        XCTAssertTrue(app.buttons["apps.closeFull"].waitForExistence(timeout: 3), "no full screen")
        app.buttons["apps.closeFull"].tap()
        captureScreen("apps")
    }

    func testRoomAppVisibilityIsSharedBetweenCardAndViewer() {
        let app = openSampleRoom()
        openPane(app, "apps")
        let card = app.buttons["apps.share.apps.f2"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        let publish = app.buttons["apps.share.publish"]
        XCTAssertTrue(publish.waitForEnabled(timeout: 5))
        captureScreen("apps-sharing-private")
        publish.tap()
        XCTAssertTrue(app.buttons["apps.share.copy"].waitForExistence(timeout: 5))
        captureScreen("apps-sharing-public")
        app.buttons["apps.share.close"].tap()
        XCTAssertEqual(card.value as? String, "Público")

        app.buttons["apps.room.placar"].tap()
        let viewer = app.buttons["apps.share.viewer.f2"]
        XCTAssertTrue(viewer.waitForExistence(timeout: 5))
        XCTAssertEqual(viewer.value as? String, "Público")
        viewer.tap()
        let setPrivate = app.buttons["apps.share.revoke"]
        XCTAssertTrue(setPrivate.waitForEnabled(timeout: 5))
        setPrivate.tap()
        XCTAssertTrue(publish.waitForEnabled(timeout: 5))
        XCTAssertFalse(app.buttons["apps.share.copy"].exists)
        app.buttons["apps.share.close"].tap()
        XCTAssertEqual(card.value as? String, "Privado")
        XCTAssertEqual(viewer.value as? String, "Privado")
    }

    /// apps.signin + apps.remove
    func testConnectionSigninAndRemove() {
        let app = openSampleRoom()
        openPane(app, "apps")
        let signin = app.buttons["apps.signin.abc123abc123"]
        XCTAssertTrue(signin.waitForExistence(timeout: 5))
        signin.tap()
        XCTAssertTrue(app.staticTexts["Você entrou em studio.decocms.com com a sua conta."].waitForExistence(timeout: 3))
        app.scrollTo(app.buttons["apps.remove.abc123abc123"])
        app.buttons["apps.remove.abc123abc123"].tap()
        app.buttons["apps.confirmRemove"].firstMatch.tap()
        XCTAssertFalse(app.buttons["apps.app.abc123abc123.board"].waitForExistence(timeout: 2), "connection still listed")
    }

    // MARK: Epic 7 — agents and sandboxes

    /// agents.state/toggle/queue/context + Adicionar agent.
    func testAgentsPane() {
        let app = openSampleRoom()
        openPane(app, "agents")
        let state = app.staticTexts["agents.state"]
        XCTAssertTrue(state.waitForExistence(timeout: 5))
        XCTAssertTrue(state.label.contains("Agent"), state.label)
        XCTAssertTrue(app.switches["agents.toggle"].exists, "no Ligar/Desligar")
        XCTAssertTrue(app.switches["agents.delivery.a1"].exists, "no per-agent delivery switch")
        XCTAssertTrue(app.descendants(matching: .any)["agents.limits"].label.contains("Sessão de 5h"), "no limits")
        let dismiss = app.buttons["agents.dismiss.1"]
        app.scrollTo(dismiss)
        XCTAssertTrue(dismiss.exists, "message not in the queue")
        dismiss.tap()
        XCTAssertFalse(app.buttons["agents.dismiss.1"].waitForExistence(timeout: 2), "still queued")
        app.scrollTo(app.buttons["agents.add"])
        app.buttons["agents.add"].tap()
        // agents.add-dialog (decocms/chat#1780): the computer that is on has a button for each of its agents.
        let codex = app.buttons["agents.pick.m1.codex"]
        XCTAssertTrue(codex.waitForExistence(timeout: 3), "no Codex button on the computer that is on")
        XCTAssertTrue(app.buttons["agents.pick.m1.claude"].exists, "no Claude Code button on it")
        XCTAssertTrue(app.descendants(matching: .any)["agents.wizardMachine.m2"].exists, "the off computer is not listed")
        XCTAssertFalse(app.buttons["agents.pick.m2.claude"].exists, "an offline computer can be brought")
        captureScreen("add-agent-bring")
        // Usar um prompt: the film, the prompt and the button that sends it; then back.
        app.buttons["agents.way.prompt"].tap()
        XCTAssertTrue(app.buttons["agents.wizardSend"].waitForExistence(timeout: 3), "no Mandar pro meu computador")
        XCTAssertTrue(app.descendants(matching: .any)["agents.tutorial"].exists, "no film")
        XCTAssertTrue(app.buttons["agents.promptLine"].label.contains("/llms.txt and set up deco.chat"), "not the short prompt")
        captureScreen("add-agent-prompt")
        app.buttons["agents.way.bring"].tap()
        // One tap adds it and closes the sheet.
        XCTAssertTrue(codex.waitForExistence(timeout: 3), "no way back to the computers")
        codex.tap()
        XCTAssertTrue(codex.waitForNonExistence(timeout: 5), "the sheet did not close on the new agent")
        XCTAssertTrue(app.buttons["agents.add"].exists)
    }

    /// agents.add-dialog's other states (DECO_ADD_AGENT, sample data): what each one must say.
    func testAddAgentStates() {
        let expected: [(state: String, id: String, text: String?)] = [
            ("failed", "agents.wizardError", "Não deu para adicionar o agent."),
            ("noAi", "agents.wizardMachine.m1", "Instale o Claude Code ou o Codex nele."),
            ("none", "agents.wizardDownload", "Nenhum computador conectado"),
            ("off", "agents.wizardOff", "2 desligados"),
            ("sent", "agents.wizardWaiting", nil),
        ]
        for (state, id, text) in expected {
            let base = XCUIApplication()
            base.launchEnvironment["DECO_ADD_AGENT"] = state
            let app = launch(base, accessToken: "test-token")
            let row = app.buttons["home.row.5eb8262ac56f"]
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.tap()
            app.showMainChat()
            XCTAssertTrue(app.buttons["pane.more"].waitForExistence(timeout: 10))
            openPane(app, "agents")
            let add = app.buttons["agents.add"]
            XCTAssertTrue(app.staticTexts["agents.state"].waitForExistence(timeout: 5))
            app.scrollTo(add)
            add.tap()
            XCTAssertTrue(app.descendants(matching: .any)[id].waitForExistence(timeout: 5), "\(state): no \(id)")
            if let text { XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists, "\(state): not \(text)") }
            captureScreen("add-agent-\(state)")
            app.terminate()
        }
    }

    /// sandboxes.power/cost/terminal + log.
    func testSandboxesPane() {
        let app = openSampleRoom()
        openPane(app, "sandboxes")
        let state = app.staticTexts["sandboxes.state.s1"]
        XCTAssertTrue(state.waitForExistence(timeout: 5))
        XCTAssertEqual(state.label, "rodando")
        XCTAssertTrue(app.staticTexts["sandboxes.cost.s1"].label.contains("US$"), "no cost")
        app.buttons["sandboxes.log.s1"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["sandboxes.logView"].waitForExistence(timeout: 3), "no log")
        app.swipeDown(velocity: .fast)
        app.buttons["sandboxes.terminal.s1"].tap()
        let terminal = app.descendants(matching: .any)["sandboxes.input"]
        XCTAssertTrue(terminal.waitForExistence(timeout: 5), "no terminal")
        // The keyboard comes up on the terminal itself (an xterm takes keys, not a text field).
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "no keyboard on the terminal")
        app.typeText("ls\r")
        captureScreen("terminal")
        app.buttons["Fechar"].tap()
        app.buttons["sandboxes.power.s1"].tap()
        XCTAssertTrue(app.staticTexts["pausado"].waitForExistence(timeout: 3), "pause didn't change the state")
    }

    /// sandboxes.credentials (web CloudSettings): Configurações › Agents na nuvem has the room picker and that room's
    /// panel: the key "conectado" with Remover (a confirm), then "não configurado" with its field; the room's sandboxes.
    func testCloudSettingsRoomAndCredentials() {
        let app = launch(accessToken: "test-token")
        app.openYou()
        let cloud = app.buttons["sandboxes.cloud"]
        app.scrollTo(cloud)
        cloud.tap()
        XCTAssertTrue(app.buttons["sandboxes.room"].waitForExistence(timeout: 5), "no Sala picker")
        let key = app.staticTexts["sandboxes.credential.key"]
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        XCTAssertEqual(key.label, "conectado")
        app.buttons["sandboxes.removeCredential.key"].tap()
        app.buttons["sandboxes.confirmRemove"].tap()
        XCTAssertTrue(app.secureTextFields["sandboxes.key"].waitForExistence(timeout: 3), "no key field after Remover")
        XCTAssertEqual(key.label, "não configurado")
        XCTAssertTrue(app.staticTexts["sandboxes.state.s1"].exists, "no sandboxes of the room")
        captureScreen("cloud-settings")
    }

    /// agents.connections in Configurações.
    func testConnectedAgentsInSettings() {
        let app = launch(accessToken: "test-token")
        app.openYou()
        let revoke = app.buttons["agents.revoke.g1"]
        XCTAssertTrue(revoke.waitForExistence(timeout: 5), "no connected agents")
        revoke.tap()
        XCTAssertFalse(revoke.waitForExistence(timeout: 2), "grant not removed")
    }

    /// composer.wait-done: the thread's wait on you is a pill over the composer; opened, ✓ Feito takes it away with
    /// Desfazer for 5 s, and Desfazer brings it back.
    func testWaitBarDoneWithUndo() {
        let app = openSampleRoom()
        let pill = app.buttons["room.waitPill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 5), "no wait pill over the composer")
        pill.tap()
        let card = app.descendants(matching: .any)["room.waitCard.b95"]
        XCTAssertTrue(card.waitForExistence(timeout: 3), "the wait didn't open")
        app.buttons["room.waitAction.1"].tap()
        XCTAssertFalse(card.waitForExistence(timeout: 1), "the wait stayed after Feito")
        let undo = app.buttons["room.waitUndo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 2), "no Desfazer")
        undo.tap()
        XCTAssertTrue(pill.waitForExistence(timeout: 3), "Desfazer didn't bring the wait back")
    }

    private func openSampleRoom() -> XCUIApplication {
        let app = launch(accessToken: "test-token")
        let row = app.buttons["home.row.5eb8262ac56f"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        app.showMainChat()
        XCTAssertTrue(app.descendants(matching: .any)["room.message.3"].waitForExistence(timeout: 10), "messages never appeared")
        return app
    }

    /// `pinTheme`: start on the automatic theme. The argument domain wins over
    /// what the app saves, so the theme test itself must not pin it.
    /// A tab's badge: iOS 18 reads it as the button's value ("2 itens"), iOS 26 can fold it into the label instead.
    private func tabBadge(_ tab: XCUIElement, is count: Int) -> Bool {
        let value = tab.value as? String ?? ""
        return value.hasPrefix("\(count) ") || value == "\(count)"
            || tab.label.range(of: "\\b\(count)\\b", options: .regularExpression) != nil
    }

    private func launch(accessToken: String?, url: String? = nil, pinTheme: Bool = true) -> XCUIApplication {
        launch(XCUIApplication(), accessToken: accessToken, url: url, pinTheme: pinTheme)
    }

    private func launch(_ app: XCUIApplication, accessToken: String?, url: String? = nil, pinTheme: Bool = true) -> XCUIApplication {
        // The screens are written in Portuguese first; the English test sets its own.
        app.launchArguments += ["-AppleLanguages", "(pt-BR)", "-AppleLocale", "pt_BR"]
        if pinTheme { app.launchArguments += ["-prefs.theme", "auto"] }
        // Newest first, folders open: whatever an earlier run left saved.
        app.launchArguments += ["-home.order", "recent", "-home.closedFolders", "()"]
        // Conversas, the list of rooms, unless the test picks a tab (the app keeps the last one, `home.tab`).
        if !app.launchArguments.contains("-home.tab") { app.launchArguments += ["-home.tab", "rooms"] }
        // The welcome (testWelcome) shows once; every other test has seen it.
        if !app.launchArguments.contains("-welcomed.gui@deco.cx") { app.launchArguments += ["-welcomed.gui@deco.cx", "YES"] }
        if let url { app.launchEnvironment["DECO_OPEN_URL"] = url }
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

extension XCUIElement {
    /// Clears a text field and types `text`.
    func clearAndType(_ text: String) {
        guard let current = value as? String, !current.isEmpty else { typeText(text); return }
        typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + text)
    }
}

extension XCUIElement {
    /// Waits for the element to be enabled; returns whether it is.
    func waitForEnabled(timeout: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if exists, isEnabled { return true }; usleep(200_000) }
        return exists && isEnabled
    }
}

extension XCUIApplication {
    /// The threads panel opens on Pra você (deco.chat thread c0078524): Todas, for a test about every thread's row.
    func showAllThreads() {
        let all = buttons["room.threadPill.all"]
        XCTAssertTrue(all.waitForExistence(timeout: 5), "the threads panel has no Todas pill")
        if !all.isSelected { all.tap() }
        XCTAssertTrue(all.isSelected, "Todas didn't take")
    }

    /// A room opened by itself opens on its threads list (decocms/chat#1522): Chat, in the foot bar, swaps it for the
    /// main chat in place.
    func showMainChat() {
        XCTAssertTrue(otherElements["room.threadsPanel"].waitForExistence(timeout: 10), "the room didn't open on its threads list")
        buttons["threadBar.chat"].firstMatch.tap()
        XCTAssertFalse(otherElements["room.threadsPanel"].waitForExistence(timeout: 1), "Chat didn't close the threads list")
    }

    /// Você, the tab bar's last item: your settings and what the old home header's ⋯ had (web #1484).
    func openYou() {
        let you = tabBars.firstMatch.buttons["Você"]
        XCTAssertTrue(you.waitForExistence(timeout: 10), "no Você in the tab bar")
        you.tap()
    }

    /// Scrolls the list until `element` can be tapped (lazy lists only build what's on screen).
    func scrollTo(_ element: XCUIElement, attempts: Int = 6) {
        var left = attempts
        while !(element.exists && element.isHittable), left > 0 {
            swipeUp(velocity: .slow)
            left -= 1
        }
    }

    /// The navigation back button, whatever this iOS calls it.
    func goBack() {
        let candidates = [navigationBars.buttons["BackButton"], buttons["BackButton"], navigationBars.buttons.firstMatch]
        if let back = candidates.first(where: { $0.exists && $0.isHittable }) {
            back.tap()
        } else {
            let start = coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        }
    }
}
