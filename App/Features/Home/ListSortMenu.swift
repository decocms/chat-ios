import SwiftUI

/// ⇅ "Ordenar e mostrar" (mock ordenar.html, phone): an icon-only round button among the list's header icons, before
/// search; off the default it is pressed (foreground circle, background icon; no blue, no dot). It opens a bottom sheet:
/// Restaurar · "Ordenar e mostrar" · OK, then Mostrar and Ordenar, a ✓ on the choice; a tap re-sorts the list behind
/// the sheet at once. The choice is kept per list and per person (ListPrefs).
struct ListSortButton: View {
    @Binding var prefs: ListPrefs
    let list: ListPrefs.List
    @State private var open = false

    var body: some View {
        let on = !prefs.effective(for: list).isDefault
        Button { open = true } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(on ? Theme.background : Theme.mutedForeground)
                .frame(width: 40, height: 40)
                .background(Circle().fill(on ? Theme.foreground : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on ? Text("Ordenar e mostrar (alterado)") : Text("Ordenar e mostrar"))
        .accessibilityIdentifier(A11y.ListSort.button(list.key))
        .sheet(isPresented: $open) { ListSortSheet(prefs: $prefs, list: list) }
    }
}

extension ListPrefs.Show {
    var label: LocalizedStringKey {
        switch self {
        case .all: "Todas"
        case .you: "Esperando você"
        case .them: "Esperando resposta"
        }
    }

    var hint: LocalizedStringKey {
        switch self {
        case .all: "Tudo desta lista"
        case .you: "Pedem algo a você"
        case .them: "Você escreveu por último"
        }
    }
}

extension ListPrefs.Sort {
    var label: LocalizedStringKey {
        switch self {
        case .recent: "Recentes"
        case .notif: "Notificações primeiro"
        case .open: "Abertas primeiro"
        }
    }

    var hint: LocalizedStringKey {
        switch self {
        case .recent: "Mais novo primeiro"
        case .notif: "@ e números no topo"
        case .open: "Abertas por recência, feitas no fim"
        }
    }
}

extension ListPrefs.List {
    /// The sheet's foot: whom the choice is for.
    var scope: LocalizedStringKey {
        switch self {
        case .inbox: "Só para Pra você, só para você"
        case .dms: "Só para suas DMs, só para você"
        case .room: "Só para esta sala, só para você"
        }
    }
}

struct ListSortSheet: View {
    @Binding var prefs: ListPrefs
    let list: ListPrefs.List
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let current = prefs.effective(for: list)
        NavigationStack {
            List {
                Section {
                    ForEach(ListPrefs.Show.allCases) { show in
                        option(show.label, hint: show.hint, isDefault: show == .all, on: current.show == show) {
                            prefs.show = show
                        }
                        .accessibilityIdentifier(A11y.ListSort.show(show.rawValue))
                    }
                } header: { Text("Mostrar") }
                Section {
                    ForEach(list.sorts()) { sort in
                        option(sort.label, hint: sort.hint, isDefault: sort == .recent, on: current.sort == sort) {
                            prefs.sort = sort
                        }
                        .accessibilityIdentifier(A11y.ListSort.sort(sort.rawValue))
                    }
                } header: { Text("Ordenar") } footer: { Text(list.scope) }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Ordenar e mostrar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    // "Reset" in English: "Restaurar" alone is an archived room's "Restore".
                    Button(String(localized: "listSort.reset", defaultValue: "Restaurar")) { prefs = .standard }
                        .disabled(current.isDefault)
                        .accessibilityIdentifier(A11y.ListSort.reset)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Text("OK").fontWeight(.semibold) }
                        .accessibilityIdentifier(A11y.ListSort.done)
                }
            }
        }
        .tint(Theme.foreground)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .accessibilityIdentifier(A11y.ListSort.sheet)
    }

    private func option(_ label: LocalizedStringKey, hint: LocalizedStringKey, isDefault: Bool, on: Bool,
                        pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(label).foregroundStyle(Theme.foreground)
                        if isDefault { Text("padrão").font(.inter(.caption)).foregroundStyle(Theme.subtleForeground) }
                    }
                    Text(hint).font(.inter(.footnote)).foregroundStyle(Theme.mutedForeground)
                }
                Spacer(minLength: 0)
                // The ✓ in the foreground colour, never the accent.
                Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Theme.foreground)
                    .opacity(on ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The line under the list's header when the choice is not the default: a small grey chip per changed group
/// ("Abertas primeiro ×", "Esperando você ×"); the × puts that group back to its default.
struct ListSortActiveLine: View {
    @Binding var prefs: ListPrefs
    let list: ListPrefs.List

    var body: some View {
        let current = prefs.effective(for: list)
        if !current.isDefault {
            HStack(spacing: 6) {
                if current.show != .all {
                    chip(current.show.label, clear: "Mostrar todas", id: A11y.ListSort.clearShow) { prefs.show = .all }
                }
                if current.sort != .recent {
                    chip(current.sort.label, clear: "Voltar para Recentes", id: A11y.ListSort.clearSort) { prefs.sort = .recent }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(A11y.ListSort.active)
        }
    }

    private func chip(_ label: LocalizedStringKey, clear: LocalizedStringKey, id: String,
                      reset: @escaping () -> Void) -> some View {
        HStack(spacing: 2) {
            Text(label).font(.inter(.caption)).foregroundStyle(Theme.mutedForeground)
            Button(action: reset) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(width: 22, height: 22).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(clear))
            .accessibilityIdentifier(id)
        }
        .padding(.leading, 10).padding(.trailing, 2)
        .frame(height: 26)
        .background(Capsule().fill(Theme.card))
        .overlay(Capsule().stroke(Theme.border))
    }
}

/// A filter that leaves the list empty: a short line and "Mostrar todas".
struct ListSortEmpty: View {
    let show: ListPrefs.Show
    let showAll: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            (show == .them ? Text("Nada esperando resposta agora.") : Text("Nada esperando você agora."))
                .font(.inter(.subheadline)).foregroundStyle(Theme.mutedForeground)
                .accessibilityIdentifier(A11y.ListSort.empty)
            Button("Mostrar todas", action: showAll)
                .font(.inter(.subheadline).weight(.medium))
                .buttonStyle(.bordered)
                .accessibilityIdentifier(A11y.ListSort.showAll)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}
