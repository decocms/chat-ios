import SwiftUI

/// A group conversation's face (dms.group, web GroupAvatar.svelte): the first two
/// other people on the diagonal of the square a DM's face takes, the second over
/// the first with a ring in the background's colour, so a group row lines up with
/// the DM rows next to it.
struct GroupAvatar: View {
    struct Face: Equatable {
        let email: String
        let name: String
        var photoVersion: Double? = nil
    }

    let people: [Face]
    var size: CGFloat = 48
    var ring: Color = Theme.background

    private var face: CGFloat { (size * 0.68).rounded() }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let first = people.first {
                Avatar(email: first.email, name: first.name, photoVersion: first.photoVersion, size: face)
            }
            if people.count > 1 {
                let second = people[1]
                Avatar(email: second.email, name: second.name, photoVersion: second.photoVersion, size: face)
                    .background(Circle().fill(ring).padding(-2))
                    .offset(x: size - face, y: size - face)
            }
        }
        .frame(width: size, height: size, alignment: .topLeading)
        .accessibilityElement()
        .accessibilityLabel(Text("Grupo com \(people.map(\.name).joined(separator: ", "))"))
    }
}
