import CarrierWatchCore
import SwiftUI

struct InboxView: View {
    @Environment(MailStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        List {
            if let error = store.error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
            if store.threads.isEmpty {
                if store.loading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                } else {
                    Text("No mail in Primary.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(store.threads) { thread in
                NavigationLink(value: thread) {
                    ThreadRow(thread: thread, showAccount: store.accounts.count > 1)
                }
            }
        }
        .navigationTitle("Primary")
        .navigationDestination(for: ThreadSummary.self) { summary in
            ThreadView(summary: summary)
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink {
                    SettingsView()
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Settings")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await store.refresh() }
                } label: {
                    if store.loading {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .accessibilityLabel("Refresh")
                .disabled(store.loading)
            }
        }
        .refreshable { await store.refresh() }
        .task { await store.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, (store.lastRefresh?.timeIntervalSinceNow ?? -.infinity) < -60 {
                Task { await store.refresh() }
            }
        }
    }
}

struct ThreadRow: View {
    let thread: ThreadSummary
    let showAccount: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if thread.unread {
                    Circle()
                        .fill(.blue)
                        .frame(width: 6, height: 6)
                        .accessibilityLabel("Unread")
                }
                Text(thread.fromMe ? "Me" : thread.from.display)
                    .font(.headline)
                    .fontWeight(thread.unread ? .bold : .regular)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(thread.date.listStamp)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(thread.subject + (thread.messageCount > 1 ? "  \(thread.messageCount)" : ""))
                .font(.footnote)
                .fontWeight(thread.unread ? .semibold : .regular)
                .lineLimit(1)
            Text(thread.snippet)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if showAccount {
                Text(thread.account)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}
