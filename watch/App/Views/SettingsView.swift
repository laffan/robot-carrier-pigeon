import SwiftUI

struct SettingsView: View {
    @Environment(MailStore.self) private var store
    @State private var newReply = ""

    var body: some View {
        List {
            Section("Accounts") {
                ForEach(store.accounts) { account in
                    NavigationLink {
                        AccountView(account: account)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(account.name).lineLimit(1)
                            Text(account.email)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                Button {
                    Task { await store.signIn() }
                } label: {
                    Label("Add account", systemImage: "plus")
                }
                .disabled(store.signingIn)
            }
            Section {
                ForEach(store.quickReplies, id: \.self) { text in
                    Text(text)
                }
                .onDelete { store.deleteQuickReplies(at: $0) }
                .onMove { store.moveQuickReplies(from: $0, to: $1) }
                TextField("Add a reply…", text: $newReply)
                    .onSubmit {
                        store.addQuickReply(newReply)
                        newReply = ""
                    }
                Button("Restore defaults") { store.resetQuickReplies() }
            } header: {
                Text("Quick replies")
            } footer: {
                Text("Swipe left on a reply to delete it.")
            }
        }
        .navigationTitle("Settings")
    }
}

struct AccountView: View {
    @Environment(MailStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let account: MailStore.Account

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(account.name).font(.headline)
                Text(account.email)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button(role: .destructive) {
                    Task {
                        await store.signOut(account)
                        dismiss()
                    }
                } label: {
                    Label("Remove from watch", systemImage: "rectangle.portrait.and.arrow.right")
                }
                Text("This only removes the account from your watch. Carrier on your iPad or Mac stays signed in.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
