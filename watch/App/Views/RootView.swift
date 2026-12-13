import SwiftUI

struct RootView: View {
    @Environment(MailStore.self) private var store

    var body: some View {
        NavigationStack {
            if !store.oauth.isConfigured {
                NotConfiguredView()
            } else if store.accounts.isEmpty {
                SignInView()
            } else {
                InboxView()
            }
        }
    }
}

struct NotConfiguredView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "envelope.badge.shield.half.filled")
                    .font(.title2)
                Text("Sign-in isn't set up")
                    .font(.headline)
                Text("This build has no Google app ID. Set GOOGLE_CLIENT_ID in watch/Local.xcconfig and rebuild (see watch/README.md).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Carrier")
    }
}

struct SignInView: View {
    @Environment(MailStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: "envelope")
                    .font(.largeTitle)
                Text("Read your Primary inbox and send quick replies.")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button {
                    Task { await store.signIn() }
                } label: {
                    if store.signingIn {
                        ProgressView()
                    } else {
                        Label("Sign in with Google", systemImage: "person.crop.circle.badge.plus")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.signingIn)
                if let error = store.error {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .navigationTitle("Carrier")
    }
}
