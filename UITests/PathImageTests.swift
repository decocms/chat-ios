import XCTest

final class PathImageTests: XCTestCase {
    func testHidesPreviousPictureOnRemovalAndReplacement() {
        var picture = PathImage<String>()
        picture.set("old", for: "/avatar?v=1")
        XCTAssertEqual(picture.image(for: "/avatar?v=1"), "old")
        XCTAssertNil(picture.image(for: "/avatar?v=2"))
        XCTAssertNil(picture.image(for: nil))

        picture.set(nil, for: nil)
        XCTAssertNil(picture.image(for: "/avatar?v=1"))
        picture.set("new", for: "/avatar?v=2")
        XCTAssertEqual(picture.image(for: "/avatar?v=2"), "new")
    }

    func testCancelledLoadCannotOverwriteTheCurrentPicture() async {
        let task = Task {
            var picture = PathImage<String>()
            picture.set("new", for: "/avatar?v=2")
            withUnsafeCurrentTask { $0?.cancel() }
            picture.set("old", for: "/avatar?v=1")
            return (current: picture.image(for: "/avatar?v=2"), obsolete: picture.image(for: "/avatar?v=1"))
        }
        let result = await task.value
        XCTAssertEqual(result.current, "new")
        XCTAssertNil(result.obsolete)
    }
}
