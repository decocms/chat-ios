@testable import Deco
import XCTest

/// room-shell.room-search: an empty search says what it searched (the same cases as web, desktop and Android).
final class RoomSearchTests: XCTestCase {
    private func catalog(_ language: String) throws -> Bundle {
        // Portuguese is the catalog's source language: it ships no pt-BR.lproj and its text is the key, which a bundle
        // without the catalog (this test bundle) gives back as is.
        if language == "pt-BR" { return Bundle(for: Self.self) }
        return try XCTUnwrap(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:)), "no \(language).lproj")
    }

    private func line(_ term: String, person: Bool = false, _ language: String = "en") throws -> String? {
        RoomSearchPane.emptyLine(term: term, person: person, bundle: try catalog(language))
    }

    func testWordsAreQuotedWithTypographicQuotes() throws {
        XCTAssertEqual(try line("boleto", "pt-BR"), "Nada encontrado para \u{201C}boleto\u{201D}")
        XCTAssertEqual(try line("boleto"), "Nothing found for \u{201C}boleto\u{201D}")
    }

    func testWordsAndAPersonAreTheWords() throws {
        XCTAssertEqual(try line("boleto", person: true, "pt-BR"), "Nada encontrado para \u{201C}boleto\u{201D}")
        XCTAssertEqual(try line("boleto", person: true), "Nothing found for \u{201C}boleto\u{201D}")
    }

    func testOnlyAPersonSaysTheRoom() throws {
        XCTAssertEqual(try line("", person: true, "pt-BR"), "Nada encontrado nesta sala")
        XCTAssertEqual(try line("", person: true), "Nothing found in this room")
        XCTAssertEqual(try line("  ", person: true), "Nothing found in this room", "blank words are no words")
    }

    /// The server leaves out one-letter words, so a person and "a" is a search for the person.
    func testAPersonAndOneLetterIsOnlyThePerson() throws {
        XCTAssertEqual(try line("a", person: true, "pt-BR"), "Nada encontrado nesta sala")
        XCTAssertEqual(try line(" a ", person: true), "Nothing found in this room")
        XCTAssertEqual(try line("é", person: true), "Nothing found in this room")
        XCTAssertEqual(try line("ab", person: true), "Nothing found for \u{201C}ab\u{201D}", "two letters are a word")
        XCTAssertNil(try line("a"), "no words and no person searched nothing: no line, as the web")
    }

    func testTheTermIsTrimmedAndShownAsTyped() throws {
        XCTAssertEqual(try line("  boleto  "), "Nothing found for \u{201C}boleto\u{201D}")
        XCTAssertEqual(try line("%s %@ {q} <b>\"x\"</b> **y**"), "Nothing found for \u{201C}%s %@ {q} <b>\"x\"</b> **y**\u{201D}")
    }
}
