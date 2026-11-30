import SwiftUI

@main
struct DecoApp: App {
    @State private var auth = AuthModel()

    var body: some Scene {
        WindowGroup {
            Group {
                switch auth.state {
                case .signedIn:
                    HomeView(auth: auth)
                case .signedOut, .signingIn, .failed:
                    LoginView(auth: auth)
                }
            }
            .task { auth.restore() }
        }
    }
}
