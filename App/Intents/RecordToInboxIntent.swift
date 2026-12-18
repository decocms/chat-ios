import AppIntents
import Foundation

/// voice-note.action-button: "Gravar no Inbox". Settings > Action Button > Shortcut lists it with no setup
/// (DecoShortcuts). It opens the app straight into the recorder; with the phone locked, iOS asks for Face ID first.
/// The note always goes to your Inbox (VoiceNoteSender).
struct RecordToInboxIntent: AppIntent {
    static let title: LocalizedStringResource = "Gravar no Inbox"
    static let description = IntentDescription("Abre o deco.chat já gravando. Ao parar, a nota vai para o seu Inbox.")

    /// iOS 17 to 25. iOS 26 reads `supportedModes` instead.
    static let openAppWhenRun = true

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @MainActor
    func perform() async throws -> some IntentResult {
        VoiceNoteLauncher.shared.request()
        return .result()
    }
}

struct DecoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RecordToInboxIntent(),
            phrases: [
                "Gravar no Inbox do \(.applicationName)",
                "Gravar nota no \(.applicationName)",
                "Record to \(.applicationName) Inbox",
            ],
            shortTitle: "Gravar no Inbox",
            systemImageName: "mic.fill"
        )
    }
}

/// The intent's ask to the app: open the recorder. It may come before the home exists (a cold launch); the home
/// shows the recorder when it appears, and after sign-in.
@MainActor
@Observable
final class VoiceNoteLauncher {
    static let shared = VoiceNoteLauncher()
    /// The recorder is asked for and not shown yet, or shown.
    var presented = false

    func request() { presented = true }

    /// `cx.deco.ios://record`: the same screen from a link (a Shortcut's "Open URL", the UI tests).
    nonisolated static func isRecordLink(_ url: URL) -> Bool { url.scheme == "cx.deco.ios" && url.host == "record" }
}
