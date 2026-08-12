import Foundation
import Observation

@MainActor
@Observable
final class BoardModel {
    enum State: Equatable {
        case loading
        case ready([Room])
        case empty
        case failed(String)
    }

    /// Makes the UI tests render the board without a network round trip. They
    /// test the screen, not Studio, and an injected token is not a real one.
    static let sampleDataVariable = "DECO_SAMPLE_DATA"

    private(set) var state: State = .loading
    private(set) var organizations: [Organization] = []
    private(set) var organization: Organization?

    private let accessToken: String
    private let api: StudioAPI

    private static let selectedOrgKey = "studio.selectedOrgSlug"

    /// `nonisolated` so a SwiftUI `@State` property initializer can build it,
    /// which runs outside the main actor. Same reason as `AuthModel`.
    nonisolated init(accessToken: String) {
        self.accessToken = accessToken
        api = StudioAPI(accessToken: accessToken)
    }

    private var usesSampleData: Bool {
        ProcessInfo.processInfo.environment[Self.sampleDataVariable] != nil
    }

    func load() async {
        if usesSampleData {
            organization = Organization(id: "sample", name: "Sample", slug: "sample")
            state = .ready(Room.samples)
            return
        }

        state = .loading
        do {
            if organizations.isEmpty {
                organizations = try await api.organizations()
            }
            guard let org = organization ?? restoredOrganization() ?? organizations.first else {
                state = .failed("You don't belong to any organization yet.")
                return
            }
            organization = org

            let board = try await api.callTool(
                "TASK_BOARD_ITEM_LIST", org: org.slug, as: BoardItems.self
            )
            state = board.items.isEmpty ? .empty : .ready(board.items)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func select(_ organization: Organization) async {
        self.organization = organization
        UserDefaults.standard.set(organization.slug, forKey: Self.selectedOrgKey)
        await load()
    }

    private func restoredOrganization() -> Organization? {
        guard let slug = UserDefaults.standard.string(forKey: Self.selectedOrgKey) else {
            return nil
        }
        return organizations.first { $0.slug == slug }
    }
}
