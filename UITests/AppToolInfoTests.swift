import XCTest

final class AppToolInfoTests: XCTestCase {
    func testServerToolDescriptorAndItsSchemaArePreserved() {
        let descriptor: [String: Any] = [
            "name": "org_activity",
            "title": "Company activity",
            "inputSchema": ["type": "object", "properties": ["days": ["type": "integer"]], "required": ["days"]],
            "annotations": ["readOnlyHint": true, "destructiveHint": false, "vendorExtension": "kept"],
            "_meta": ["ui": ["resourceUri": "ui://example/activity"]],
        ]
        let tool = AppToolInfo.connection(name: "org_activity", title: "Activity", descriptor: descriptor)
        XCTAssertEqual(tool as NSDictionary, descriptor as NSDictionary)
        let input = AppArgs.input(["days": "30", "ignored": "text"], schema: tool["inputSchema"])
        XCTAssertEqual(input as NSDictionary, ["days": 30.0] as NSDictionary)
    }

    func testMissingAndMalformedDescriptorsUseTheToolNameAndAnObjectSchema() {
        let descriptors: [[String: Any]?] = [
            nil,
            ["name": "activity", "inputSchema": ["type": "array"]],
            ["name": "activity", "inputSchema": ["type": "object", "properties": ["days": "integer"]]],
        ]
        for descriptor in descriptors {
            let tool = AppToolInfo.connection(name: "activity", title: "", descriptor: descriptor)
            XCTAssertEqual(tool["name"] as? String, "activity")
            XCTAssertEqual(tool["title"] as? String, "activity")
            XCTAssertEqual(tool["inputSchema"] as? [String: String], ["type": "object"])
        }
    }

    func testMalformedOptionalMetadataUsesTheFallbackForOpeningArguments() throws {
        let invalidMetadata: [[String: Any]] = [
            ["annotations": ["destructiveHint": "unset"]],
            ["annotations": ["openWorldHint": 1]],
            ["annotations": ["idempotentHint": NSNull()]],
            ["annotations": ["title": false]],
            ["annotations": ["not a record"]],
            ["_meta": NSNull()],
            ["description": 10],
            ["title": false],
        ]
        for metadata in invalidMetadata {
            var descriptor = metadata
            descriptor["name"] = "server_activity"
            descriptor["inputSchema"] = ["type": "object", "properties": ["days": ["type": "integer"]]]
            let data = try JSONSerialization.data(withJSONObject: descriptor)
            let decoded = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

            let tool = AppToolInfo.connection(name: "activity", title: "Activity", descriptor: decoded)

            XCTAssertEqual(tool["name"] as? String, "activity", "\(metadata)")
            XCTAssertEqual(tool["title"] as? String, "Activity", "\(metadata)")
            XCTAssertEqual(tool["inputSchema"] as? [String: String], ["type": "object"], "\(metadata)")
            XCTAssertNil(tool["annotations"], "\(metadata)")
            let args = AppArgs.input(["days": "30", "other": "kept"], schema: tool["inputSchema"])
            XCTAssertEqual(args as NSDictionary, ["days": "30", "other": "kept"] as NSDictionary, "\(metadata)")
        }
    }
}
