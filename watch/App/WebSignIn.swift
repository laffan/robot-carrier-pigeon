import AuthenticationServices
import CarrierWatchCore
import Foundation

/// Shows Google's sign-in page in the system web-authentication sheet, as
/// Carrier does on the iPad and Mac (tauri-plugin-auth-session).
@MainActor
final class WebSignIn {
    private var session: ASWebAuthenticationSession?

    func signIn(oauth: GoogleOAuth, loginHint: String? = nil) async throws -> (Identity, Tokens) {
        var tokens = try await authorize(oauth: oauth, prompt: "select_account", loginHint: loginHint)
        // Google usually returns a refresh token for installed apps. If it
        // didn't (an earlier grant exists), ask once more with the consent page.
        if tokens.refreshToken == nil {
            tokens = try await authorize(oauth: oauth, prompt: "consent", loginHint: loginHint)
        }
        guard let idToken = tokens.idToken, tokens.refreshToken != nil else {
            throw MailError.auth("Google didn't complete the sign-in. Please try again.")
        }
        return (try GoogleOAuth.identity(fromIDToken: idToken), tokens)
    }

    private func authorize(oauth: GoogleOAuth, prompt: String, loginHint: String?) async throws -> Tokens {
        let verifier = PKCE.randomString(bytes: 48)
        let state = PKCE.randomString(bytes: 16)
        let url = oauth.authorizationURL(challenge: PKCE.challenge(for: verifier), state: state,
                                         prompt: prompt, loginHint: loginHint)
        let callback = try await present(url: url, scheme: oauth.redirectScheme)
        let code = try oauth.code(fromCallback: callback, expectedState: state)
        return try await oauth.exchange(code: code, verifier: verifier)
    }

    private func present(url: URL, scheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            // The completion handler and a failed start() must not both resume.
            let once = Once()
            let finish: (Result<URL, Error>) -> Void = { result in
                guard !once.done else { return }
                once.done = true
                continuation.resume(with: result)
            }
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { callback, error in
                if let callback {
                    finish(.success(callback))
                } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    finish(.failure(MailError.auth("Sign-in cancelled.")))
                } else {
                    finish(.failure(MailError.auth(error?.localizedDescription ?? "Sign-in failed.")))
                }
            }
            self.session = session
            if !session.start() {
                finish(.failure(MailError.auth("Couldn't open Google's sign-in page.")))
            }
        }
    }
}

private final class Once {
    var done = false
}
