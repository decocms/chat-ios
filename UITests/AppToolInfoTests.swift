import XCTest

final class AppToolInfoTests: XCTestCase {
    func testServerToolDescriptorAndItsSchemaArePreserved() throws {
        let descriptor: [String: Any] = [
            "name": "org_activity",
            "title": "Company activity",
            "inputSchema": ["type": "object", "properties": ["days": ["type": "integer"]], "required": ["days"]],
            "_meta": ["ui": ["resourceUri": "ui://example/activity"]],
        ]
        let info = AppToolInfo.connection(name: "org_activity", title: "Activity", descriptor: descriptor)
        let tool = try XCTUnwrap(info["tool"] as? [String: Any])
        XCTAssertEqual(tool as NSDictionary, descriptor as NSDictionary)
        let input = AppArgs.input(["days": "30", "ignored": "text"], schema: tool["inputSchema"])
        XCTAssertEqual(input as NSDictionary, ["days": 30.0] as NSDictionary)
    }

    func testMissingAndMalformedDescriptorsUseTheToolNameAndAnObjectSchema() throws {
        let descriptors: [[String: Any]?] = [
            nil,
            ["name": "activity", "inputSchema": ["type": "array"]],
            ["name": "activity", "inputSchema": ["type": "object", "properties": ["days": "integer"]]],
        ]
        for descriptor in descriptors {
            let info = AppToolInfo.connection(name: "activity", title: "", descriptor: descriptor)
            let tool = try XCTUnwrap(info["tool"] as? [String: Any])
            XCTAssertEqual(tool["name"] as? String, "activity")
            XCTAssertEqual(tool["title"] as? String, "activity")
            XCTAssertEqual(tool["inputSchema"] as? [String: String], ["type": "object"])
        }
    }
}
