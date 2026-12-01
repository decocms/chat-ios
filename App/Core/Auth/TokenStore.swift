import Foundation
import Security

/// Tokens live in the Keychain rather than UserDefaults: they are bearer
/// credentials that act as the person, and UserDefaults is a plist any file-level
/// access can read.
///
/// Stored as one JSON blob so the access and refresh tokens can never drift out
/// of sync with each other.
struct TokenStore {
    private let service: String
    private let account: String

    /// The service is injectable so tests can use their own keychain entry.
    /// They cannot share this one: the tests clear the store around every case,
    /// and running them against the default would sign the real user out.
    init(service: String = "cx.deco.ios.tokens", account: String = "person") {
        self.service = service
        self.account = account
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func save(_ session: ChatSession) throws {
        let data = try JSONEncoder().encode(session)
        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData as String] = data
        // Reachable only after first unlock, and never in a device backup.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.status(status)
        }
    }

    func load() -> ChatSession? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data
        else { return nil }
        return try? JSONDecoder().decode(ChatSession.self, from: data)
    }

    func clear() {
        SecItemDelete(query as CFDictionary)
    }
}

enum KeychainError: Error, LocalizedError {
    case status(OSStatus)

    var errorDescription: String? {
        switch self {
        case let .status(status):
            "Keychain error \(status): "
                + (SecCopyErrorMessageString(status, nil) as String? ?? "unknown")
        }
    }
}
