import CarrierWatchCore
import SwiftUI
import WatchKit

/// Pick a quick reply, or dictate/scribble/type one, then confirm and send.
struct ReplyView: View {
    @Environment(MailStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let thread: MailThread
    let onSent: (String) -> Void

    @State private var custom = ""
    @State private var pending: ReplyDraft?

    var body: some View {
        NavigationStack {
            List {
                if let draft = store.replyDraft(for: thread, body: "") {
                    Text("To \(draft.to.map(\.display).joined(separator: ", "))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
                TextField("Dictate or write…", text: $custom)
                    .onSubmit { choose(custom) }
                ForEach(store.quickReplies, id: \.self) { text in
                    Button(text) { choose(text) }
                }
            }
            .navigationTitle("Reply")
            .navigationDestination(item: $pending) { draft in
                ConfirmSendView(draft: draft, account: thread.account) {
                    onSent(draft.to.map(\.display).joined(separator: ", "))
                    dismiss()
                }
            }
        }
    }

    private func choose(_ text: String) {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        pending = store.replyDraft(for: thread, body: body)
    }
}

extension ReplyDraft: Identifiable, Hashable {
    public var id: String { threadID + "|" + body }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct ConfirmSendView: View {
    @Environment(MailStore.self) private var store
    let draft: ReplyDraft
    let account: String
    let onSent: () -> Void

    @State private var sending = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(draft.body)
                    .font(.body)
                Text("To \(draft.to.map(\.display).joined(separator: ", "))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(draft.subject)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if let error {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                Button {
                    Task { await send() }
                } label: {
                    if sending {
                        ProgressView()
                    } else {
                        Label("Send", systemImage: "paperplane.fill")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(sending)
            }
        }
        .navigationTitle("Send?")
    }

    private func send() async {
        sending = true
        defer { sending = false }
        do {
            try await store.send(draft, account: account)
            WKInterfaceDevice.current().play(.success)
            onSent()
        } catch {
            WKInterfaceDevice.current().play(.failure)
            self.error = error.localizedDescription
        }
    }
}
