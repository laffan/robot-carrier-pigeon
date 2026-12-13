import Foundation

public enum MailError: LocalizedError, Equatable, Sendable {
    /// No saved sign-in for this account (or Google revoked it).
    case signedOut(String)
    /// Sign-in or token refresh failed, with a message a person can act on.
    case auth(String)
    /// The Gmail API answered with an error.
    case api(status: Int, message: String)
    /// Something we didn't expect came back.
    case badResponse(String)

    public var errorDescription: String? {
        switch self {
        case .signedOut(let email): return "\(email) is signed out. Sign in again in Settings."
        case .auth(let message): return message
        case .api(_, let message): return message
        case .badResponse(let message): return message
        }
    }

    public var isAuthProblem: Bool {
        switch self {
        case .signedOut, .auth: return true
        case .api(let status, _): return status == 401
        case .badResponse: return false
        }
    }
}
