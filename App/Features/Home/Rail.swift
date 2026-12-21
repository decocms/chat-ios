import Foundation

/// Your rail (navigation.reorder, navigation.folders): rooms in your order and
/// your folders, and what a move does to them. Pure; `POST /api/rail` saves the
/// whole rail. Web `app-navigation/railFolders.ts`; Android `Rail.kt`.
enum Rail {
    /// One root item: a room alone (`folder` nil, its one id in `rooms`), or a folder with its rooms.
    struct Item: Equatable {
        let folder: String?
        var rooms: [String]
        var id: String { folder ?? rooms[0] }
    }

    /// What the list draws: a room alone, or a folder with its rooms.
    enum Entry: Identifiable {
        case room(Book)
        case folder(Me.Folder, [Book])

        var id: String {
            switch self {
            case let .room(book): book.id
            case let .folder(folder, _): folder.id
            }
        }
    }

    /// Favoritos (navigation.favorites): the rooms you starred, in the order of their stars. Web home/model.ts
    /// favoriteRooms.
    static func favorites(_ me: Me?) -> [Book] {
        (me?.books ?? []).filter { !$0.isConversation && $0.isFavorite }
            .sorted { ($0.favoriteAt ?? 0) < ($1.favoriteAt ?? 0) }
    }

    /// Rooms (not DMs nor group conversations) and folders by position; a folder's rooms in their own
    /// order. A room whose folder is gone stands alone.
    static func entries(_ me: Me?) -> [Entry] {
        let known = Dictionary((me?.folders ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let rooms = (me?.books ?? []).filter { !$0.isConversation }
            .sorted { ($0.position ?? 1e9, $0.createdAt) < ($1.position ?? 1e9, $1.createdAt) }
        var inside: [String: [Book]] = [:]
        var placed: [(Double, Entry)] = []
        for room in rooms {
            if let id = room.railFolder, known[id] != nil {
                inside[id, default: []].append(room)
            } else {
                placed.append((room.position ?? 1e9, .room(room)))
            }
        }
        for folder in me?.folders ?? [] {
            guard let list = inside[folder.id] else { continue }
            placed.append((folder.position ?? list[0].position ?? 1e9, .folder(folder, list)))
        }
        // Stable: ties keep the order they came in.
        return placed.enumerated().sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }.map(\.element.1)
    }

    static func shape(_ entries: [Entry]) -> [Item] {
        entries.map {
            switch $0 {
            case let .room(book): Item(folder: nil, rooms: [book.id])
            case let .folder(folder, rooms): Item(folder: folder.id, rooms: rooms.map(\.id))
            }
        }
    }

    static func folder(of room: String, in shape: [Item]) -> String? {
        shape.first { $0.folder != nil && $0.rooms.contains(room) }?.folder
    }

    /// A new folder's id as the web makes it (`f` + 11 of [a-z0-9]).
    static func newFolderID() -> String {
        "f" + String((0 ..< 11).map { _ in "abcdefghijklmnopqrstuvwxyz0123456789".randomElement()! })
    }

    /// `room` taken out of wherever it is. A folder left with one room dissolves into it; with none, goes.
    private static func without(_ shape: [Item], _ room: String) -> [Item] {
        shape.flatMap { item -> [Item] in
            if item.folder == nil { return item.rooms[0] == room ? [] : [item] }
            guard item.rooms.contains(room) else { return [item] }
            let rest = item.rooms.filter { $0 != room }
            switch rest.count {
            case 0: return []
            case 1: return [Item(folder: nil, rooms: rest)]
            default: return [Item(folder: item.folder, rooms: rest)]
            }
        }
    }

    /// Where something that left `folder` goes: right after it, or in its place when it dissolved.
    private static func after(_ shape: [Item], _ rest: [Item], _ folder: String) -> Int {
        let at = shape.firstIndex { $0.id == folder } ?? rest.count
        return min(rest.count < shape.count ? at : at + 1, rest.count)
    }

    /// "Mover ▸ <pasta>": the room joins that folder, last.
    static func moveToFolder(_ shape: [Item], room: String, folder: String) -> [Item] {
        if self.folder(of: room, in: shape) == folder { return shape }
        return without(shape, room).map { $0.folder == folder ? Item(folder: folder, rooms: $0.rooms + [room]) : $0 }
    }

    /// "Mover ▸ Nova pasta": a folder with just this room, in its place (or right after the folder it left).
    static func newFolder(_ shape: [Item], room: String, id: String) -> [Item] {
        guard let from = folder(of: room, in: shape) else {
            return shape.map { $0.folder == nil && $0.rooms[0] == room ? Item(folder: id, rooms: [room]) : $0 }
        }
        var rest = without(shape, room)
        rest.insert(Item(folder: id, rooms: [room]), at: after(shape, rest, from))
        return rest
    }

    /// "Tirar da pasta": the room stands alone right after the folder.
    static func takeOut(_ shape: [Item], room: String) -> [Item] {
        guard let from = folder(of: room, in: shape) else { return shape }
        var rest = without(shape, room)
        rest.insert(Item(folder: nil, rooms: [room]), at: after(shape, rest, from))
        return rest
    }

    /// "Excluir pasta": its rooms stand alone where it was, in their order. Nothing else moves.
    static func dissolve(_ shape: [Item], folder: String) -> [Item] {
        shape.flatMap { item -> [Item] in
            item.folder == folder ? item.rooms.map { Item(folder: nil, rooms: [$0]) } : [item]
        }
    }

    /// "Desfazer" of `dissolve`: `rooms` (in their order) go back into `folder`, where the first of them stands.
    /// A room no longer alone on the rail (moved meanwhile, or gone) stays where it is now.
    static func regroup(_ shape: [Item], folder: String, rooms: [String]) -> [Item] {
        let alone = Set(shape.filter { $0.folder == nil }.map { $0.rooms[0] })
        let back = rooms.filter { alone.contains($0) }
        let isBack = { (item: Item) in item.folder == nil && back.contains(item.rooms[0]) }
        guard !back.isEmpty, !shape.contains(where: { $0.folder == folder }),
              let at = shape.firstIndex(where: isBack) else { return shape }
        var rest = shape.filter { !isBack($0) }
        rest.insert(Item(folder: folder, rooms: back), at: shape[..<at].filter { !isBack($0) }.count)
        return rest
    }

    /// The most a folder's name holds (decocms/chat src/railFolders.ts `folderName`).
    static let nameMax = 40

    /// A folder's name as the server keeps it: one line, no markup characters, at most `nameMax`; blank = nil.
    static func folderName(_ raw: String?) -> String? {
        let oneLine = (raw ?? "").split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
        let clean = String(oneLine.unicodeScalars.filter { !"<>\"".unicodeScalars.contains($0) && !CharacterSet.controlCharacters.contains($0) })
        let name = String(clean.trimmingCharacters(in: .whitespaces).prefix(nameMax)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    /// A new folder's colour: the first of the palette none of your folders has, else round the palette again.
    static func nextTint(_ folders: [Me.Folder]) -> String {
        let palette = Tint.allCases
        let used = Set(folders.compactMap(\.tint))
        return (palette.first { !used.contains($0.rawValue) } ?? palette[folders.count % palette.count]).rawValue
    }

    /// The ids `id` moves among: its folder's rooms, or the root items.
    static func siblings(_ shape: [Item], _ id: String) -> [String] {
        if let f = folder(of: id, in: shape), let item = shape.first(where: { $0.folder == f }) { return item.rooms }
        return shape.map(\.id)
    }

    /// A drag, or "Para cima / Para baixo": `id` to index `to` among its siblings.
    static func place(_ shape: [Item], id: String, to: Int) -> [Item] {
        if let f = folder(of: id, in: shape) {
            return shape.map { item in
                guard item.folder == f else { return item }
                var rooms = item.rooms.filter { $0 != id }
                rooms.insert(id, at: max(0, min(to, rooms.count)))
                return Item(folder: f, rooms: rooms)
            }
        }
        guard let from = shape.firstIndex(where: { $0.id == id }) else { return shape }
        var next = shape
        let item = next.remove(at: from)
        next.insert(item, at: max(0, min(to, next.count)))
        return next
    }

    static func step(_ shape: [Item], id: String, by delta: Int) -> [Item] {
        guard let at = siblings(shape, id).firstIndex(of: id) else { return shape }
        return place(shape, id: id, to: at + delta)
    }

    static func canStep(_ shape: [Item], id: String, by delta: Int) -> Bool {
        let list = siblings(shape, id)
        guard let at = list.firstIndex(of: id) else { return false }
        return list.indices.contains(at + delta)
    }

    /// The rail drawn at once, before the server's copy: positions in the new
    /// order (a folder's rooms right after it), each room's folder, the folders.
    static func applied(_ me: Me, _ shape: [Item]) -> Me {
        var position: [String: (Double, String?)] = [:]
        var folders: [String: Double] = [:]
        var at = 0.0
        for item in shape {
            if let f = item.folder {
                folders[f] = at; at += 1
                for room in item.rooms { position[room] = (at, f); at += 1 }
            } else {
                position[item.rooms[0]] = (at, nil); at += 1
            }
        }
        var next = me
        let known = Dictionary((me.folders ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        next.books = me.books.map { book in
            guard let (p, f) = position[book.id] else { return book }
            var b = book
            b.position = p
            b.railFolder = f
            return b
        }
        next.folders = folders.sorted { $0.value < $1.value }.map { id, p in
            var folder = known[id] ?? Me.Folder(id: id)
            folder.position = p
            return folder
        }
        return next
    }

    /// `POST /api/rail`'s body.
    static func body(_ shape: [Item]) -> [String: Any] {
        ["items": shape.map { item -> [String: Any] in
            if let f = item.folder { return ["folder": f, "rooms": item.rooms] }
            return ["room": item.rooms[0]]
        }]
    }
}
