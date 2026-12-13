import Foundation

// Gmail API JSON (users.threads.get / users.messages).

public struct GmailHeader: Decodable, Sendable {
    public var name: String
    public var value: String
}

public struct GmailBody: Decodable, Sendable {
    public var data: String?
    public var size: Int?
    public var attachmentId: String?
}

public struct GmailPart: Decodable, Sendable {
    public var mimeType: String?
    public var filename: String?
    public var headers: [GmailHeader]?
    public var body: GmailBody?
    public var parts: [GmailPart]?
}

public struct GmailMessage: Decodable, Sendable {
    public var id: String
    public var threadId: String
    public var labelIds: [String]?
    public var snippet: String?
    public var internalDate: String?
    public var payload: GmailPart?
}

public struct GmailThread: Decodable, Sendable {
    public var id: String
    public var snippet: String?
    public var messages: [GmailMessage]?
}

struct GmailThreadList: Decodable {
    struct Ref: Decodable { var id: String }
    var threads: [Ref]?
    var nextPageToken: String?
}

/// Turns Gmail API responses into the app's models. Mirrors the parts of
/// gmail.ts and mime.ts the watch needs.
public enum GmailParser {
    public static func header(_ headers: [GmailHeader]?, _ name: String) -> String {
        headers?.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value ?? ""
    }

    static func decodedHeader(_ headers: [GmailHeader]?, _ name: String) -> String {
        RFC2047.decode(header(headers, name))
    }

    static func date(_ m: GmailMessage) -> Date {
        Date(timeIntervalSince1970: (Double(m.internalDate ?? "0") ?? 0) / 1000)
    }

    /// The readable body of a message: its text/plain part, or its HTML part as text.
    public static func bodyText(_ payload: GmailPart) -> String {
        var plain: String?
        var html: String?
        func walk(_ p: GmailPart) {
            if let parts = p.parts, !parts.isEmpty {
                parts.forEach(walk)
                return
            }
            let type = (p.mimeType ?? "").lowercased()
            let isAttachment = !(p.filename ?? "").isEmpty || p.body?.attachmentId != nil
            guard !isAttachment, let data = p.body?.data, let bytes = Base64URL.decode(data) else { return }
            let charset = Charset.parameter(in: header(p.headers, "Content-Type"))
            if type == "text/plain", plain == nil {
                plain = Charset.string(from: bytes, charset: charset)
            } else if type == "text/html", html == nil {
                html = Charset.string(from: bytes, charset: charset)
            }
        }
        walk(payload)
        if let plain, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return HTMLText.tidy(plain)
        }
        if let html { return HTMLText.plain(html) }
        return ""
    }

    public static func message(_ m: GmailMessage) -> MailMessage {
        let h = m.payload?.headers
        let labels = m.labelIds ?? []
        var text = m.payload.map(bodyText) ?? ""
        if text.isEmpty { text = HTMLText.decodeEntities(m.snippet ?? "") }
        return MailMessage(
            id: m.id,
            threadID: m.threadId,
            from: AddressParser.parse(decodedHeader(h, "From")) ?? Address(email: ""),
            to: AddressParser.parseList(decodedHeader(h, "To")),
            cc: AddressParser.parseList(decodedHeader(h, "Cc")),
            replyTo: AddressParser.parseList(decodedHeader(h, "Reply-To")),
            subject: decodedHeader(h, "Subject"),
            date: date(m),
            messageID: header(h, "Message-ID").isEmpty ? header(h, "Message-Id") : header(h, "Message-ID"),
            references: header(h, "References"),
            text: text,
            unread: labels.contains("UNREAD"),
            isDraft: labels.contains("DRAFT")
        )
    }

    public static func thread(_ t: GmailThread, account: String) -> MailThread {
        let all = (t.messages ?? []).map(message).sorted { $0.date < $1.date }
        let real = all.filter { !$0.isDraft }
        let subject = (all.first?.subject).flatMap { $0.isEmpty ? nil : $0 } ?? "(no subject)"
        return MailThread(account: account, threadID: t.id, subject: subject, messages: real)
    }

    /// An inbox row from a thread fetched with format=metadata.
    public static func summary(_ t: GmailThread, account: String, myAddresses: Set<String>) -> ThreadSummary {
        let msgs = (t.messages ?? []).sorted { date($0) < date($1) }
        let real = msgs.filter { !($0.labelIds ?? []).contains("DRAFT") }
        let shown = real.isEmpty ? msgs : real
        let last = shown.last
        let senders = shown.compactMap { AddressParser.parse(decodedHeader($0.payload?.headers, "From")) }
        let notMe = senders.last { !myAddresses.contains($0.email.lowercased()) }
        let subject = (msgs.first).map { decodedHeader($0.payload?.headers, "Subject") } ?? ""
        return ThreadSummary(
            account: account,
            threadID: t.id,
            subject: subject.isEmpty ? "(no subject)" : subject,
            snippet: HTMLText.decodeEntities(last?.snippet ?? t.snippet ?? ""),
            from: notMe ?? senders.last ?? Address(email: account),
            fromMe: notMe == nil,
            date: last.map(date) ?? Date(timeIntervalSince1970: 0),
            unread: msgs.contains { ($0.labelIds ?? []).contains("UNREAD") },
            messageCount: shown.count
        )
    }
}
