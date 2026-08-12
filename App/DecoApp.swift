import SwiftUI

@main
struct DecoApp: App {
    @State private var auth = AuthModel()

    var body: some Scene {
        WindowGroup {
            Group {
                switch auth.state {
                case let .signedIn(accessToken):
                    RoomsView(accessToken: accessToken)
                case .signedOut, .signingIn, .failed:
                    LoginView(auth: auth)
                }
            }
            .task { auth.restore() }
        }
    }
}
