import XCTest

/// MentionText (App/Core/MentionText.swift, compiled into this target too): RowAttention.mentions' text fallback, for a
/// message with no refs stored (web shared/threadForYou.ts `mentionedIn`). A link's label is not an @tag: a link to a
/// bot or agent labeled like your handle does not mention you (web parseRefs, desktop notify.rs `tags`, Android
/// Markdown.kt `mentions`).
final class MentionTextTests: XCTestCase {
    private let dex = "dex@deco.cx"
    private let uid = "u_dex"

    private func mentions(_ text: String, handle: String? = "dex", uid: String? = "u_dex",
                          origin: URL? = nil) -> Bool {
        MentionText.mentions(text, reader: dex, handle: handle, uid: uid, origin: origin)
    }

    func testATypedHandleMentionsYou() {
        XCTAssertTrue(mentions("@dex olha isso"))
        XCTAssertTrue(mentions("oi @Dex."))
        XCTAssertTrue(mentions("(@dex)"))
        XCTAssertTrue(mentions("oi @dex", handle: nil), "the email's local part")
    }

    func testALinkToABotLabeledLikeYourHandleDoesNotMentionYou() {
        XCTAssertFalse(mentions("[@dex](https://chat.decocms.com/a/b_123) faz isso"))
        XCTAssertFalse(mentions("[@dex](https://chat.decocms.com/a/b_123)", uid: nil))
        XCTAssertFalse(mentions("veja [@dex](https://chat.decocms.com/u/u_other)"), "another person's link")
    }

    func testATypedHandleNextToABotLinkStillMentionsYou() {
        XCTAssertTrue(mentions("[@dex](https://chat.decocms.com/a/b_123) e @dex"))
    }

    func testALinkToYourUidMentionsYouWhateverItsLabel() {
        XCTAssertTrue(mentions("[@Fernando](https://chat.decocms.com/u/u_dex) olha"))
        XCTAssertTrue(mentions("[@dex](http://localhost:8787/u/u_dex)", origin: URL(string: "http://localhost:8787")))
        XCTAssertFalse(mentions("[@Fernando](https://evil.example/u/u_dex)"), "not our origin")
    }

    func testTagsSkipLinkLabelsOnly() {
        XCTAssertEqual(MentionText.tags("[@dex](https://chat.decocms.com/a/b_1) @ana [@bia] x"), ["ana", "bia"])
        XCTAssertEqual(MentionText.tags("e-mail dex@deco.cx"), [])
    }
}
