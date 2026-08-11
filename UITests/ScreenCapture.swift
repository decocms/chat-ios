import XCTest

extension XCTestCase {
    /// Writes a screenshot where the host machine can read it.
    ///
    /// `make screenshot` only captures whatever is on screen right now, so any
    /// screen behind navigation is invisible to the agent loop. A UI test can
    /// already get there; this lets it leave a picture behind, which `make uishots`
    /// copies out of the simulator's data directory.
    ///
    /// Writes into the test runner's sandbox — `/tmp` is not writable from here,
    /// and the failure is silent, which cost a debugging round the first time.
    @discardableResult
    func captureScreen(_ name: String) -> URL? {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("deco-ui-\(name).png")
        do {
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: url)
            return url
        } catch {
            // Never fail the test this is merely documenting — but never swallow
            // it either, or the screenshots quietly stop existing.
            XCTContext.runActivity(named: "captureScreen(\(name)) failed: \(error)") { _ in }
            print("captureScreen(\(name)) failed: \(error)")
            return nil
        }
    }
}
