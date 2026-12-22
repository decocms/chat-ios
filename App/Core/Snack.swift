import Foundation

/// The warnings standard (decocms/chat's "Guia de texto de erro", the same on web, desktop, iOS and Android): a general
/// connection error, or a background action whose origin is no longer on screen, is one short line in the room's
/// snackbar, at the bottom over the conversation, above the composer. One at a time (the newest replaces the one on
/// screen), at most one button ("Tentar de novo"). A failure whose origin is still on screen is not here: it shows next
/// to it (a send error under its message row, "Não enviada · Tentar de novo · Apagar"). Every failure names its action,
/// "Não deu para <ação>." (ErrorText.swift, the one translator); raw server or exception text never reaches the screen,
/// it goes to the log.
struct Snack: Identifiable, Equatable {
    enum Kind: Equatable {
        /// The room's socket is down (or the server doesn't answer): after `connectionDelay`, until it is back.
        case connection
        /// It came back: replaces `connection` for 2 s.
        case connected
        /// Too many calls (429, "muitas chamadas"): wait, no button.
        case rateLimited
        /// A background action (app, card, command) that failed: "Não deu para <ação>.", the sentence of the action.
        case failed(String)
        /// A known refusal of the room (ErrorText.refusal): its own sentence, which says why; nothing to repeat.
        case refused(String)
        /// A limit or a check before something goes (a file too big, too many files, a message too long, the
        /// microphone, dictation): its rule in one sentence, 4 s, no button. Never red under the composer.
        case limit(String)
    }

    let kind: Kind
    /// "Tentar de novo": repeats the action (reconnects, for `connection`). Nil when the app can't repeat it.
    let retry: (() -> Void)?
    let id = UUID()

    init(_ kind: Kind, retry: (() -> Void)? = nil) {
        self.kind = kind
        // Only these carry the button (the guide's catalogue); "Conectado." and "Muitas tentativas." never do.
        self.retry = Self.offersRetry(kind) ? retry : nil
    }

    static func == (a: Snack, b: Snack) -> Bool { a.id == b.id && a.kind == b.kind }

    /// How long the connection must be down before the snackbar says so: a blip that heals by itself says nothing.
    static let connectionDelay: TimeInterval = 2

    /// The catalogue's words (pt is the source language; en in Localizable.xcstrings).
    static func text(_ kind: Kind) -> String {
        switch kind {
        case .connection: String(localized: "Sem conexão. Reconectando…")
        case .connected: String(localized: "Conectado.")
        case .rateLimited: String(localized: "Muitas tentativas. Aguarde um pouco.")
        case let .failed(sentence), let .refused(sentence), let .limit(sentence): sentence
        }
    }

    var text: String { Self.text(kind) }

    /// The button's label, the same for every kind (never "Tentar novamente" nor "Retry").
    static var retryLabel: String { String(localized: "Tentar de novo") }

    /// Seconds on screen; nil stays until something replaces it (the connection, until it is back).
    static func life(_ kind: Kind) -> TimeInterval? {
        switch kind {
        case .connection: nil
        case .connected: 2
        case .rateLimited, .limit: 4
        case .failed, .refused: 8
        }
    }

    /// Which kinds may carry "Tentar de novo".
    static func offersRetry(_ kind: Kind) -> Bool {
        switch kind {
        case .connection, .failed: true
        case .connected, .rateLimited, .refused, .limit: false
        }
    }

    /// SF Symbol on the left: wifi crossed out for the connection, info for the rest.
    static func icon(_ kind: Kind) -> String {
        switch kind {
        case .connection: "wifi.slash"
        case .connected: "wifi"
        default: "info.circle"
        }
    }

    // MARK: Reasons → kind

    /// What a failed action says: rate limited first (whatever the action), then a known refusal (its own sentence),
    /// then offline, else the action's own kind (`fallback`: `.failed("Não deu para <ação>.")`). `status`: the HTTP status, when there was one; `reason`: the server's or exception's
    /// text, read only to classify it.
    static func kind(status: Int? = nil, reason: String?, offline: Bool, fallback: Kind) -> Kind {
        if rateLimited(status: status, reason: reason) { return .rateLimited }
        if let refusal = ErrorText.refusal(reason) { return .refused(refusal) }
        if offline, case .failed = fallback { return .connection }
        return fallback
    }

    /// 429, or a reason that says too many calls (the room's socket and the apps' tools say it in words).
    static func rateLimited(status: Int?, reason: String?) -> Bool {
        if status == 429 { return true }
        guard let reason = reason?.lowercased() else { return false }
        return rateLimitMarks.contains { reason.contains($0) }
    }

    static let rateLimitMarks = ["429", "too many", "rate limit", "rate-limit", "rate_limit", "ratelimit",
                                 "muitas chamadas", "muitas tentativas", "slow down"]
}
