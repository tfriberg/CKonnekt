// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "CKonnekt",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "CKonnekt", targets: ["CKonnekt"]),
    ],
    dependencies: [
        // The KDE Connect protocol upgrades a TCP socket to TLS in place, so
        // the link layer needs a socket stack that can do that. Network
        // framework cannot. See docs/research/tls-strategy.md.
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.105.0"),
        .package(url: "https://github.com/apple/swift-nio-ssl.git", from: "2.37.6"),
    ],
    targets: [
        // A thin wrapper around Bonjour service registration. The app has to
        // advertise a port it already bound, which Network framework cannot
        // do, so the registration goes through dns_sd directly.
        .target(name: "CKonnektDNS"),
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(
            name: "CKonnektKit",
            dependencies: [
                "CKonnektDNS",
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOConcurrencyHelpers", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "NIOSSL", package: "swift-nio-ssl"),
                // TLSUserEvent, which says when the handshake finished.
                .product(name: "NIOTLS", package: "swift-nio"),
            ]
        ),
        .executableTarget(
            name: "CKonnekt",
            dependencies: ["CKonnektKit"],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "CKonnektKitTests", dependencies: ["CKonnektKit"]),
    ]
)
