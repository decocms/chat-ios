import SwiftUI

@main
struct DecoApp: App {
    @State private var auth = AuthModel()
    @State private var lock = AppLock()
    @State private var calls = CallHub.shared
    @AppStorage(Prefs.theme) private var theme = Prefs.Theme.auto.rawValue
    @Environment(\.scenePhase) private var phase

    init() {
        // ds.fonts: Inter and CommitMono, the web's files.
        DecoFonts.register()
        // onboarding.welcome: an account this app knew before the welcome's mark counts as welcomed (once).
        Welcome.carryOnStart()
    }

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
            // ds.typography: text with no font of its own is the web's body (Inter).
            .font(.inter(.body))
            // call.persist / call.ring: the call lives above every screen.
            .overlay(alignment: .bottom) {
                if let call = calls.call, calls.inCall, !calls.showStage, calls.ring == nil {
                    CallStrip(call: call, hub: calls).padding(.bottom, 84)
                }
            }
            .overlay(alignment: .bottom) {
                if let ring = calls.ring, auth.state == .signedIn {
                    RingCard(ring: ring) { Task { await calls.decline(auth: auth) } } answer: {
                        Task {
                            await calls.join(room: ring.room, title: ring.name, me: nil, names: [ring.from: ring.name],
                                             avatars: [:], auth: auth)
                        }
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .fullScreenCover(isPresented: $calls.showStage) {
                if let call = calls.call { CallStage(call: call, hub: calls) }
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
