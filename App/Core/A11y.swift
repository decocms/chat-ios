/// Accessibility identifiers used to drive the app from AXe and Maestro.
///
/// Every interactive or assertable element gets one. Coordinate-based taps are
/// flaky; identifier-based taps are not. Adding a case here is part of adding a
/// view — the E2E flows and the agent loop both address the UI through this list.
enum A11y {
    enum Rooms {
        /// Navigation titles are asserted by their visible text, not an identifier.
        static let title = "Rooms"
        static let list = "rooms.list"
        static func row(_ roomID: String) -> String { "rooms.row.\(roomID)" }
    }
}
