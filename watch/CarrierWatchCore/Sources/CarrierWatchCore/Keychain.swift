import Foundation
import Security

/// Refresh tokens live in the watch's Keychain, as they do on the iPad and Mac.
public enum Keychain {
    static let service = "app.carrier.mail.watch"

    public static func get(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func set(_ key: String, _ value: String) throws {
        delete(key)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: Data(value.utf8),
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw MailError.auth("Couldn't save the sign-in on this watch (\(status)).")
        }
    }

    public static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Hands out access tokens, refreshing them from the saved refresh token.
public actor TokenProvider {
    private let oauth: GoogleOAuth
    private let session: URLSession
    private var cache: [String: (token: String, expires: Date)] = [:]

    public init(oauth: GoogleOAuth, session: URLSession = .shared) {
        self.oauth = oauth
        self.session = session
    }

    public static func refreshKey(_ email: String) -> String { "refresh:\(email)" }

    public func remember(_ tokens: Tokens, for email: String) throws {
        if let refresh = tokens.refreshToken {
            try Keychain.set(Self.refreshKey(email), refresh)
        }
        cache[email] = (tokens.accessToken, Date().addingTimeInterval(TimeInterval(tokens.expiresIn)))
    }

    public func accessToken(for email: String, force: Bool = false) async throws -> String {
        if !force, let c = cache[email], c.expires.timeIntervalSinceNow > 60 { return c.token }
        guard let refresh = Keychain.get(Self.refreshKey(email)) else { throw MailError.signedOut(email) }
        let t = try await oauth.refresh(refreshToken: refresh, session: session)
        cache[email] = (t.accessToken, Date().addingTimeInterval(TimeInterval(t.expiresIn)))
        return t.accessToken
    }

    /// Removes the account from this watch. The token is deliberately not
    /// revoked with Google: the watch shares Carrier's app registration, and
    /// revoking the grant would also sign the account out on the iPad or Mac.
    public func forget(_ email: String) {
        cache[email] = nil
        Keychain.delete(Self.refreshKey(email))
    }
}
