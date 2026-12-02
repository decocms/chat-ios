@testable import Deco
import XCTest

/// navigation.reorder / folders: the rail as the desktop draws it, and what each move makes of it
/// (the same cases as chat-android RailTest).
final class RailTests: XCTestCase {
    private func item(_ room: String) -> Rail.Item { .init(folder: nil, rooms: [room]) }
    private func folder(_ id: String, _ rooms: String...) -> Rail.Item { .init(folder: id, rooms: rooms) }

    private func book(_ id: String, _ position: Double? = nil, folder: String? = nil, dm: Bool = false) -> Book {
        var b = Book(id: id, title: id, updatedAt: 0, isDM: dm)
        b.position = position
        b.railFolder = folder
        return b
    }

    private var me: Me {
        var me = Me(email: "dex@x", name: nil, books: [
            book("c", 3, folder: "fx"), book("a", 0), book("d", 4, folder: "fx"),
            book("dm", 1, dm: true), book("new"), book("lost", 5, folder: "fgone"),
        ])
        me.folders = [Me.Folder(id: "fx", name: "Clientes", position: 2)]
        return me
    }

    func testRoomsAndFoldersByPositionWithoutDMsAndAGoneFolderFreesItsRooms() {
        XCTAssertEqual(Rail.shape(Rail.entries(me)), [item("a"), folder("fx", "c", "d"), item("lost"), item("new")])
    }

    func testANewFolderTakesTheRoomsPlaceOrComesRightAfterTheOneItLeft() {
        let shape = [item("a"), folder("fx", "c", "d"), item("e")]
        XCTAssertEqual(Rail.newFolder(shape, room: "a", id: "fn"), [folder("fn", "a"), folder("fx", "c", "d"), item("e")])
        XCTAssertEqual(Rail.newFolder(shape, room: "c", id: "fn"), [item("a"), item("d"), folder("fn", "c"), item("e")])
    }

    func testIntoAFolderOutOfItAndStepsAmongSiblings() {
        let shape = [item("a"), folder("fx", "c", "d"), item("e")]
        XCTAssertEqual(Rail.moveToFolder(shape, room: "e", folder: "fx"), [item("a"), folder("fx", "c", "d", "e")])
        XCTAssertEqual(Rail.takeOut(shape, room: "c"), [item("a"), item("d"), item("c"), item("e")])
        XCTAssertEqual(Rail.step(shape, id: "c", by: 1), [item("a"), folder("fx", "d", "c"), item("e")])
        XCTAssertEqual(Rail.step(shape, id: "fx", by: -1), [folder("fx", "c", "d"), item("a"), item("e")])
        XCTAssertFalse(Rail.canStep(shape, id: "d", by: 1))
        XCTAssertTrue(Rail.canStep(shape, id: "e", by: -1))
        XCTAssertEqual(Rail.place(shape, id: "e", to: 0), [item("e"), item("a"), folder("fx", "c", "d")])
    }

    func testTheNewRailIsDrawnAtOnce() {
        let shape = [folder("fn", "new"), item("a"), folder("fx", "c", "d"), item("lost")]
        let next = Rail.applied(me, shape)
        XCTAssertEqual(Rail.shape(Rail.entries(next)), shape)
        XCTAssertEqual(Set(next.folders?.map(\.id) ?? []), ["fn", "fx"])
        XCTAssertEqual(next.folders?.first { $0.id == "fx" }?.name, "Clientes")
    }

    func testDecodesTheRailFromMe() throws {
        let json = #"{"email":"a@x","books":[{"id":"b","position":2,"rail_folder":"fq"}],"folders":[{"id":"fq","name":"X","tint":"blue","position":1}]}"#
        let me = try JSONDecoder().decode(Me.self, from: Data(json.utf8))
        XCTAssertEqual(me.books.first?.railFolder, "fq")
        XCTAssertEqual(me.folders?.first?.tint, "blue")
    }
}
