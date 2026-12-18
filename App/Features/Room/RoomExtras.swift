import SwiftUI

// What the phone's thread list held besides the threads (gone with it, #101), back on the phone (deco.chat msgs 3224,
// 3229): the drafts of removed threads in the composer, as the web's; @vibe's suggestions and the threads' order in
// the room's Mais.

/// composer.drafts (web OrphanDrafts.svelte, in the composer): "Rascunhos de conversas removidas: N" above the field,
/// one "Revisar rascunho" per draft whose thread is gone; the review shows the text with Copiar and Descartar rascunho.
/// Nothing is sent or moved.
struct OrphanDrafts: View {
    let model: RoomModel
    @State private var reviewing: String?
    @State private var copied = false

    var body: some View {
        let orphans = model.orphanDrafts
        if !orphans.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Rascunhos de conversas removidas: \(orphans.count)")
                    .font(.caption).foregroundStyle(Theme.mutedForeground)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(orphans.enumerated()), id: \.element.thread) { i, orphan in
                            Button { copied = false; reviewing = orphan.thread } label: {
                                Text(orphans.count > 1 ? "Revisar rascunho \(i + 1)" : "Revisar rascunho")
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 10).frame(height: 28)
                                    .overlay(Capsule().stroke(Theme.border))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier(A11y.Room.orphan(orphan.thread))
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(A11y.Room.orphans)
            .sheet(item: Binding(get: { reviewing.map(Reviewing.init) }, set: { reviewing = $0?.id })) { item in
                review(item.id, text: orphans.first { $0.thread == item.id }?.text ?? "")
            }
        }
    }

    private func review(_ thread: String, text: String) -> some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("A conversa original não está disponível. Copie ou descarte este rascunho local. Nada será enviado ou movido.")
                    .font(.subheadline).foregroundStyle(Theme.mutedForeground)
                ScrollView {
                    Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                }
                .frame(maxHeight: 240)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.border))
                if copied { Text("Copiado").font(.caption).foregroundStyle(Theme.mutedForeground) }
                HStack {
                    Spacer()
                    Button("Copiar") { UIPasteboard.general.string = text; copied = true }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier(A11y.Room.orphanCopy)
                    Button("Descartar rascunho", role: .destructive) { model.discardDraft(thread); reviewing = nil }
                        .buttonStyle(.borderedProminent).tint(Theme.destructive)
                        .accessibilityIdentifier(A11y.Room.orphanDiscard)
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            .navigationTitle("Revisar rascunho")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fechar") { reviewing = nil } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private struct Reviewing: Identifiable { let id: String }
}

/// A @vibe suggestion's preview, from the room's Mais: Pedir pro meu agent, or Descartar.
struct SuggestionPreview: View {
    let suggestion: Suggestion
    let model: RoomModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(suggestion.title).font(.title3.weight(.bold))
            if let why = suggestion.why { Text(why).foregroundStyle(Theme.mutedForeground) }
            ForEach(suggestion.tasks, id: \.self) { Label($0, systemImage: "circle") }
            Spacer()
            HStack {
                Button("Descartar") { Task { await model.answer(suggestion, accept: false); close() } }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier(A11y.Room.suggestionDismiss)
                Spacer()
                Button("Pedir pro meu agent") { Task { await model.answer(suggestion, accept: true); close() } }
                    .buttonStyle(.borderedProminent).tint(Theme.primary).foregroundStyle(Theme.primaryForeground)
                    .accessibilityIdentifier(A11y.Room.suggestionAccept)
            }
        }
        .padding(24)
        .presentationDetents([.medium])
    }
}

/// "Ordenar threads", from the room's Mais: the open threads in the room's order, dragged into a new one; OK saves it
/// (the done ones keep their place after them).
struct ThreadOrderSheet: View {
    let model: RoomModel
    let close: () -> Void
    @State private var order: [Epic] = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(order) { epic in
                    Text(epic.title).lineLimit(2)
                        .accessibilityIdentifier(A11y.Room.orderRow(epic.id))
                }
                .onMove { order.move(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.plain)
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Ordenar threads")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", action: close) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        let ids = order.map(\.id) + model.epics.filter(\.isDone).map(\.id)
                        Task { await model.reorder(ids) }
                        close()
                    }
                    .accessibilityIdentifier(A11y.Room.reorderSave)
                }
            }
        }
        .onAppear { order = model.epics.filter { !$0.isDone } }
    }
}
