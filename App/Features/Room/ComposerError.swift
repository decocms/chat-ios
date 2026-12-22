import Foundation

/// The composer's checks before a file or a message goes (composer.limits), with the web's words: web
/// features/composer/model.ts `composerError` and `fileIssue`, shared/composition.ts `maxBytes`, and the submit checks
/// of web features/composer/drafts.ts (chat-desktop outbox.rs `error_text`).
enum ComposerError {
    /// web shared/composition.ts MESSAGE_FILE_LIMIT.
    static let maxFiles = 10
    /// web shared/composition.ts MAX_FILE_BYTES / MAX_AUDIO_BYTES.
    static let maxFileBytes = 10 * 1024 * 1024
    static let maxAudioBytes = 50 * 1024 * 1024

    static func maxBytes(_ type: String) -> Int { type.hasPrefix("audio/") ? maxAudioBytes : maxFileBytes }

    /// web model.ts `fileIssue`: "file-size: <name>", "file-empty: <name>", or nil when the file can go.
    static func fileIssue(name: String, type: String, size: Int) -> String? {
        if size > maxBytes(type) { return "file-size: \(name)" }
        if size == 0 { return "file-empty: \(name)" }
        return nil
    }

    /// web model.ts `composerError`: the rule for an error code, one short sentence (C11, C12). The warnings standard:
    /// it is the snackbar's (`Snack.Kind.limit`, 4 s, no button), never red text under the composer.
    static func text(_ error: String) -> String {
        switch error {
        case "attachments-limit": return String(localized: "Máximo de 10 arquivos por mensagem.")
        case "attachments-pending": return String(localized: "Aguarde os anexos terminarem.")
        case "reply-missing": return String(localized: "A mensagem respondida foi apagada.")
        default:
            if error.hasPrefix("file-size:") { return String(localized: "Arquivo grande demais (máx. 10MB).") }
            if error.hasPrefix("file-empty:") { return String(localized: "Arquivo vazio.") }
            return error
        }
    }
}
