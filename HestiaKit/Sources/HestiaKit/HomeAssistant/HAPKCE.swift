import CryptoKit
import Foundation

/// Proof Key for Code Exchange (RFC 7636, S256). HA's auth API asks native apps
/// to use it: only the app that opened the login page can turn its code into
/// tokens. HA versions without PKCE ignore both fields.
public struct HAPKCE: Equatable, Sendable {
    /// Sent with the code to `/auth/token`; kept only for one sign-in.
    public let verifier: String

    public init(verifier: String) {
        self.verifier = verifier
    }

    /// A fresh verifier: 32 random bytes, base64url, 43 characters.
    public static func make() -> HAPKCE {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return HAPKCE(verifier: base64URL(Data(bytes)))
    }

    /// Sent to `/auth/authorize`: base64url(SHA-256(verifier)).
    public var challenge: String {
        Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
