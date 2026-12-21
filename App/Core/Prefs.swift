import AudioToolbox
import LocalAuthentication
import SwiftUI

/// This device's preferences ("Este aparelho"), kept in UserDefaults: they are
/// not secrets and not shared across devices.
enum Prefs {
    static let theme = "prefs.theme"
    static let faceID = "prefs.faceID"
    static let sound = "prefs.sound"

    enum Theme: String, CaseIterable, Identifiable {
        case auto, light, dark
        var id: String { rawValue }
        var label: LocalizedStringKey {
            switch self {
            case .auto: "Automático"
            case .light: "Claro"
            case .dark: "Escuro"
            }
        }
        var scheme: ColorScheme? {
            switch self {
            case .auto: nil
            case .light: .light
            case .dark: .dark
            }
        }
    }
}

/// The local lock (account.device-lock): with it on, opening the app, or coming
/// back after 5 minutes away, asks for Face ID (or the passcode) first.
@MainActor
@Observable
final class AppLock {
    static let grace: TimeInterval = 5 * 60

    var locked: Bool
    private var leftAt: Date?

    init() {
        locked = UserDefaults.standard.bool(forKey: Prefs.faceID)
            && ProcessInfo.processInfo.environment["DECO_SAMPLE_DATA"] == nil
    }

    var enabled: Bool { UserDefaults.standard.bool(forKey: Prefs.faceID) }

    func didEnterBackground(now: Date = Date()) { leftAt = now }

    func willEnterForeground(now: Date = Date()) {
        guard enabled, let leftAt else { return }
        if now.timeIntervalSince(leftAt) >= Self.grace { locked = true }
    }

    func unlock() async {
        let context = LAContext()
        let ok = (try? await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                     localizedReason: String(localized: "Desbloquear o deco.chat"))) ?? false
        if ok { locked = false }
    }

    /// Turning it on proves the person can unlock first, so nobody locks
    /// themselves out of their own app.
    func setEnabled(_ on: Bool) async -> Bool {
        if on {
            let context = LAContext()
            var error: NSError?
            guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
            guard (try? await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                      localizedReason: String(localized: "Ativar a trava do deco.chat"))) == true
            else { return false }
        }
        UserDefaults.standard.set(on, forKey: Prefs.faceID)
        return true
    }
}

struct LockView: View {
    let lock: AppLock

    var body: some View {
        VStack(spacing: 18) {
            Image("Mark").resizable().scaledToFit().frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            Text("deco.chat está travado").font(.inter(.headline))
            Button {
                Task { await lock.unlock() }
            } label: {
                Label("Desbloquear", systemImage: "faceid")
                    .font(.inter(.body).weight(.semibold))
                    .padding(.horizontal, 24).frame(height: 48)
                    .background(Capsule().fill(Theme.primary))
                    .foregroundStyle(Theme.primaryForeground)
            }
            .accessibilityIdentifier(A11y.Account.unlock)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .task { await lock.unlock() }
    }
}

/// notifications.sound: a chime and a tap when something in another room is
/// for you (/ws-me `alert`), unless that room is on screen.
@MainActor
enum Chime {
    /// The room on screen, set by RoomView.
    static var openRoom: String?

    static var enabled: Bool { UserDefaults.standard.object(forKey: Prefs.sound) as? Bool ?? true }

    /// Returns whether it rang (for the tests).
    @discardableResult
    static func ring(for book: String) -> Bool {
        guard enabled, book != openRoom else { return false }
        AudioServicesPlaySystemSound(1007)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        return true
    }
}
