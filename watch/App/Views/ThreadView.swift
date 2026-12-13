import CarrierWatchCore
import SwiftUI

struct ThreadView: View {
    @Environment(MailStore.self) private var store
    let summary: ThreadSummary

    @State private var thread: MailThread?
    @State private var error: String?
    @State private var showReply = false
    @State private var sentTo: String?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(summary.subject)
                        .font(.headline)
                    if let thread {
                        // Older messages first; the conversation opens at the latest one.
                        ForEach(thread.messages) { message in
                            MessageView(message: message, account: summary.account)
                                .id(message.id)
                        }
                        if let sentTo {
                            Label("Sent to \(sentTo)", systemImage: "checkmark.circle.fill")
                                .font(.footnote)
                                .foregroundStyle(.green)
                        }
                        Button {
                            showReply = true
                        } label: {
                            Label("Reply", systemImage: "arrowshape.turn.up.left.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .id("reply")
                    } else if let error {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                        Button("Try again") { Task { await load() } }
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .onChange(of: thread?.messages.last?.id) { _, id in
                if let id { proxy.scrollTo(id, anchor: .top) }
            }
        }
        .navigationTitle(summary.fromMe ? "Me" : summary.from.display)
        .task { if thread == nil { await load() } }
        .sheet(isPresented: $showReply) {
            if let thread {
                ReplyView(thread: thread) { recipients in
                    sentTo = recipients
                    Task { await load() }
                }
                .environment(store)
            }
        }
    }

    private func load() async {
        do {
            thread = try await store.open(summary)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct MessageView: View {
    let message: MailMessage
    let account: String
    @State private var showQuoted = false

    var body: some View {
        let mine = message.from.email.caseInsensitiveCompare(account) == .orderedSame
        let stripped = QuotedText.stripped(message.text)
        let hasQuote = stripped != message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(mine ? "Me" : message.from.display)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(message.date.listStamp)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(showQuoted ? message.text : stripped)
                .font(.footnote)
            if hasQuote {
                Button(showQuoted ? "Hide quoted text" : "•••") { showQuoted.toggle() }
                    .font(.caption2)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(showQuoted ? "Hide quoted text" : "Show quoted text")
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.gray.opacity(mine ? 0.12 : 0.22), in: RoundedRectangle(cornerRadius: 10))
    }
}
