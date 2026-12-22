import Foundation

/// The app's one error translator (the warnings standard, decocms/chat-ux `docs/guia-texto-de-erro.md`; the same rules
/// as web `features/snackbar/refusals.ts` and desktop `src/snackbar.rs`): a failed action's words on screen.
///
/// - Every failure names its action: "Não deu para <ação>." / "Couldn't <action>.", the sentence the call site knows.
/// - Too many calls is "Muitas tentativas. Aguarde um pouco.", whatever the action.
/// - A refusal the room is known to give says why, in its own sentence (`refusal`).
/// - The server's or the exception's own text never reaches the screen: it is only read here to classify it, and it
///   goes to the log (SnackReasons.swift, `ErrorText.say(_:_:context:)`).
///
/// Pure (Foundation only): UITests/SnackTests.swift compiles it too.
enum ErrorText {
    /// The room's known refusals: the server's text as a lower-case prefix (it may add detail after it), and the
    /// person's sentence. The list of web `features/snackbar/refusals.ts`.
    static let refusals: [(server: String, text: () -> String)] = [
        ("this room is archived", { String(localized: "Esta sala está arquivada.") }),
        ("this conversation is receive-only", { String(localized: "Esta conversa só recebe mensagens.") }),
        ("not a member of this room", { String(localized: "Você não tem acesso a esta sala.") }),
        ("forbidden", { String(localized: "Você não tem acesso a esta sala.") }),
        ("unknown thread", { String(localized: "Esta thread não existe mais.") }),
        ("unknown epic", { String(localized: "Esta thread não existe mais.") }),
        ("thread_killed", { String(localized: "Esta thread não existe mais.") }),
        ("empty message: to remove it", { String(localized: "Para tirar o texto, apague a mensagem.") }),
        ("empty message", { String(localized: "A mensagem está vazia.") }),
        ("blocked:", { String(localized: "Segredos não entram na sala.") }),
        ("you can delete only", { String(localized: "Você só pode apagar suas mensagens.") }),
        ("only its author can edit", { String(localized: "Você só pode editar suas mensagens.") }),
        ("no such message", { String(localized: "Essa mensagem não existe mais.") }),
        ("this message was deleted", { String(localized: "Essa mensagem não existe mais.") }),
        ("unknown message", { String(localized: "Essa mensagem não existe mais.") }),
        ("a thread started from this message", { String(localized: "Apague antes a thread desta mensagem.") }),
        ("this message already has a thread", { String(localized: "Esta mensagem já tem uma thread.") }),
        ("other people wrote in this thread", { String(localized: "Essa thread já tem respostas de outros.") }),
        ("only the person who started this thread (or whose message or agent did) can kill",
         { String(localized: "Só quem abriu a thread pode matá-la.") }),
        ("only the person who started this thread (or whose message or agent did) can bring",
         { String(localized: "Só quem abriu a thread pode trazê-la de volta.") }),
        ("a dm keeps its name", { String(localized: "Uma DM não muda de nome.") }),
        ("a dm has no epics", { String(localized: "Uma DM não tem threads.") }),
        ("too many different reactions", { String(localized: "Esta mensagem já tem reações demais.") }),
        ("20 pins max", { String(localized: "Já são 20 fixados, o máximo.") }),
        ("not a valid url", { String(localized: "Use um link http ou https válido.") }),
        ("only http(s) links", { String(localized: "Use um link http ou https válido.") }),
        ("not your open question", { String(localized: "Essa pergunta já foi fechada.") }),
        ("only the room owner sees a message's history", { String(localized: "Só o dono da sala vê o histórico.") }),
        ("suggestion changed", { String(localized: "A sugestão mudou.") }),
    ]

    /// The known refusal's sentence, or nil: never the server's text.
    static func refusal(_ reason: String?) -> String? {
        guard let low = reason?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !low.isEmpty else { return nil }
        return refusals.first { low.hasPrefix($0.server) }?.text()
    }

    /// The words for a failed action, where a line next to its origin is the place (a form's footer, a pane, a card):
    /// "Muitas tentativas" when there were too many calls, a known refusal's own sentence, else `failure` (the call
    /// site's "Não deu para <ação>."). `status` and `reason` are only read, never shown.
    static func text(status: Int? = nil, reason: String?, failure: String) -> String {
        if Snack.rateLimited(status: status, reason: reason) { return Snack.text(.rateLimited) }
        return refusal(reason) ?? failure
    }
}
