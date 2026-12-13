import Foundation

public struct Address: Hashable, Codable, Sendable {
    public var name: String
    public var email: String

    public init(name: String = "", email: String) {
        self.name = name
        self.email = email
    }

    public var display: String { name.isEmpty ? email : name }

    public func same(as other: Address) -> Bool {
        email.caseInsensitiveCompare(other.email) == .orderedSame
    }
}

/// One row of the inbox.
public struct ThreadSummary: Identifiable, Hashable, Sendable {
    /// Unique across accounts.
    public var id: String { account + "|" + threadID }
    public var account: String
    public var threadID: String
    public var subject: String
    public var snippet: String
    /// The latest sender who isn't the account itself (or the account, if only it wrote).
    public var from: Address
    public var fromMe: Bool
    public var date: Date
    public var unread: Bool
    public var messageCount: Int
}

public struct MailMessage: Identifiable, Hashable, Sendable {
    public var id: String
    public var threadID: String
    public var from: Address
    public var to: [Address]
    public var cc: [Address]
    public var replyTo: [Address]
    public var subject: String
    public var date: Date
    /// The Message-ID header, for In-Reply-To.
    public var messageID: String
    public var references: String
    /// The body as plain text (HTML-only mail is converted).
    public var text: String
    public var unread: Bool
    public var isDraft: Bool

    public init(id: String, threadID: String, from: Address, to: [Address] = [], cc: [Address] = [],
                replyTo: [Address] = [], subject: String = "", date: Date = Date(), messageID: String = "",
                references: String = "", text: String = "", unread: Bool = false, isDraft: Bool = false) {
        self.id = id
        self.threadID = threadID
        self.from = from
        self.to = to
        self.cc = cc
        self.replyTo = replyTo
        self.subject = subject
        self.date = date
        self.messageID = messageID
        self.references = references
        self.text = text
        self.unread = unread
        self.isDraft = isDraft
    }
}

public struct MailThread: Identifiable, Hashable, Sendable {
    public var id: String { account + "|" + threadID }
    public var account: String
    public var threadID: String
    public var subject: String
    /// Oldest first, drafts left out.
    public var messages: [MailMessage]

    public init(account: String, threadID: String, subject: String, messages: [MailMessage]) {
        self.account = account
        self.threadID = threadID
        self.subject = subject
        self.messages = messages
    }
}

/// Gmail's Primary tab, as Carrier shows it with Gmail's default tabs: the
/// Inbox without Social and Promotions. (Carrier's per-account tab setting is
/// stored on the iPad or Mac and can't be read from the watch.)
public enum InboxQuery {
    public static let labelIDs = ["INBOX"]
    public static let primary = "-category:social -category:promotions"
}
