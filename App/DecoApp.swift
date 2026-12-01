import SwiftUI

@main
struct DecoApp: App {
    @State private var auth = AuthModel()
    @State private var lock = AppLock()
    @AppStorage(Prefs.theme) private var theme = Prefs.Theme.auto.rawValue
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                switch auth.state {
                case .signedIn:
                    HomeView(auth: auth, lock: lock)
                case .signedOut, .signingIn, .failed:
                    LoginView(auth: auth)
                }
            }
            .overlay { if lock.locked, auth.state == .signedIn { LockView(lock: lock) } }
            .preferredColorScheme(Prefs.Theme(rawValue: theme)?.scheme)
            .task { auth.restore() }
            .onChange(of: phase) { _, now in
                switch now {
                case .background: lock.didEnterBackground()
                case .active: lock.willEnterForeground()
                default: break
                }
            }
        }
    }
}
