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

    /// web model.ts `composerError`: the line under the composer for an error code; anything else as it came.
    static func text(_ error: String) -> String {
        switch error {
        case "offline": return String(localized: "Sem conexão. Seu rascunho foi mantido.")
        case "attachments-limit": return String(localized: "Anexe no máximo 10 arquivos por mensagem.")
        case "attachments-pending": return String(localized: "Espere os anexos terminarem ou remova-os.")
        case "reply-missing":
            return String(localized: "A mensagem não está mais disponível. Cancele a resposta para continuar.")
        default:
            if error.hasPrefix("file-size:") {
                let name = error.dropFirst("file-size:".count).trimmingCharacters(in: .whitespaces)
                return "\(name): " + String(localized: "Arquivo maior que o limite: 10MB, ou 50MB para áudio.")
            }
            if error.hasPrefix("file-empty:") {
                let name = error.dropFirst("file-empty:".count).trimmingCharacters(in: .whitespaces)
                return "\(name): " + String(localized: "Arquivo vazio.")
            }
            return error
        }
    }
}
