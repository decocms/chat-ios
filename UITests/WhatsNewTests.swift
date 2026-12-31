import XCTest

/// home.update-notes on a phone: what "O que há de novo" lists (App/Core/WhatsNew.swift; web releaseNotes.ts
/// `itemsAfter` with nothing seen; Android WhatsNewTest).
final class WhatsNewTests: XCTestCase {
    private let json = #"""
    {"version":"1.11.227","tag":"v1.11.227","assets":{},"notes":[
      {"version":"1.11.9","pt":["Antiga"],"en":["Old"],"phone":[true]},
      {"version":"1.11.10","pt":["Salas leves","Menos CPU","Salas leves"],"en":["Light rooms"],
       "pt_desc":["Milhares de threads sem travar.",""],"en_desc":["Thousands of threads, smooth."],"phone":[true,true,true]}
    ]}
    """#

    private func release() throws -> AppRelease { try JSONDecoder().decode(AppRelease.self, from: Data(json.utf8)) }

    func testTheNewestVersionByNumberWithItsSentences() throws {
        let content = try XCTUnwrap(WhatsNew.content(try release(), english: false))
        XCTAssertEqual(content.version, "1.11.10", "1.11.10 is newer than 1.11.9 by number, not by text")
        XCTAssertEqual(content.items, [.init(title: "Salas leves", desc: "Milhares de threads sem travar."),
                                       .init(title: "Menos CPU", desc: "")])
    }

    func testEnglishWhenThePhoneIsAndTheNotesHaveIt() throws {
        XCTAssertEqual(WhatsNew.content(try release(), english: true)?.items,
                       [.init(title: "Light rooms", desc: "Thousands of threads, smooth.")])
        let ptOnly = AppRelease(version: "2.0.0", notes: [.init(version: "2.0.0", pt: ["Só em português"], en: [], phone: [true])])
        XCTAssertEqual(WhatsNew.content(ptOnly, english: true)?.items.first?.title, "Só em português")
    }

    func testNothingWithoutNotes() throws {
        XCTAssertNil(WhatsNew.content(nil, english: false))
        let bare = try JSONDecoder().decode(AppRelease.self, from: Data(#"{"version":"1.0.0","tag":"t","assets":{}}"#.utf8))
        XCTAssertNil(WhatsNew.content(bare, english: false))
        XCTAssertNil(WhatsNew.content(AppRelease(version: "2", notes: [.init(version: "2", pt: [" "], en: [], phone: [true])]), english: false))
    }

    /// The notes are the desktop's: a phone lists only the lines marked for it, each with its own sentence.
    func testOnlyTheLinesForPhones() throws {
        let json = #"""
        {"version":"1.11.240","notes":[{"version":"1.11.240","pt":["Links abrem no computador","Salas leves","Tecla Z"],
          "en":["Links open on the computer","Light rooms","Z key"],"pt_desc":["No Mac.","Sem travar.","No teclado."],
          "phone":[false,true]}]}
        """#
        let release = try JSONDecoder().decode(AppRelease.self, from: Data(json.utf8))
        XCTAssertEqual(WhatsNew.content(release, english: false)?.items, [.init(title: "Salas leves", desc: "Sem travar.")])
        XCTAssertEqual(WhatsNew.content(release, english: true)?.items.map(\.title), ["Light rooms"])
    }

    /// A version with nothing for phones gives way to the newest one that has something; with none, there is no news.
    func testAVersionWithNothingForPhonesIsSkipped() {
        let desktop = AppRelease.Note(version: "1.11.240", pt: ["Touch Bar"], en: [])
        let off = AppRelease.Note(version: "1.11.239", pt: ["Atalhos"], en: [], phone: [false])
        let phone = AppRelease.Note(version: "1.11.238", pt: ["Desfazer"], en: [], phone: [true])
        XCTAssertEqual(WhatsNew.content(AppRelease(version: "1.11.240", notes: [desktop, off, phone]), english: false),
                       .init(version: "1.11.238", items: [.init(title: "Desfazer", desc: "")]))
        XCTAssertNil(WhatsNew.content(AppRelease(version: "1.11.240", notes: [desktop, off]), english: false))
    }

    func testAtMostTwelve() {
        let many = AppRelease(version: "2", notes: [.init(version: "2", pt: (1 ... 20).map { "Item \($0)" }, en: [],
                                                              phone: Array(repeating: true, count: 20))])
        XCTAssertEqual(WhatsNew.content(many, english: false)?.items.count, WhatsNew.max)
    }
}
