import XCTest

@testable import Deco

/// Exercises the real Keychain, deliberately — not a stub.
///
/// Sign-in reached its final step and died on -34018 (errSecMissingEntitlement)
/// because simulator builds were unsigned and therefore carried no entitlements.
/// A mocked store would have stayed green through that, so these tests talk to
/// the actual Keychain and run in the app host, where the entitlements apply.
final class TokenStoreTests: XCTestCase {
    private let store = TokenStore()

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
