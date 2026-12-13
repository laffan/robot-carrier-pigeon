import Foundation

public struct Identity: Codable, Hashable, Sendable {
    public var email: String
    public var name: String

    public init(email: String, name: String) {
        self.email = email
        self.name = name
    }
}

public struct Tokens: Sendable {
    public var accessToken: String
    public var expiresIn: Int
    public var refreshToken: String?
    public var idToken: String?
}

/// "Sign in with Google" with Carrier's own app registration (the same iOS
/// OAuth client ID as the iPad and Mac app), using OAuth 2.0 + PKCE. This
/// mirrors src/lib/mail/auth.ts.
public struct GoogleOAuth: Sendable {
    public let clientID: String

    /// Carrier's scopes minus Contacts, which the watch doesn't use. Full Gmail
    /// access is already declared on Carrier's Google registration; the watch
    /// only reads, marks read and sends.
    public static let scopes = ["openid", "email", "profile", "https://mail.google.com/"]

    public init(clientID: String) {
        self.clientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isConfigured: Bool { !clientID.isEmpty && !clientID.hasPrefix("$(") }

    public var redirectScheme: String {
        let suffix = ".apps.googleusercontent.com"
        let id = clientID.hasSuffix(suffix) ? String(clientID.dropLast(suffix.count)) : clientID
        return "com.googleusercontent.apps." + id
    }

    public var redirectURI: String { redirectScheme + ":/oauth2redirect" }

    public func authorizationURL(challenge: String, state: String, prompt: String, loginHint: String? = nil) -> URL {
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        var items = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.scopes.joined(separator: " ")),
            URLQueryItem(name: "include_granted_scopes", value: "true"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "prompt", value: prompt),
            URLQueryItem(name: "access_type", value: "offline"),
        ]
        if let loginHint { items.append(URLQueryItem(name: "login_hint", value: loginHint)) }
        c.queryItems = items
        return c.url!
    }

    /// Reads the authorization code from the redirect Google sent back.
    public func code(fromCallback url: URL, expectedState: String) throws -> String {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let error = value("error") {
            throw MailError.auth(Self.friendlyError(error, value("error_description")))
        }
        guard value("state") == expectedState else {
            throw MailError.auth("Sign-in was interrupted. Please try again.")
        }
        guard let code = value("code"), !code.isEmpty else {
            throw MailError.auth("Google didn't complete the sign-in. Please try again.")
        }
        return code
    }

    public func exchange(code: String, verifier: String, session: URLSession = .shared) async throws -> Tokens {
        try await tokenRequest([
            "code": code,
            "client_id": clientID,
            "redirect_uri": redirectURI,
            "grant_type": "authorization_code",
            "code_verifier": verifier,
        ], session: session)
    }

    public func refresh(refreshToken: String, session: URLSession = .shared) async throws -> Tokens {
        try await tokenRequest([
            "client_id": clientID,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token",
        ], session: session)
    }

    /// The account's address and name from the ID token Google returns at sign-in.
    public static func identity(fromIDToken token: String) throws -> Identity {
        let parts = token.split(separator: ".")
        guard parts.count >= 2,
              let data = Base64URL.decode(String(parts[1])),
              let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let email = claims["email"] as? String
        else { throw MailError.auth("Google didn't say which account signed in. Please try again.") }
        let name = (claims["name"] as? String) ?? email
        return Identity(email: email.lowercased(), name: name)
    }

    static func friendlyError(_ code: String, _ description: String?) -> String {
        switch code {
        case "access_denied":
            return "Sign-in was cancelled or access wasn't granted."
        case "admin_policy_enforced", "org_internal":
            return "Your Google Workspace administrator hasn't allowed Carrier. Ask them to mark it as trusted (Admin console › Security › API controls)."
        case "invalid_grant":
            return "Your sign-in expired. Please sign in again."
        default:
            return description ?? code
        }
    }

    static func formEncode(_ params: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return params.keys.sorted().map { key in
            let v = params[key]!.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
            return "\(key)=\(v)"
        }.joined(separator: "&")
    }

    private struct TokenResponse: Decodable {
        var access_token: String?
        var expires_in: Int?
        var refresh_token: String?
        var id_token: String?
        var error: String?
        var error_description: String?
    }

    private func tokenRequest(_ params: [String: String], session: URLSession) async throws -> Tokens {
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(Self.formEncode(params).utf8)
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let body = try? JSONDecoder().decode(TokenResponse.self, from: data)
        if let error = body?.error {
            throw MailError.auth(Self.friendlyError(error, body?.error_description))
        }
        guard (200..<300).contains(status), let access = body?.access_token else {
            throw MailError.auth("Sign-in failed (\(status)).")
        }
        return Tokens(accessToken: access, expiresIn: body?.expires_in ?? 3600,
                      refreshToken: body?.refresh_token, idToken: body?.id_token)
    }
}
