import XCTest

/// home.update-notes on a phone: what "O que há de novo" lists (App/Core/WhatsNew.swift; web releaseNotes.ts
/// `itemsAfter` with nothing seen; Android WhatsNewTest).
final class WhatsNewTests: XCTestCase {
    private let json = #"""
    {"version":"1.11.227","tag":"v1.11.227","assets":{},"notes":[
      {"version":"1.11.9","pt":["Antiga"],"en":["Old"]},
      {"version":"1.11.10","pt":["Salas leves","Menos CPU","Salas leves"],"en":["Light rooms"],
       "pt_desc":["Milhares de threads sem travar.",""],"en_desc":["Thousands of threads, smooth."]}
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
        let ptOnly = AppRelease(version: "2.0.0", notes: [.init(version: "2.0.0", pt: ["Só em português"], en: [])])
        XCTAssertEqual(WhatsNew.content(ptOnly, english: true)?.items.first?.title, "Só em português")
    }

    func testNothingWithoutNotes() throws {
        XCTAssertNil(WhatsNew.content(nil, english: false))
        let bare = try JSONDecoder().decode(AppRelease.self, from: Data(#"{"version":"1.0.0","tag":"t","assets":{}}"#.utf8))
        XCTAssertNil(WhatsNew.content(bare, english: false))
        XCTAssertNil(WhatsNew.content(AppRelease(version: "2", notes: [.init(version: "2", pt: [" "], en: [])]), english: false))
    }

    func testAtMostTwelve() {
        let many = AppRelease(version: "2", notes: [.init(version: "2", pt: (1 ... 20).map { "Item \($0)" }, en: [])])
        XCTAssertEqual(WhatsNew.content(many, english: false)?.items.count, WhatsNew.max)
    }
}
