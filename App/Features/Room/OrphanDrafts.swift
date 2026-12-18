import SwiftUI

/// composer.drafts, as the web's OrphanDrafts.svelte (under the composer's field): "Rascunhos de conversas removidas: N"
/// and one "Revisar rascunho: <thread>" per draft whose thread is gone, wrapping; the review shows the draft, read-only,
/// with Copiar and Descartar rascunho. Nothing is sent or moved.
struct OrphanDrafts: View {
    let model: RoomModel
    @State private var reviewing: String?
    @State private var notice = ""

    var body: some View {
        let orphans = model.orphanDrafts
        if !orphans.isEmpty {
            VStack(spacing: 0) {
                Rectangle().fill(Theme.border).frame(height: 1)
                Wrap(spacing: 8) {
                    Text("Rascunhos de conversas removidas: \(orphans.count)")
                    ForEach(orphans, id: \.thread) { orphan in
                        Button { notice = ""; reviewing = orphan.thread } label: {
                            Text("Revisar rascunho: \(orphan.thread)").font(.footnote.weight(.medium))
                                .foregroundStyle(Theme.foreground)
                                .padding(.horizontal, 10).frame(height: 32)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.background))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.input))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier(A11y.Room.orphan(orphan.thread))
                    }
                }
                .font(.subheadline).foregroundStyle(Theme.mutedForeground)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(A11y.Room.orphans)
            .sheet(item: Binding(get: { reviewing.map(Reviewing.init) }, set: { reviewing = $0?.id })) { item in
                if let orphan = orphans.first(where: { $0.thread == item.id }) {
                    review(orphan.thread, text: "Thread: \(orphan.thread)\n\n\(orphan.text)")
                }
            }
        }
    }

    private func review(_ thread: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                Text("Revisar rascunho").font(.headline)
                Spacer()
                Button { reviewing = nil } label: { Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)) }
                    .foregroundStyle(Theme.mutedForeground)
                    .accessibilityLabel("Fechar")
            }
            Text("A conversa original não está disponível. Copie ou descarte este rascunho local. Nada será enviado ou movido. Descartar não desfaz um upload ou uma mensagem já enviada.")
                .font(.subheadline).foregroundStyle(Theme.mutedForeground)
            ScrollView {
                Text(verbatim: text).textSelection(.enabled).font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            .frame(height: 180)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.input))
            .accessibilityLabel("Rascunho original")
            .accessibilityIdentifier(A11y.Room.orphanText)
            if !notice.isEmpty { Text(notice).font(.subheadline).foregroundStyle(Theme.mutedForeground) }
            HStack(spacing: 8) {
                Spacer()
                Button("Copiar") { UIPasteboard.general.string = text; notice = String(localized: "Copiado") }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier(A11y.Room.orphanCopy)
                Button("Descartar rascunho", role: .destructive) { model.discardDraft(thread); reviewing = nil }
                    .buttonStyle(.borderedProminent).tint(Theme.destructive)
                    .accessibilityIdentifier(A11y.Room.orphanDiscard)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .presentationDetents([.medium])
    }

    private struct Reviewing: Identifiable { let id: String }
}

/// Children left to right, wrapping onto the next line (the web's `flex flex-wrap items-center`).
private struct Wrap: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        rows(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, frame) in rows(subviews, width: bounds.width).frames.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                                  proposal: ProposedViewSize(frame.size))
        }
    }

    private func rows(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        var lineStart = 0
        func center() { for i in lineStart..<frames.count { frames[i].origin.y = y + (line - frames[i].height) / 2 } }
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width {
                center()
                y += line + spacing; x = 0; line = 0; lineStart = frames.count
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: CGSize(width: min(size.width, width), height: size.height)))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        center()
        return (frames, CGSize(width: min(widest, width), height: y + line))
    }
}
