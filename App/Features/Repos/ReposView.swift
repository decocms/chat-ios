import SwiftUI

/// The entry point: your org's repos. Tap one to see its rooms.
struct ReposView: View {
    let repos: [Repo]

    init(repos: [Repo] = Repo.samples) {
        self.repos = repos
    }

    var body: some View {
        NavigationStack {
            List(repos) { repo in
                NavigationLink(value: repo) {
                    RepoRow(repo: repo)
                }
                .accessibilityIdentifier(A11y.Repos.row(repo.id))
            }
            .listStyle(.plain)
            .accessibilityIdentifier(A11y.Repos.list)
            .navigationTitle(A11y.Repos.title)
            .navigationDestination(for: Repo.self) { repo in
                RoomsView(repo: repo)
            }
        }
    }
}

private struct RepoRow: View {
    let repo: Repo

    var body: some View {
        HStack(spacing: 12) {
            StudioIconView(icon: repo.icon, isRepo: repo.slug != nil)

            VStack(alignment: .leading, spacing: 2) {
                Text(repo.title)
                    .font(.body.weight(.medium))
                if let slug = repo.slug {
                    Text(slug)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    ReposView()
}
