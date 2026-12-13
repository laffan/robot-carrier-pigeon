import CarrierWatchCore
import Foundation
import Observation
import SwiftUI

/// App state: signed-in accounts, the inbox, and quick replies.
@MainActor
@Observable
final class MailStore {
    struct Account: Codable, Hashable, Identifiable {
        var email: String
        var name: String
        var id: String { email }
        var address: Address { Address(name: name == email ? "" : name, email: email) }
    }

    static let defaultQuickReplies = [
        "Thanks!",
        "Got it.",
        "Sounds good.",
        "On my way.",
        "Yes",
        "No",
        "Can't talk now. I'll reply later.",
    ]

    let oauth: GoogleOAuth
    private let tokens: TokenProvider
    private let signInSheet = WebSignIn()
    private let defaults = UserDefaults.standard

    private(set) var accounts: [Account] = []
    private(set) var quickReplies: [String] = []
    private(set) var threads: [ThreadSummary] = []
    private(set) var loading = false
    private(set) var signingIn = false
    private(set) var lastRefresh: Date?
    var error: String?

    init() {
        let id = Bundle.main.object(forInfoDictionaryKey: "GoogleClientID") as? String ?? ""
        oauth = GoogleOAuth(clientID: id)
        tokens = TokenProvider(oauth: oauth)
        accounts = load([Account].self, "accounts") ?? []
        quickReplies = load([String].self, "quickReplies") ?? Self.defaultQuickReplies
    }

    // MARK: accounts

    func signIn() async {
        guard oauth.isConfigured else { return }
        signingIn = true
        defer { signingIn = false }
        do {
            let (identity, t) = try await signInSheet.signIn(oauth: oauth)
            try await tokens.remember(t, for: identity.email)
            let account = Account(email: identity.email, name: identity.name)
            if let i = accounts.firstIndex(where: { $0.email == account.email }) {
                accounts[i] = account
            } else {
                accounts.append(account)
            }
            save(accounts, "accounts")
            error = nil
            await refresh()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func signOut(_ account: Account) async {
        await tokens.forget(account.email)
        accounts.removeAll { $0.email == account.email }
        save(accounts, "accounts")
        threads.removeAll { $0.account == account.email }
    }

    func account(_ email: String) -> Account? { accounts.first { $0.email == email } }

    private func gmail(_ email: String) -> GmailClient {
        let tokens = self.tokens
        return GmailClient(account: email) { force in
            try await tokens.accessToken(for: email, force: force)
        }
    }

    // MARK: inbox

    /// Reloads Primary for every account and merges it, newest first.
    func refresh() async {
        guard !accounts.isEmpty, !loading else { return }
        loading = true
        defer { loading = false }
        var merged: [ThreadSummary] = []
        var problems: [String] = []
        await withTaskGroup(of: Result<[ThreadSummary], Error>.self) { group in
            for account in accounts {
                let client = gmail(account.email)
                group.addTask {
                    do { return .success(try await client.inbox()) } catch { return .failure(error) }
                }
            }
            for await result in group {
                switch result {
                case .success(let list): merged += list
                case .failure(let e): problems.append(e.localizedDescription)
                }
            }
        }
        if problems.isEmpty || !merged.isEmpty || threads.isEmpty {
            threads = merged.sorted { $0.date > $1.date }
        }
        error = problems.first
        lastRefresh = Date()
    }

    // MARK: reading

    /// Loads a conversation and marks it read, as opening it in Carrier does.
    func open(_ summary: ThreadSummary) async throws -> MailThread {
        let client = gmail(summary.account)
        let thread = try await client.thread(summary.threadID)
        if summary.unread {
            try? await client.markRead(summary.threadID)
            if let i = threads.firstIndex(where: { $0.id == summary.id }) { threads[i].unread = false }
        }
        return thread
    }

    // MARK: replying

    func replyDraft(for thread: MailThread, body: String) -> ReplyDraft? {
        guard let account = account(thread.account) else { return nil }
        return Reply.draft(thread: thread, account: account.address, body: body)
    }

    func send(_ draft: ReplyDraft, account: String) async throws {
        try await gmail(account).send(draft)
    }

    // MARK: quick replies

    func addQuickReply(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !quickReplies.contains(t) else { return }
        quickReplies.append(t)
        save(quickReplies, "quickReplies")
    }

    func deleteQuickReplies(at offsets: IndexSet) {
        quickReplies.remove(atOffsets: offsets)
        save(quickReplies, "quickReplies")
    }

    func moveQuickReplies(from source: IndexSet, to destination: Int) {
        quickReplies.move(fromOffsets: source, toOffset: destination)
        save(quickReplies, "quickReplies")
    }

    func resetQuickReplies() {
        quickReplies = Self.defaultQuickReplies
        save(quickReplies, "quickReplies")
    }

    // MARK: persistence

    private func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    private func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
}
