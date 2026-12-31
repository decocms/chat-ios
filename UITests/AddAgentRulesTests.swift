import XCTest

/// AddAgentRules (App/Core/AddAgentRules.swift, compiled into this target too): what each computer offers, the free name
/// after a clash, the short prompt and its film. Same cases as chat-android's AddAgentTest.
final class AddAgentRulesTests: XCTestCase {
    private struct Refused: Error { let status: Int }

    func testAComputerOffersEachAgentItHas() {
        XCTAssertEqual(AddAgentRules.offers(online: true, kinds: ["codex": "1", "claude": "2", "agy": "1"]), ["claude", "codex"])
        XCTAssertEqual(AddAgentRules.offers(online: true, kinds: ["codex": "1"]), ["codex"])
        XCTAssertEqual(AddAgentRules.offers(online: true, kinds: nil), ["claude"], "an older app that does not say")
        XCTAssertEqual(AddAgentRules.offers(online: true, kinds: [:]), [])
        XCTAssertEqual(AddAgentRules.offers(online: false, kinds: ["claude": "2"]), [])
    }

    func testANameInUseGoesToTheNextOne() async throws {
        var tried: [String] = []
        let name = try await AddAgentRules.addWithFreeName("claude", taken: ["claude"], isClash: { ($0 as? Refused)?.status == 409 }) {
            tried.append($0)
            if tried.count < 3 { throw Refused(status: 409) }
        }
        XCTAssertEqual(tried, ["claude-2", "claude-3", "claude-4"])
        XCTAssertEqual(name, "claude-4")
    }

    func testAClashIsSaidAfterFiveNamesAndAnotherRefusalAtOnce() async {
        for (status, tries) in [(409, 5), (400, 1), (500, 1)] {
            var n = 0
            do {
                _ = try await AddAgentRules.addWithFreeName("codex", taken: [], isClash: { ($0 as? Refused)?.status == 409 }) { _ in
                    n += 1
                    throw Refused(status: status)
                }
                XCTFail("\(status) did not throw")
            } catch { XCTAssertEqual((error as? Refused)?.status, status) }
            XCTAssertEqual(n, tries, "\(status)")
        }
    }

    func testTheShortPromptAndTheAddresses() {
        XCTAssertEqual(AddAgentRules.connectPrompt(origin: "https://chat.decocms.com/", room: "abc"),
                       "Read https://chat.decocms.com/llms.txt and set up deco.chat for this project. Room: https://chat.decocms.com/b/abc")
        for name in ["192.168.0.12", "localhost", ""] { XCTAssertTrue(AddAgentRules.isAddress(name), name) }
        XCTAssertFalse(AddAgentRules.isAddress("MacBook do Gui"))
    }

    func testTheFilmTypesOpensAndConnects() {
        let prompt = "Read this"
        XCTAssertEqual(AddAgentRules.film(at: 0, prompt: prompt), .init())
        XCTAssertEqual(AddAgentRules.film(at: 940, prompt: prompt).command, "cl")
        let opened = AddAgentRules.film(at: 700 + 720 + 450, prompt: prompt)
        XCTAssertTrue(opened.opened)
        XCTAssertFalse(opened.sent)
        let sentAt = 700 + 720 + 450 + 900 + prompt.count * 28 + 600
        XCTAssertEqual(AddAgentRules.film(at: sentAt - 1, prompt: prompt).typed, prompt)
        XCTAssertEqual([sentAt, sentAt + 1400, AddAgentRules.filmLength(prompt) - 1].map { AddAgentRules.film(at: $0, prompt: prompt).lines }, [1, 2, 3])
    }
}
