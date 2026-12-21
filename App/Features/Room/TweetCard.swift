import AVKit
import SwiftUI

/// A post on X, read from X's public embed data (GET /api/tweets/:id, web shared/schemas.ts TweetResult).
struct Tweet: Decodable, Equatable {
    struct Author: Decodable, Equatable { let name: String; let handle: String; let avatar: String }
    struct Media: Decodable, Equatable {
        /// photo, video or gif.
        let kind: String
        /// The image, or the mp4 of a video or a GIF.
        let url: String
        var poster: String? = nil
        let width: Double
        let height: Double
    }

    let id: String
    let url: String
    let text: String
    let ts: Double
    let author: Author
    let media: [Media]
}

/// rich-text.tweet-cards (web link-preview/tweets.ts): the posts on X a message links to, and one read of each.
@MainActor
enum Tweets {
    /// At most this many cards under one message (web MAX_TWEETS).
    static let max = 2
    private static let status = try! NSRegularExpression(
        pattern: #"https?://(?:www\.|mobile\.)?(?:x|twitter)\.com/(?:[A-Za-z0-9_]{1,15}|i(?:/web)?)/status(?:es)?/(\d{1,20})"#)

    /// The ids of the posts on X the text links to, in order, without repeats (web tweetIds).
    nonisolated static func ids(_ text: String, max: Int = Tweets.max) -> [String] {
        var ids: [String] = []
        let range = NSRange(text.startIndex..., in: text)
        for match in status.matches(in: text, range: range) {
            guard let r = Range(match.range(at: 1), in: text) else { continue }
            let id = String(text[r])
            if !ids.contains(id) { ids.append(id) }
            if ids.count >= max { break }
        }
        return ids
    }

    private static var cache: [String: Task<Tweet?, Error>] = [:]

    /// One request for each id (web createTweetLoader). A failure that can pass (rate limit, network) is not kept, so
    /// the next view asks again; a post X does not show is kept as none.
    static func load(_ id: String, api: ChatAPI) async -> Tweet? {
        let task = cache[id] ?? Task { try await api.tweet(id) }
        cache[id] = task
        do { return try await task.value } catch {
            cache[id] = nil
            return nil
        }
    }
}

/// The card of a post on X under a message that links to it (web link-preview/TweetCard.svelte): the author, the text
/// and the media; "Abrir no X". Nothing shows until the post arrives, nor when X has no visible post.
struct TweetCard: View {
    let id: String
    let api: ChatAPI
    @State private var tweet: Tweet?
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if let tweet { card(tweet) }
        }
        .task(id: id) {
            guard !HomeModel.usesSampleData else { return }
            tweet = await Tweets.load(id, api: api)
        }
    }

    private func card(_ tweet: Tweet) -> some View {
        let photos = tweet.media.filter { $0.kind == "photo" }
        let clip = tweet.media.first { $0.kind != "photo" }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let avatar = URL(string: tweet.author.avatar), !tweet.author.avatar.isEmpty {
                    AsyncImage(url: avatar) { $0.resizable().scaledToFill() } placeholder: { Theme.muted }
                        .frame(width: 32, height: 32).clipShape(Circle())
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(tweet.author.name).font(.inter(.subheadline).weight(.semibold)).lineLimit(1)
                    Text("@\(tweet.author.handle)" + (tweet.ts > 0 ? " · " + Date(timeIntervalSince1970: tweet.ts / 1000)
                        .formatted(.dateTime.day().month(.abbreviated).year()) : ""))
                        .font(.inter(.caption)).foregroundStyle(Theme.mutedForeground).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { if let url = URL(string: tweet.url) { openURL(url) } } label: {
                    Image(systemName: "arrow.up.right.square").font(.inter(size: 16))
                        .foregroundStyle(Theme.mutedForeground).frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Abrir no X"))
            }
            if !tweet.text.isEmpty {
                Text(tweet.text).font(.inter(.subheadline)).fixedSize(horizontal: false, vertical: true)
            }
            if let clip, let url = URL(string: clip.url) {
                TweetClip(url: url, gif: clip.kind == "gif")
                    .aspectRatio(clip.width > 0 && clip.height > 0 ? clip.width / clip.height : 16 / 9, contentMode: .fit)
                    .frame(maxHeight: 384)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else if !photos.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: photos.count > 1 ? 2 : 1), spacing: 4) {
                    ForEach(photos, id: \.url) { photo in
                        AsyncImage(url: URL(string: photo.url)) { image in
                            if photos.count > 1 {
                                image.resizable().scaledToFill()
                            } else {
                                image.resizable().scaledToFit()
                            }
                        } placeholder: { Theme.muted }
                        .frame(height: photos.count > 1 ? 140 : nil)
                        .frame(maxHeight: 384)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: 448, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.secondaryHover))
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(A11y.Room.tweet(tweet.id))
    }
}

/// A post's video (system controls) or GIF (plays on its own, muted, in a loop), as the web's `<video>`.
private struct TweetClip: View {
    let url: URL
    let gif: Bool
    @State private var player: AVPlayer?
    @State private var looper: AVPlayerLooper?

    var body: some View {
        Group {
            if let player { VideoPlayer(player: player).disabled(gif) } else { Theme.muted }
        }
        .onAppear {
            guard player == nil else { return }
            if gif {
                let queue = AVQueuePlayer()
                queue.isMuted = true
                looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
                player = queue
                queue.play()
            } else {
                player = AVPlayer(url: url)
            }
        }
        .onDisappear { player?.pause() }
    }
}
