import CryptoKit
import Foundation

/// An RFC 7636 PKCE pair. The verifier never leaves the device; only its S256
/// challenge rides along with the authorization request, so intercepting the
/// redirect is not enough to redeem the code.
struct PKCE {
    let verifier: String
    let challenge: String

    init() {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        self.init(verifier: Data(bytes).base64URLEncodedString())
    }

    /// Seam for tests: RFC 7636 appendix B pins a known verifier/challenge pair.
    init(verifier: String) {
        self.verifier = verifier
        challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URLEncodedString()
    }
}

extension Data {
    /// base64url without padding — what OAuth wants everywhere.
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
