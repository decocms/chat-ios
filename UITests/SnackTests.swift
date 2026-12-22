import XCTest

/// Snack (App/Core/Snack.swift, compiled into this target too): the warnings standard's catalogue (decocms/chat "Guia de
/// texto de erro"): which words each reason gets, how long they stay, and which carry "Tentar de novo". The test bundle
/// has no string table, so `String(localized:)` gives the pt source, the catalogue's pt column.
final class SnackTests: XCTestCase {
    func testTheCatalogueWords() {
        XCTAssertEqual(Snack.text(.connection), "Sem conexão. Reconectando…")
        XCTAssertEqual(Snack.text(.connected), "Conectado.")
        XCTAssertEqual(Snack.text(.answerNotSent), "Resposta não enviada.")
        XCTAssertEqual(Snack.text(.rateLimited), "Muitas tentativas. Aguarde um pouco.")
        XCTAssertEqual(Snack.text(.failed("Não deu para apagar a thread.")), "Não deu para apagar a thread.")
        XCTAssertEqual(Snack.retryLabel, "Tentar de novo")
    }

    func testHowLongEachStays() {
        XCTAssertNil(Snack.life(.connection), "the connection's line stays until it is back")
        XCTAssertEqual(Snack.life(.connected), 2)
        XCTAssertEqual(Snack.life(.rateLimited), 4)
        XCTAssertEqual(Snack.life(.answerNotSent), 8)
        XCTAssertEqual(Snack.life(.failed("Não deu para votar.")), 8)
        XCTAssertEqual(Snack.connectionDelay, 2)
    }

    func testOnlyTheRetryableKindsKeepTheButton() {
        var tapped = 0
        for kind in [Snack.Kind.connection, .answerNotSent, .failed("Não deu para votar.")] {
            XCTAssertNotNil(Snack(kind) { tapped += 1 }.retry, "\(kind)")
        }
        for kind in [Snack.Kind.connected, .rateLimited] {
            XCTAssertNil(Snack(kind) { tapped += 1 }.retry, "\(kind) has no button")
        }
        XCTAssertNil(Snack(.failed("Não deu para votar.")).retry, "no button when the action can't be repeated")
    }

    func testTooManyCallsIsRateLimitedWhateverTheAction() {
        XCTAssertEqual(Snack.kind(status: 429, reason: nil, offline: false, fallback: .failed("Não deu para votar.")), .rateLimited)
        XCTAssertEqual(Snack.kind(reason: "429 Too Many Requests", offline: false, fallback: .answerNotSent), .rateLimited)
        XCTAssertEqual(Snack.kind(reason: "rate limited", offline: false, fallback: .failed("Não deu para votar.")), .rateLimited)
        XCTAssertEqual(Snack.kind(reason: "muitas chamadas: espere uns segundos e tente de novo", offline: false,
                                  fallback: .failed("Não deu para votar.")), .rateLimited)
    }

    func testOfflineIsTheConnectionForAnActionAndStaysAnAnswerForAnAnswer() {
        XCTAssertEqual(Snack.kind(reason: nil, offline: true, fallback: .failed("Não deu para votar.")), .connection)
        XCTAssertEqual(Snack.kind(reason: nil, offline: true, fallback: .answerNotSent), .answerNotSent)
    }

    func testAnUnknownReasonIsTheFallbackNeverItsText() {
        XCTAssertEqual(Snack.kind(reason: "internal error", offline: false, fallback: .failed("Não deu para votar.")),
                       .failed("Não deu para votar."))
        XCTAssertEqual(Snack.kind(status: 500, reason: "sala: internal error", offline: false, fallback: .answerNotSent),
                       .answerNotSent)
        XCTAssertFalse(Snack.text(.failed("Não deu para votar.")).contains("internal"))
    }

    func testTheIcons() {
        XCTAssertEqual(Snack.icon(.connection), "wifi.slash")
        XCTAssertEqual(Snack.icon(.failed("Não deu para votar.")), "info.circle")
        XCTAssertEqual(Snack.icon(.rateLimited), "info.circle")
    }
}
