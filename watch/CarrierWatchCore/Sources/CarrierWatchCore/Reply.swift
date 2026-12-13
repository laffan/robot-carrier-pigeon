import Foundation

/// A plain-text reply, ready to build into MIME.
public struct ReplyDraft: Equatable, Sendable {
    public var from: Address
    public var to: [Address]
    public var subject: String
    public var inReplyTo: String?
    public var references: String?
    public var threadID: String
    public var body: String
}

public enum Reply {
    /// The message a reply answers: the latest one someone else sent, or the
    /// latest one if the account wrote them all.
    public static func target(in thread: MailThread, myAddresses: Set<String>) -> MailMessage? {
        thread.messages.last { !myAddresses.contains($0.from.email.lowercased()) } ?? thread.messages.last
    }

    /// Who a reply goes to, as Carrier's "Reply" (not "Reply all") decides it.
    public static func recipients(for message: MailMessage, myAddresses: Set<String>) -> [Address] {
        if myAddresses.contains(message.from.email.lowercased()) { return message.to }
        return message.replyTo.isEmpty ? [message.from] : message.replyTo
    }

    public static func subject(_ s: String) -> String {
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        let re = try! NSRegularExpression(pattern: "^(re|aw|sv|antw):\\s*", options: .caseInsensitive)
        if re.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) != nil { return trimmed }
        return "Re: " + trimmed
    }

    public static func draft(thread: MailThread, account: Address, body: String) -> ReplyDraft? {
        let mine: Set<String> = [account.email.lowercased()]
        guard let message = target(in: thread, myAddresses: mine) else { return nil }
        let to = recipients(for: message, myAddresses: mine)
        guard !to.isEmpty else { return nil }
        let references = [message.references, message.messageID].filter { !$0.isEmpty }.joined(separator: " ")
        return ReplyDraft(
            from: account,
            to: to,
            subject: subject(thread.subject == "(no subject)" ? message.subject : thread.subject),
            inReplyTo: message.messageID.isEmpty ? nil : message.messageID,
            references: references.isEmpty ? nil : references,
            threadID: thread.threadID,
            body: body
        )
    }
}

/// Builds the RFC 5322 message Gmail sends. Plain text only: watch replies
/// are a line or two, so there's no Markdown/HTML part as on the iPad.
public enum MIMEBuilder {
    public static func build(_ d: ReplyDraft, date: Date = Date(), messageID: String? = nil) -> String {
        var headers: [String] = []
        headers.append("From: \(formatAddress(d.from))")
        headers.append("To: \(d.to.map(formatAddress).joined(separator: ", "))")
        headers.append("Subject: \(encodeHeader(d.subject))")
        headers.append("Date: \(rfc5322Date(date))")
        headers.append("Message-ID: \(messageID ?? newMessageID(domain: domain(of: d.from.email)))")
        if let r = d.inReplyTo { headers.append("In-Reply-To: \(r)") }
        if let r = d.references { headers.append("References: \(r)") }
        headers.append("MIME-Version: 1.0")
        headers.append("X-Mailer: Carrier for Apple Watch")
        headers.append("Content-Type: text/plain; charset=\"UTF-8\"")
        headers.append("Content-Transfer-Encoding: base64")
        let body = wrap76(Data(d.body.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n", with: "\r\n").utf8).base64EncodedString())
        return headers.joined(separator: "\r\n") + "\r\n\r\n" + body + "\r\n"
    }

    static func domain(of email: String) -> String {
        email.split(separator: "@").last.map(String.init) ?? "carrier.local"
    }

    static func newMessageID(domain: String) -> String {
        let stamp = String(Int(Date().timeIntervalSince1970 * 1000), radix: 36)
        return "<\(stamp).\(PKCE.randomString(bytes: 12))@\(domain)>"
    }

    static func rfc5322Date(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss '+0000'"
        return f.string(from: date)
    }

    static func isASCII(_ s: String) -> Bool { s.unicodeScalars.allSatisfy { $0.isASCII } }

    /// RFC 2047 B-encoding in chunks that stay within the 75-character limit.
    public static func encodeHeader(_ s: String) -> String {
        guard !isASCII(s) else { return s }
        var chunks: [String] = []
        var current = ""
        for ch in s {
            if (current + String(ch)).utf8.count > 45 {
                chunks.append(current)
                current = ""
            }
            current.append(ch)
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks.map { "=?UTF-8?B?\(Data($0.utf8).base64EncodedString())?=" }.joined(separator: "\r\n ")
    }

    public static func formatAddress(_ a: Address) -> String {
        guard !a.name.isEmpty else { return a.email }
        if !isASCII(a.name) { return "\(encodeHeader(a.name)) <\(a.email)>" }
        let specials = CharacterSet(charactersIn: "()<>[]:;@\\,.\"")
        if a.name.rangeOfCharacter(from: specials) != nil {
            let escaped = a.name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(escaped)\" <\(a.email)>"
        }
        return "\(a.name) <\(a.email)>"
    }

    static func wrap76(_ s: String) -> String {
        var lines: [Substring] = []
        var rest = s[...]
        while !rest.isEmpty {
            lines.append(rest.prefix(76))
            rest = rest.dropFirst(76)
        }
        return lines.joined(separator: "\r\n")
    }
}
