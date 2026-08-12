import XCTest

@testable import Deco

final class RoomDecodingTests: XCTestCase {
    /// Verbatim from a live TASK_BOARD_ITEM_LIST response. Testing against the
    /// server's real shape stops the fixtures from drifting into agreeing with
    /// the model by construction.
    private let itemJSON = """
    {
      "id": "board_9JY4ONKijlBFcm_fXCMj8",
      "organizationId": "yAdMUAsdpXrhJtjInQj3x59Znqew5C0c",
      "title": "Otimizar o FCP no post para abaixo de 1.8s",
      "description": null,
      "status": "in_review",
      "priority": "medium",
      "assigneeId": "super-agent",
      "assignedBy": "58mT1BHHC6FUO9jyYqkVI3aNvCWFPWUm",
      "dueDate": null,
      "sortOrder": -1784299964.148,
      "retryAttempts": 0,
      "tags": [],
      "threads": [
        {
          "threadId": "thrd_aM9U3CgZz6ftiaY3ZmrNq",
          "virtualMcpId": "decopilot_yAdMUAsdpXrhJtjInQj3x59Znqew5C0c",
          "status": "requires_action",
          "title": "QA Agent: Otimizar o FCP",
          "lastMessage": "I'll start by finding the PR and its repository.",
          "hasPreview": true,
          "hasMessages": true,
          "createdAt": "2026-08-06T23:58:00.271Z"
        }
      ],
      "createdBy": "58mT1BHHC6FUO9jyYqkVI3aNvCWFPWUm",
      "createdAt": "2026-07-17T14:52:44.148Z",
      "updatedAt": "2026-07-17T15:13:08.946Z"
    }
    """

    private func decode(_ json: String) throws -> Room {
        try JSONDecoder().decode(Room.self, from: Data(json.utf8))
    }

    func testDecodesBoardItem() throws {
        let room = try decode(itemJSON)
        XCTAssertEqual(room.id, "board_9JY4ONKijlBFcm_fXCMj8")
        XCTAssertEqual(room.status, .inReview)
        XCTAssertEqual(room.priority, .medium)
        XCTAssertEqual(room.sortOrder, -1_784_299_964.148, accuracy: 0.001)
        XCTAssertNotNil(room.createdAt)
    }

    /// The sentinel is how an agent is represented — there is no author type.
    func testSuperAgentAssigneeIsRecognised() throws {
        XCTAssertTrue(try decode(itemJSON).isAgentAssigned)
    }

    /// The card's second line is the agent's own last message.
    func testLastMessageComesFromTheRun() throws {
        XCTAssertEqual(try decode(itemJSON).lastMessage,
                       "I'll start by finding the PR and its repository.")
    }

    /// A run in requires_action is the only thing worth interrupting someone for.
    func testRequiresActionMarksTheRoomBlocked() throws {
        XCTAssertTrue(try decode(itemJSON).isBlocked)
    }

    func testPreviewIsDetectedFromAnyRun() throws {
        XCTAssertTrue(try decode(itemJSON).hasPreview)
    }

    /// A status the app has never heard of must not drop the card off the board.
    func testUnknownStatusFallsBackToTriage() throws {
        let room = try decode(#"{"id":"board_x","title":"T","status":"parked"}"#)
        XCTAssertEqual(room.status, .triage)
    }

    /// Same protection one level down: an unrecognised run state must not throw
    /// away the room that contains it.
    func testUnknownThreadStatusDecodesAsNil() throws {
        let room = try decode("""
        {"id":"board_x","title":"T",
         "threads":[{"threadId":"t1","status":"paused","hasPreview":false}]}
        """)
        XCTAssertEqual(room.threads.count, 1)
        XCTAssertNil(room.threads[0].status)
        XCTAssertFalse(room.isBlocked)
    }

    func testMissingOptionalsDecode() throws {
        let room = try decode(#"{"id":"board_x","title":"T"}"#)
        XCTAssertEqual(room.priority, .none)
        XCTAssertTrue(room.threads.isEmpty)
        XCTAssertFalse(room.isBlocked)
        XCTAssertFalse(room.isAgentAssigned)
    }
}

final class BoardColumnTests: XCTestCase {
    private func room(_ id: String, _ status: Room.Status, sortOrder: Double = 0) -> Room {
        Room(id: id, title: id, status: status, sortOrder: sortOrder)
    }

    /// Every column is present and in board order, so the board never reshuffles
    /// itself as items move between lanes.
    func testColumnsAreAlwaysInBoardOrder() {
        let columns = [room("a", .done), room("b", .triage)].byColumn()
        XCTAssertEqual(columns.map(\.status),
                       [.triage, .todo, .inProgress, .inReview, .done])
    }

    func testRoomsAreGroupedIntoTheirColumn() {
        let columns = [room("a", .done), room("b", .triage), room("c", .done)].byColumn()
        XCTAssertEqual(columns.first { $0.status == .done }?.rooms.map(\.id), ["a", "c"])
        XCTAssertEqual(columns.first { $0.status == .todo }?.rooms.count, 0)
    }

    /// sortOrder is Studio's manual rank, highest first.
    func testRoomsSortByRankDescendingWithinAColumn() {
        let columns = [
            room("low", .todo, sortOrder: 1),
            room("high", .todo, sortOrder: 9),
        ].byColumn()
        XCTAssertEqual(columns.first { $0.status == .todo }?.rooms.map(\.id), ["high", "low"])
    }

    /// The wire value and the label differ for exactly one column, and shipping
    /// "Triage" where Studio says "Backlog" would be a quiet inconsistency.
    func testTriageIsLabelledBacklog() {
        XCTAssertEqual(Room.Status.triage.label, "Backlog")
        XCTAssertEqual(Room.Status.triage.rawValue, "triage")
    }

    /// Studio's automated transitions only move forward; rank encodes that.
    func testColumnRankIncreasesAlongTheBoard() {
        XCTAssertLessThan(Room.Status.triage.rank, Room.Status.todo.rank)
        XCTAssertLessThan(Room.Status.inProgress.rank, Room.Status.inReview.rank)
        XCTAssertLessThan(Room.Status.inReview.rank, Room.Status.done.rank)
    }
}

final class RoomMessageTests: XCTestCase {
    /// Verbatim from a live TASK_BOARD_COMMENT_LIST response.
    func testDecodesComment() throws {
        let json = """
        {"id":"cmt_xx3GTes_jj1acpX1DO-gp",
         "taskBoardItemId":"board_9JY4ONKijlBFcm_fXCMj8",
         "parentId":null,"authorId":"super-agent",
         "body":"PR: https://github.com/deco-sites/x/pull/267",
         "resolved":false,
         "createdAt":"2026-08-06T13:27:40.833Z","updatedAt":"2026-08-06T13:27:40.833Z"}
        """
        let comment = try JSONDecoder().decode(
            RoomMessage.Comment.self, from: Data(json.utf8)
        )
        XCTAssertTrue(comment.isFromAgent)
        XCTAssertFalse(comment.isReply)
        XCTAssertNotNil(comment.createdAt)
    }

    func testHumanAuthorIsNotAnAgent() throws {
        let json = #"{"id":"cmt_1","authorId":"gs5vcnW1Wk","body":"ok","resolved":false}"#
        let comment = try JSONDecoder().decode(
            RoomMessage.Comment.self, from: Data(json.utf8)
        )
        XCTAssertFalse(comment.isFromAgent)
    }

    /// activity.data mixes strings, numbers and booleans per action, so every
    /// value is flattened rather than modelled per action.
    func testDecodesActivityWithMixedValueTypes() throws {
        let json = """
        {"id":"act_1","action":"review_approved","actorId":null,
         "occurredAt":"2026-08-06T13:27:40.833Z",
         "data":{"reviewer":"qa","notes":"Looks right.","verified":true,"retry":1}}
        """
        let activity = try JSONDecoder().decode(
            RoomMessage.Activity.self, from: Data(json.utf8)
        )
        XCTAssertEqual(activity.reviewer, "qa")
        XCTAssertEqual(activity.notes, "Looks right.")
        XCTAssertEqual(activity.data["verified"], "true")
        // A whole number must not read as "1.0".
        XCTAssertEqual(activity.data["retry"], "1")
    }

    func testActivitySummariesAreHumanReadable() {
        func summary(_ action: String, _ data: [String: String]) -> String {
            RoomMessage.Activity(id: "a", action: action, data: data).summary
        }
        XCTAssertEqual(summary("status_changed", ["to": "in_review"]), "Moved to In Review")
        XCTAssertEqual(summary("status_changed", ["reason": "rerun"]), "Re-ran the task")
        XCTAssertEqual(summary("assignee_changed", ["to": "super-agent"]),
                       "Handed to the Super Agent")
        XCTAssertEqual(summary("review_approved", ["reviewer": "code_review"]),
                       "Code review approved")
    }

    /// An action the app has never seen must still say something.
    func testUnknownActionStillReads() {
        XCTAssertEqual(
            RoomMessage.Activity(id: "a", action: "promoted_to_production").summary,
            "Promoted To Production"
        )
    }

    /// The two endpoints are one conversation: an agent's write-up is a comment,
    /// a reviewer's verdict is activity. Split, either one tells half the story.
    func testTimelineMergesCommentsAndActivityByTime() {
        let early = Date(timeIntervalSince1970: 100)
        let late = Date(timeIntervalSince1970: 300)
        let middle = Date(timeIntervalSince1970: 200)

        let timeline = RoomMessage.timeline(
            comments: [
                .init(id: "c1", authorId: "super-agent", body: "first", createdAt: early),
                .init(id: "c2", authorId: "human", body: "last", createdAt: late),
            ],
            activity: [.init(id: "a1", action: "status_changed", occurredAt: middle)]
        )
        XCTAssertEqual(timeline.map(\.id), ["c1", "a1", "c2"])
    }
}

final class MarkdownPreviewTests: XCTestCase {
    private func preview(_ markdown: String) -> String {
        String.strippingMarkdownForPreview(markdown)
    }

    /// The bug this exists for: a heading rendered as literal "##" on a card.
    func testStripsHeadingMarkers() {
        XCTAssertEqual(preview("## Today's News Roundup"), "Today's News Roundup")
    }

    func testTakesTheFirstLineWithContent() {
        XCTAssertEqual(preview("\n\n## Heading\n\nBody text"), "Heading")
    }

    func testStripsBulletsQuotesAndEmphasis() {
        XCTAssertEqual(preview("- **Done:** shipped"), "Done: shipped")
        XCTAssertEqual(preview("> quoted"), "quoted")
        XCTAssertEqual(preview("`code` first"), "code first")
    }

    /// Prose without Markdown must survive untouched.
    func testLeavesPlainProseAlone() {
        XCTAssertEqual(preview("I'll start by finding the PR."),
                       "I'll start by finding the PR.")
    }

    func testEmptyInputDoesNotCrash() {
        XCTAssertEqual(preview(""), "")
        XCTAssertEqual(preview("###"), "")
    }
}

final class TaskRepositoryTests: XCTestCase {
    private func decode(_ json: String) throws -> Room {
        try JSONDecoder().decode(Room.self, from: Data(json.utf8))
    }

    /// Studio is adding the repo to the task itself. The field name is not settled,
    /// so the three spellings already used elsewhere in Studio are all accepted —
    /// whichever lands, the board shows the repo without another release.
    func testAcceptsNestedRepositoryObject() throws {
        let room = try decode(#"""
        {"id":"b","title":"T","repository":{"owner":"decocms","name":"deco-ios"}}
        """#)
        XCTAssertEqual(room.repository?.slug, "decocms/deco-ios")
    }

    /// The spelling threads already use in `metadata.githubRepo`.
    func testAcceptsGithubRepoObject() throws {
        let room = try decode(#"""
        {"id":"b","title":"T",
         "githubRepo":{"url":"https://github.com/decocms/studio",
                       "owner":"decocms","name":"studio","installationId":1}}
        """#)
        XCTAssertEqual(room.repository?.slug, "decocms/studio")
    }

    /// The flat pair the PR rows use.
    func testAcceptsFlatOwnerAndName() throws {
        let room = try decode(#"""
        {"id":"b","title":"T","repoOwner":"deco-sites","repoName":"decocms-tanstack"}
        """#)
        XCTAssertEqual(room.repository?.slug, "deco-sites/decocms-tanstack")
    }

    /// Until the server ships it, a task simply has no repo — not a crash.
    func testAbsentRepositoryIsNil() throws {
        XCTAssertNil(try decode(#"{"id":"b","title":"T"}"#).repository)
    }

    func testHalfAFlatPairIsIgnored() throws {
        XCTAssertNil(try decode(#"{"id":"b","title":"T","repoOwner":"decocms"}"#).repository)
    }
}

final class OrganizationTests: XCTestCase {
    private func decode(_ json: String) throws -> Organization {
        try JSONDecoder().decode(Organization.self, from: Data(json.utf8))
    }

    /// Verbatim shape from Better Auth's organization list.
    func testDecodesOrganization() throws {
        let org = try decode(#"""
        {"id":"Mxt5kTw54","name":"Deco","slug":"deco","logo":"https://x/y.png","metadata":null}
        """#)
        XCTAssertEqual(org.slug, "deco")
        XCTAssertFalse(org.isArchived)
    }

    /// metadata arrives as a JSON *string* on this endpoint, and the endpoint does
    /// not filter archived orgs — so the app has to, or it lists dead orgs.
    func testArchivedIsReadFromStringEncodedMetadata() throws {
        let org = try decode(#"""
        {"id":"o","name":"Old","slug":"old","metadata":"{\"archived\":true}"}
        """#)
        XCTAssertTrue(org.isArchived)
    }

    func testUnparseableMetadataIsNotArchived() {
        XCTAssertFalse(Organization.archived(from: "not json"))
        XCTAssertFalse(Organization.archived(from: nil))
        XCTAssertFalse(Organization.archived(from: #"{"other":true}"#))
    }
}
