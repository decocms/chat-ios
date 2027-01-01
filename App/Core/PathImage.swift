/// A loaded image is visible only while its versioned path is current.
struct PathImage<Picture> {
    private var picture: (path: String, image: Picture)? = nil

    func image(for path: String?) -> Picture? {
        guard let picture, picture.path == path else { return nil }
        return picture.image
    }

    mutating func set(_ image: Picture?, for path: String?) {
        // SwiftUI cancels the former task when its path changes. The shared image fetch may still finish.
        guard !Task.isCancelled else { return }
        if let path, let image { picture = (path, image) } else { picture = nil }
    }
}
