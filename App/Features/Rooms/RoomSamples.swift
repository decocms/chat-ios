import Foundation

/// Stand-in until the live fetch lands. Copied from real board items so the
/// screens are judged against the lengths and tone of actual content — long
/// Portuguese titles, agent write-ups, failed runs.
extension Room {
    static let samples: [Room] = [
        Room(id: "board_9JY4ONKijlBFcm_fXCMj8",
             title: "Otimizar o FCP no post para abaixo de 1.8s (atualmente p75=2250ms)",
             description: "O CSS do Material Symbols está bloqueando o render em todas as páginas.",
             status: .inReview, priority: .high, assigneeId: Room.superAgentID,
             sortOrder: 300,
             threads: [
                 ThreadRef(threadId: "thrd_aM9U3", status: .failed,
                           title: "QA Agent: Otimizar o FCP",
                           lastMessage: "I'll start by finding the PR and its repository.",
                           hasPreview: true, hasMessages: true),
             ]),
        Room(id: "board_ljMrfQ78lpTRGBMoyXszj",
             title: "Reduzir o peso do bundle da home",
             status: .inProgress, priority: .medium, assigneeId: Room.superAgentID,
             sortOrder: 200,
             threads: [
                 ThreadRef(threadId: "thrd_kg9hc", status: .requiresAction,
                           lastMessage: "Preciso confirmar se posso remover o polyfill legado.",
                           hasPreview: true, hasMessages: true),
             ]),
        Room(id: "board_ber-eCHqCjahzgRdBBQZV",
             title: "research today's news",
             description: "research todays news.",
             status: .done, priority: .medium, assigneeId: Room.superAgentID,
             sortOrder: 100,
             threads: [
                 ThreadRef(threadId: "thrd_dlU6k", status: .completed,
                           title: "Super Agent: research today's news",
                           lastMessage: "## Today's News Roundup — politics, markets, tech.",
                           hasMessages: true),
             ]),
        Room(id: "board_CQoQFW", title: "Revisar o onboarding de novos orgs",
             status: .todo, priority: .low, sortOrder: 50),
        Room(id: "board_triage1",
             title: "Investigar erro 500 intermitente no preview de sandbox",
             status: .triage, priority: .urgent, sortOrder: 10),
    ]

    static var sample: Room { samples[0] }
}

extension RoomMessage {
    static let sampleTimeline: [RoomMessage] = timeline(
        comments: [
            Comment(id: "cmt_1", authorId: Room.superAgentID, body: """
            PR: https://github.com/deco-sites/decocms-tanstack/pull/267

            **O que estava travando o FCP:** o CSS do Material Symbols era carregado \
            como `<link rel="stylesheet">` apontando para `fonts.googleapis.com`. \
            Render-blocking + cross-origin.

            **Fix:** o link passa a usar `media="print"` e um script inline promove \
            para `media="all"` quando carrega.
            """,
            createdAt: Date(timeIntervalSince1970: 1_786_000_000)),
            Comment(id: "cmt_2", authorId: "gs5vcnW1WkTzNEdZd7rMp9hHy1jRyaeA",
                    body: "Boa. Dá pra medir o p75 real depois do deploy?",
                    createdAt: Date(timeIntervalSince1970: 1_786_000_600)),
        ],
        activity: [
            Activity(id: "act_1", action: "assignee_changed",
                     data: ["to": Room.superAgentID],
                     occurredAt: Date(timeIntervalSince1970: 1_785_999_000)),
            Activity(id: "act_2", action: "status_changed",
                     data: ["from": "in_progress", "to": "in_review"],
                     occurredAt: Date(timeIntervalSince1970: 1_786_000_100)),
            Activity(id: "act_3", action: "review_changes_requested",
                     data: ["reviewer": "qa", "verified": "true",
                            "notes": "O flash da ligature aparece nas páginas de deck. Vale medir antes de aprovar."],
                     occurredAt: Date(timeIntervalSince1970: 1_786_000_900)),
        ]
    )
}
