import SwiftUI

/// The 5 s "Desfazer" of the summary and its triage (web UndoBar.svelte, decocms/chat#1763; chat-ux inbox.brief-undo),
/// drawn as the app's snackbar (DarkToast, ds-aviso): what was done to which thread ("Concluída · Frete grátis") with
/// "Desfazer" and ✕. A way back that did not go: "Não deu para desfazer." with "Tentar de novo", 10 s. The model keeps
/// it and its time (InboxBriefModel.undo). Over the summary the room draws it at its foot; over the triage, the triage.
struct BriefUndoBar: View {
    let model: InboxBriefModel
    let undo: InboxBriefModel.Undo
    @Environment(\.scenePhase) private var phase

    private var failed: Bool { undo.phase == .failed }

    var body: some View {
        DarkToast(icon: icon, label: label, labelID: A11y.Brief.undoText,
                  button: failed ? Text("Tentar de novo") : Text("Desfazer"), buttonID: A11y.Brief.undo,
                  action: { model.runUndo() }, dismissID: A11y.Brief.undoClose, dismiss: { model.closeUndo() })
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(A11y.Brief.undoBar)
            .onAppear { announce() }
            .onChange(of: undo.id) { _, _ in announce() }
            .onChange(of: undo.phase) { _, now in if now == .failed { announce() } }
            // Back from the background: its time may have ended there.
            .onChange(of: phase) { _, now in if now == .active { model.expireUndo() } }
    }

    private var what: String {
        switch undo.did {
        case .snoozed: String(localized: "Adiada")
        case .kept: String(localized: "Mantida aberta")
        case .dismissed: String(localized: "Dispensada")
        default: String(localized: "Concluída")
        }
    }

    private var icon: String {
        if failed { return "alert-circle" }
        return switch undo.did {
        case .snoozed: "clock"
        case .kept: "x"
        case .dismissed: "bell-off-01"
        default: "check"
        }
    }

    private var label: Text {
        failed ? Text("Não deu para desfazer.") : Text(verbatim: "\(what) · \(undo.row.title)")
    }

    private func announce() {
        let text = failed ? String(localized: "Não deu para desfazer.") : "\(what) · \(undo.row.title). \(String(localized: "Desfazer"))"
        AccessibilityNotification.Announcement(text).post()
    }
}
