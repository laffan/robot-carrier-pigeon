import SwiftUI

@main
struct CarrierWatchApp: App {
    @State private var store = MailStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
        }
    }
}
