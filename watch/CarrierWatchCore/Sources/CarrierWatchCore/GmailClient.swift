import Foundation

/// The Gmail API calls the watch makes, for one account. Like gmail.ts, it
/// retries once with a fresh token on 401 and backs off on 429/5xx.
public struct GmailClient: Sendable {
    public let account: String
    private let session: URLSession
    private let token: @Sendable (_ force: Bool) async throws -> String

    static let api = "https://gmail.googleapis.com/gmail/v1/users/me"

    public init(account: String, session: URLSession = .shared,
                token: @escaping @Sendable (_ force: Bool) async throws -> String) {
        self.account = account
        self.session = session
        self.token = token
    }

    // MARK: transport

    func request(_ path: String, method: String = "GET", json: Data? = nil) async throws -> Data {
        var attempt = 0
        var forceToken = false
        while true {
            var req = URLRequest(url: URL(string: Self.api + path)!)
            req.httpMethod = method
            let accessToken = try await token(forceToken)
            req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
            if let json {
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = json
            }
            let (data, response) = try await session.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { return data }
            if status == 401 && !forceToken {
                forceToken = true
                continue
            }
            if (status == 429 || status >= 500) && attempt < 2 {
                attempt += 1
                try await Task.sleep(nanoseconds: UInt64(400_000_000 * attempt))
                continue
            }
            let message = Self.errorMessage(data) ?? "Gmail request failed (\(status))."
            if status == 401 || (status == 403 && message.range(of: "insufficient|scope", options: [.regularExpression, .caseInsensitive]) != nil) {
                throw MailError.auth(message)
            }
            throw MailError.api(status: status, message: message)
        }
    }

    static func errorMessage(_ data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = obj["error"] as? [String: Any] else { return nil }
        return error["message"] as? String
    }

    static func query(_ items: [(String, String)]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return items.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&")
    }

    // MARK: calls

    /// The latest conversations in Primary, newest first.
    public func inbox(max: Int = 15) async throws -> [ThreadSummary] {
        var items = InboxQuery.labelIDs.map { ("labelIds", $0) }
        items.append(("q", InboxQuery.primary))
        items.append(("maxResults", String(max)))
        let listData = try await request("/threads?" + Self.query(items))
        let list = try JSONDecoder().decode(GmailThreadList.self, from: listData)
        let ids = (list.threads ?? []).map(\.id)
        let headers = ["From", "To", "Subject", "Date"].map { ("metadataHeaders", $0) }
        let me: Set<String> = [account.lowercased()]
        let summaries = try await withThrowingTaskGroup(of: (Int, ThreadSummary).self) { group in
            for (i, id) in ids.enumerated() {
                group.addTask {
                    let data = try await request("/threads/\(id)?" + Self.query([("format", "metadata")] + headers))
                    let t = try JSONDecoder().decode(GmailThread.self, from: data)
                    return (i, GmailParser.summary(t, account: account, myAddresses: me))
                }
            }
            var out: [(Int, ThreadSummary)] = []
            for try await r in group { out.append(r) }
            return out.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
        return summaries
    }

    public func thread(_ id: String) async throws -> MailThread {
        let data = try await request("/threads/\(id)?format=full")
        let t = try JSONDecoder().decode(GmailThread.self, from: data)
        return GmailParser.thread(t, account: account)
    }

    public func markRead(_ id: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["removeLabelIds": ["UNREAD"]])
        _ = try await request("/threads/\(id)/modify", method: "POST", json: body)
    }

    @discardableResult
    public func send(_ draft: ReplyDraft) async throws -> String {
        let raw = Base64URL.encode(Data(MIMEBuilder.build(draft).utf8))
        let body = try JSONSerialization.data(withJSONObject: ["raw": raw, "threadId": draft.threadID])
        let data = try await request("/messages/send", method: "POST", json: body)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return obj?["id"] as? String ?? ""
    }
}
