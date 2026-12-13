// swift-tools-version:5.9
import PackageDescription

// Everything the watch app does that isn't UI: Google sign-in (OAuth + PKCE),
// the Gmail API calls, parsing messages and building replies. It also builds
// for macOS so `swift test` can run it on a Mac or in CI without a watch.
let package = Package(
    name: "CarrierWatchCore",
    platforms: [.watchOS(.v10), .macOS(.v13), .iOS(.v17)],
    products: [
        .library(name: "CarrierWatchCore", targets: ["CarrierWatchCore"]),
    ],
    targets: [
        .target(name: "CarrierWatchCore"),
        .testTarget(name: "CarrierWatchCoreTests", dependencies: ["CarrierWatchCore"]),
    ]
)
