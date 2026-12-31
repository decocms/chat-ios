import SwiftUI
import UIKit

/// The prompt to paste in your AI, on one line, and "Copiar prompt" (web welcome/PromptLine.svelte, decocms/chat#1657):
/// the same line in "Adicionar agent", the agents pane's setup card and the room's welcome. The line is selectable
/// (the whole prompt); the button copies it all. Always one line with an ellipsis inside the width it is given: the long
/// prompt never widens its sheet or scrolls sideways (decocms/chat#1671).
struct PromptLine: View {
    let prompt: String
    /// The copy button's identifier (A11y).
    let copyID: String
    @State private var copied = false

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: prompt).font(.inter(.caption, design: .monospaced)).lineLimit(1).truncationMode(.tail)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.muted))
                .textSelection(.enabled)
                .accessibilityIdentifier(A11y.Agents.promptLine)
            Button {
                UIPasteboard.general.string = prompt
                copied = true
            } label: {
                Label(WelcomeCopy.say(copied ? "copied" : "copyPrompt"), systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .buttonStyle(.deco).controlSize(.small)
            .layoutPriority(1)
            .accessibilityIdentifier(copyID)
        }
        .onChange(of: prompt) { _, _ in copied = false }
    }
}
