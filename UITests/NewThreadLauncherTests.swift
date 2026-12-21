import XCTest

/// "Nova thread"'s picker and first room (App/Core/NewThreadLauncher.swift, compiled into this target too): web
/// scripts/new-thread-launcher.test.ts (decocms/chat#1572).
@MainActor
final class NewThreadLauncherTests: XCTestCase {
    private func room(_ id: String, _ title: String, opened: Double = 0, updated: Double = 0) -> NewThreadLauncher.Room {
        NewThreadLauncher.Room(id: id, title: title, openedAt: opened, updatedAt: updated)
    }

    func testTheRoomOpenedLastComesFirstThenTheNewest() {
        let rooms = [room("a", "A", updated: 50), room("b", "B", opened: 10, updated: 1), room("c", "C", opened: 30),
                     room("d", "D", updated: 60)]
        XCTAssertEqual(NewThreadLauncher.ordered(rooms).map(\.id), ["c", "b", "d", "a"])
    }

    func testRecentesAreTheFirstNineAndOutrasSalasGoByName() {
        let titles = ["k", "j", "i", "h", "g", "f", "e", "d", "c", "Zeta", "alfa", "Beta"]
        let rooms = titles.enumerated().map { room("r\($0.offset)", $0.element) }
        let groups = NewThreadLauncher.pickerGroups(rooms)
        XCTAssertEqual(groups.recent.map(\.title), Array(titles.prefix(9)))
        XCTAssertEqual(groups.others.map(\.title), ["alfa", "Beta", "Zeta"])
        XCTAssertEqual(NewThreadLauncher.pickerGroups(Array(rooms.prefix(3))).others, [])
    }

    func testItStartsOnTheRoomOnScreenElseTheOneOpenedLast() {
        let rooms = [room("a", "A"), room("b", "B")]
        XCTAssertEqual(NewThreadLauncher.defaultRoom(rooms, onScreen: "b"), "b")
        XCTAssertEqual(NewThreadLauncher.defaultRoom(rooms, onScreen: nil), "a")
        // A DM or a room you can't post a thread in is not in the list: the first one.
        XCTAssertEqual(NewThreadLauncher.defaultRoom(rooms, onScreen: "dm"), "a")
        XCTAssertNil(NewThreadLauncher.defaultRoom([], onScreen: "b"))
    }

    func testCommandArrowsStepAroundTheEnds() {
        let order = ["a", "b", "c"]
        XCTAssertEqual(NewThreadLauncher.cycleRoom(order, current: "a", step: 1), "b")
        XCTAssertEqual(NewThreadLauncher.cycleRoom(order, current: "c", step: 1), "a")
        XCTAssertEqual(NewThreadLauncher.cycleRoom(order, current: "a", step: -1), "c")
        XCTAssertEqual(NewThreadLauncher.cycleRoom(order, current: nil, step: 1), "a")
        XCTAssertEqual(NewThreadLauncher.cycleRoom(order, current: "x", step: -1), "c")
        XCTAssertNil(NewThreadLauncher.cycleRoom([], current: "a", step: 1))
    }

    func testThePickerSearchesByName() {
        let rooms = [room("a", "Produto"), room("b", "Marketing")]
        XCTAssertEqual(NewThreadLauncher.matching(rooms, "prod").map(\.id), ["a"])
        XCTAssertEqual(NewThreadLauncher.matching(rooms, "  ").map(\.id), ["a", "b"])
    }

    func testClosingKeepsTheDraftPerRoomAndTheInboxsWithItsRoom() {
        XCTAssertEqual(NewThreadLauncher.draftKey(.inbox), "inbox")
        XCTAssertEqual(NewThreadLauncher.draftKey(.room(id: "a", title: "A")), "room:a")
        let drafts = NewThreadLauncher.Drafts.shared
        drafts.keep("inbox", .init(text: "oi", room: "b"))
        XCTAssertEqual(drafts.read("inbox"), .init(text: "oi", room: "b"))
        // An empty text keeps nothing.
        drafts.keep("inbox", .init(text: "  ", room: "b"))
        XCTAssertNil(drafts.read("inbox"))
        drafts.keep("room:a", .init(text: "x", room: "a"))
        drafts.drop("room:a")
        XCTAssertNil(drafts.read("room:a"))
    }
}
