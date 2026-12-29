// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Client 19: real fonts from Google Fonts, through the network. It is not part of the usual checks, because it depends on
// a server; CI runs it only when started by hand.
let package = Package(
    name: "WebFontsClient",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../..")],
    targets: [
        .executableTarget(name: "web-fonts", dependencies: [
            .product(name: "DocumentStyles", package: "Swift-Style-Engine"),
            .product(name: "DocumentStyleTokens", package: "Swift-Style-Engine"),
            .product(name: "ResourceDelivery", package: "Swift-Style-Engine"),
            .product(name: "WebFonts", package: "Swift-Style-Engine"),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
