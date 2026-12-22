import SwiftUI

/// The warnings standard's inline line (decocms/chat-ux `areas/ds/aviso.md`, "A falha aparece onde a ação nasceu"): a
/// failure whose origin (a button, a row, a card, a form) is still on screen shows next to it, in the style of the
/// message's "Não enviada · Tentar de novo · Apagar" line, never in the snackbar. `text`: "Não deu para <ação>." (or a
/// state label, "Não enviada"); `retry`: "Tentar de novo", when the action can be repeated from here.
struct FailureLine: View {
    let text: String
    var retry: (() -> Void)?
    var id: String = A11y.Failure.line

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: text).foregroundStyle(Theme.destructive)
                .fixedSize(horizontal: false, vertical: true)
            if let retry {
                Text(verbatim: "·").foregroundStyle(Theme.mutedForeground)
                Button(String(localized: "Tentar de novo"), action: retry)
                    .buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(Theme.foreground)
                    .accessibilityIdentifier(A11y.Failure.retry)
            }
        }
        .font(.inter(.caption))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }
}
