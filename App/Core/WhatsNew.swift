import Foundation

/// The newest deco.chat app release (GET /api/tray/latest, the same answer as the download page's /auth/app; decocms/chat
/// `shared/schemas.ts` AppRelease). Only what "O que há de novo" reads: the version and the notes.
struct AppRelease: Decodable, Equatable {
    /// One version's notes (decocms/chat-desktop release-notes/<version>.json): 1-3 lines in pt and en and, optional
    /// (thread 1497d9bb), one sentence under each line by position in `pt_desc`/`en_desc` ("" = none).
    struct Note: Decodable, Equatable {
        var version: String
        var pt: [String]
        var en: [String]
        var pt_desc: [String]?
        var en_desc: [String]?
    }

    var version: String
    var notes: [Note]?
}

/// home.update-notes on a phone (Pam, deco.chat thread 1497d9bb msg 10775): no update banner, only the "O que há de
/// novo" window, opened by Novidades. What it lists: web releaseNotes.ts `itemsAfter` with nothing seen (what the web's
/// Novidades opens too); Android `features/account/WhatsNew.kt`.
enum WhatsNew {
    /// Items in the window, at most (web releaseNotes.ts MAX).
    static let max = 12

    /// One thing that is new: its line and, when the notes have one, its sentence ("" = none).
    struct Item: Equatable, Identifiable {
        var title: String
        var desc: String
        var id: String { title }
    }

    struct Content: Equatable {
        var version: String
        var items: [Item]
    }

    /// The newest version's items (newest by number), in English when the phone is and the notes have it, pt
    /// otherwise; a repeated line once, at most `max`. nil: no notes.
    static func content(_ release: AppRelease?, english: Bool) -> Content? {
        guard let newest = release?.notes?.max(by: { compare($0.version, $1.version) < 0 }) else { return nil }
        let en = english && !newest.en.isEmpty
        let lines = en ? newest.en : newest.pt
        let descs = (en ? newest.en_desc : newest.pt_desc) ?? []
        var items: [Item] = []
        for (i, line) in lines.enumerated() {
            let title = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, items.count < max, !items.contains(where: { $0.title == title }) else { continue }
            let desc = i < descs.count ? descs[i].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            items.append(Item(title: title, desc: desc))
        }
        return items.isEmpty ? nil : Content(version: newest.version, items: items)
    }

    /// "1.11.10" after "1.11.9": by number, part by part.
    static func compare(_ a: String, _ b: String) -> Int {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0 ..< Swift.max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r ? -1 : 1 }
        }
        return 0
    }

    /// The made-up notes `DECO_SAMPLE_DATA=1` shows (`DECO_WHATS_NEW=many|none|failed` for the long list, none, or a first read that
    /// fails).
    static func sample(_ mode: String?) -> AppRelease {
        let all: [(String, String)] = [
            ("Links de sala abrem no app", "Clicou num link de sala no navegador? Ele abre direto no deco.chat do computador."),
            ("Conectar um app já abre o login", "Ao adicionar um app na sala, a tela de login dele aparece na hora."),
            ("App que não carregou tem Tentar de novo", "Se um app da sala não carregar, um botão tenta de novo sem recarregar a página."),
            ("Sala privada não gera link público", "Em sala privada, o link de um app fica só pra quem está na sala."),
            ("Salas grandes sem travar", "Salas com milhares de mensagens rolam lisas, no computador e no celular."),
            ("Voltar e Avançar no topo da sala", "Dois botões levam pra sala ou thread de antes."),
            ("Menos CPU com a janela parada", "Numa sala grande, o app gasta menos bateria."),
            ("Busca acha arquivos", "A busca agora encontra também os arquivos da sala."),
        ]
        let picked = mode == "many" ? all : Array(all.prefix(3))
        if mode == "none" { return AppRelease(version: "1.11.222", notes: []) }
        return AppRelease(version: "1.11.222", notes: [.init(version: "1.11.222", pt: picked.map(\.0), en: [],
                                                             pt_desc: picked.map(\.1), en_desc: nil)])
    }
}
