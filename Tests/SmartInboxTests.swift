@testable import Deco
import XCTest

/// The Inbox (decocms/chat #1254, #1267, #1270): the room's id, the week's pace (the same numbers as the web's
/// shared/usagePace.ts) and "Ligar como @nome".
final class SmartInboxTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: Double = 86400

    private func usage(week: Double, resetsIn days: Double?, five: Double? = nil) -> InboxAgents.Usage {
        InboxAgents.Usage(five_hour: five.map { InboxAgents.Usage.Window(pct: $0, resets_at: now.timeIntervalSince1970 + 3600) },
                          seven_day: InboxAgents.Usage.Window(pct: week, resets_at: days.map { now.timeIntervalSince1970 + $0 * day } ?? 0))
    }

    func testInboxID() {
        XCTAssertTrue(SmartInbox.isID("si0123456789abcdef0123"))
        XCTAssertTrue(SmartInbox.isID(SmartInbox.sampleID))
        XCTAssertFalse(SmartInbox.isID("5eb8262ac56f"), "an ordinary room")
        XCTAssertFalse(SmartInbox.isID("dm0123456789abcdef0123"), "a DM")
        XCTAssertFalse(SmartInbox.isID("si0123"), "too short")
    }

    func testPaceOnTrackLeavesSome() throws {
        // Half the week passed, 30% used: 60% at the end, 40% left.
        let pace = try XCTUnwrap(UsagePace(usage(week: 30, resetsIn: 3.5, five: 12), now: now))
        XCTAssertEqual(pace.expected, 50)
        XCTAssertEqual(pace.left, 40)
        XCTAssertNil(pace.outAt)
        XCTAssertEqual(pace.tone, .ok)
        XCTAssertEqual(pace.fiveHour?.pct, 12)
    }

    func testPaceRunsOutBeforeTheReset() throws {
        // Half the week passed, 62% used: 100% comes at 50/62 of the week, before the reset.
        let pace = try XCTUnwrap(UsagePace(usage(week: 62, resetsIn: 3.5), now: now))
        XCTAssertEqual(pace.left, 0)
        XCTAssertEqual(pace.tone, .tight)
        let start = now.addingTimeInterval(-3.5 * day)
        let out = try XCTUnwrap(pace.outAt)
        XCTAssertEqual(out.timeIntervalSince(start), 100 / 62 * 3.5 * day, accuracy: 1)
        XCTAssertLessThan(out, now.addingTimeInterval(3.5 * day))
    }

    func testPaceTooEarlyOrUnknown() throws {
        // The first hour of the week: no projection yet.
        let early = try XCTUnwrap(UsagePace(usage(week: 1, resetsIn: 7 - 1.0 / 24), now: now))
        XCTAssertNil(early.left)
        XCTAssertEqual(early.tone, .early)
        // No reset time: the week's %, and nothing to say of the pace.
        let unknown = try XCTUnwrap(UsagePace(usage(week: 20, resetsIn: nil), now: now))
        XCTAssertNil(unknown.expected)
        XCTAssertEqual(unknown.tone, .early)
        // No reading, or a week that already reset: "sem dado".
        XCTAssertNil(UsagePace(nil, now: now))
        XCTAssertNil(UsagePace(InboxAgents.Usage(), now: now))
        XCTAssertNil(UsagePace(usage(week: 20, resetsIn: -1), now: now))
    }

    func testLigarOffersWhatIsNotHereYet() {
        let data = InboxAgents(
            mine: [InboxAgents.Agent(id: "a1", name: "claude", kind: "claude", machine: "m1", online: true, on: true, listening: true)],
            machines: [
                .init(id: "m1", name: "MacBook", kind: "herdr-app", online: true, on: true, kinds: ["claude": "2", "codex": "1"]),
                .init(id: "m2", name: "Mac mini", kind: "herdr", online: true, on: false, kinds: ["claude": "2"]),
                .init(id: "m3", name: "Desligado", kind: "herdr", online: false, on: false, kinds: ["claude": "2"]),
                .init(id: "sb", name: "Nuvem", kind: "sandbox", online: true, on: true),
            ])
        // Claude on the MacBook is already here; the Mac mini's Claude takes the next free name.
        XCTAssertEqual(data.ligar.map(\.id), ["m1:codex", "m2:claude"])
        XCTAssertEqual(data.ligar.map(\.name), ["codex", "claude-2"])
    }

    func testUsageIsOneLinePerAccount() {
        let data = InboxAgents(mine: [
            InboxAgents.Agent(id: "a1", name: "claude", kind: "claude", machine: "m1", online: true, on: true, listening: true),
            InboxAgents.Agent(id: "a2", name: "claude-2", kind: "claude", machine: "m1", online: true, on: true, listening: true),
            InboxAgents.Agent(id: "a3", name: "codex", kind: "codex", machine: "m1", online: true, on: true, listening: true),
        ])
        XCTAssertEqual(data.usageLines(now: now).map(\.name), ["claude", "codex"])
        XCTAssertNil(data.usageLines(now: now).first?.pace, "no reading: sem dado")
    }
}
