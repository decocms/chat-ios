import XCTest

/// ThreadBold (App/Core/ThreadBold.swift, compiled into this target too): web shared/state/select.ts `threadBold`'s
/// cases (decocms/chat#1535, scripts/state-facts.test.ts "thread bold").
final class ThreadBoldTests: XCTestCase {
    func testNewSinceYourReadPointIsBoldWithNoRedNumber() {
        XCTAssertTrue(ThreadBold.bold(red: 0, lastID: 9, readID: 5))
    }

    func testReadUpToTheLastLineIsPlain() {
        XCTAssertFalse(ThreadBold.bold(red: 0, lastID: 9, readID: 9))
        XCTAssertFalse(ThreadBold.bold(red: 0, lastID: 9, readID: 12))
    }

    func testARedNumberIsBoldWhateverTheReadPoint() {
        XCTAssertTrue(ThreadBold.bold(red: 2, lastID: 9, readID: 9))
    }

    func testADismissedThreadIsPlain() {
        XCTAssertFalse(ThreadBold.bold(red: 2, lastID: 9, readID: 5, dismissed: true))
    }
}
