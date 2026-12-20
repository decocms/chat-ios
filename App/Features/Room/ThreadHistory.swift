/// navigation.history: the threads opened before the one on screen, inside one room, the newest last. Ports the web's
/// thread history (web/features/app-navigation/router.ts and web/features/room-layout/history.ts: each thread switch is
/// a history entry, back returns to the thread before) the way Android keeps it (features/room/RoomModel.kt `history`).
/// The thread on screen is never in it, and no thread is in it twice.
struct ThreadHistory: Equatable {
    /// Android's `RoomModel.HISTORY`.
    static let limit = 50

    private(set) var stack: [String] = []
    /// The main entry in the stack is the room's threads list (web `?threads=1`, decocms/chat#1522), not its chat: a
    /// thread opened from the list goes back to the list. Main is in the stack once, so one flag is enough.
    private(set) var mainIsList = false

    /// ← returns to the room's threads list.
    var toList: Bool { previous == RoomModel.main && mainIsList }

    /// The thread ← returns to; nil when there is none (← then leaves the thread for main, or the room).
    var previous: String? { stack.last }

    /// A switch from `current` to `thread`: `current` goes on top, and `thread` leaves the stack (it is on screen now).
    /// Opening the thread already on screen records nothing.
    mutating func push(from current: String, to thread: String, fromList: Bool = false) {
        guard thread != current else { return }
        if current == RoomModel.main { mainIsList = fromList }
        stack.removeAll { $0 == thread || $0 == current }
        stack.append(current)
        if stack.count > Self.limit { stack.removeFirst(stack.count - Self.limit) }
    }

    /// Back: the thread before, taken off the stack.
    mutating func pop() -> String? { stack.popLast() }

    /// A thread that is gone (deleted, undone) is no place to go back to.
    mutating func forget(_ thread: String) { stack.removeAll { $0 == thread } }
}
