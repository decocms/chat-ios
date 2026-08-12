import XCTest

@testable import Deco

/// Exercises the real Keychain, deliberately — not a stub.
///
/// Sign-in reached its final step and died on -34018 (errSecMissingEntitlement)
/// because simulator builds were unsigned and therefore carried no entitlements.
/// A mocked store would have stayed green through that, so these tests talk to
/// the actual Keychain and run in the app host, where the entitlements apply.
final class TokenStoreTests: XCTestCase {
    /// Deliberately not the app's own entry. These tests clear the store around
    /// every case, and pointing them at the default signed the real user out on
    /// every `make test` — the session vanished between runs and looked like a
    /// Keychain bug.
    private let store = TokenStore(service: "cx.deco.ios.tokens.tests")

    override func setUp() {
        super.setUp()
        store.clear()
    }

    override func tearDown() {
        store.clear()
        super.tearDown()
    }

    private func tokens(access: String = "access-1") -> StudioTokens {
        StudioTokens(
            accessToken: access, refreshToken: "refresh-1",
            idToken: "id-1", expiresIn: 3600
        )
    }

    func testSaveThenLoadRoundTrips() throws {
        try store.save(tokens())
        XCTAssertEqual(store.load(), tokens())
    }

    func testSaveOverwritesRatherThanDuplicating() throws {
        try store.save(tokens(access: "first"))
        try store.save(tokens(access: "second"))
        // A duplicate Keychain item would make this return the stale one.
        XCTAssertEqual(store.load()?.accessToken, "second")
    }

    func testLoadIsNilBeforeAnythingIsStored() {
        XCTAssertNil(store.load())
    }

    func testClearRemovesTheTokens() throws {
        try store.save(tokens())
        store.clear()
        XCTAssertNil(store.load())
    }
}

extension TokenStoreTests {
    /// The regression guard for the above: the test store and the app's store
    /// must not be the same Keychain entry.
    func testTestStoreIsIsolatedFromTheAppsStore() throws {
        let app = TokenStore()
        let existing = app.load()
        defer { if let existing { try? app.save(existing) } }

        try store.save(tokens(access: "test-only"))
        XCTAssertNotEqual(app.load()?.accessToken, "test-only")
    }
}
