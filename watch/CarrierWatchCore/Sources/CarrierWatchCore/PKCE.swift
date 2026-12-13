import CryptoKit
import Foundation

/// Proof Key for Code Exchange (RFC 7636), as Carrier's auth.ts uses it.
public enum PKCE {
    public static func randomString(bytes: Int = 32) -> String {
        var rng = SystemRandomNumberGenerator()
        let raw = (0..<bytes).map { _ in UInt8.random(in: 0...255, using: &rng) }
        return Base64URL.encode(Data(raw))
    }

    public static func challenge(for verifier: String) -> String {
        Base64URL.encode(Data(SHA256.hash(data: Data(verifier.utf8))))
    }
}
