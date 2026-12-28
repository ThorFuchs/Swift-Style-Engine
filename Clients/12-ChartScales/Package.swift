// swift-tools-version: 6.1
// SPDX-License-Identifier: Apache-2.0
import Foundation  // Context.environment
import PackageDescription

// Client 12: chart scale colours as a chart package uses them, without SwiftUI or Charts.
//   default                  fetches Swift-Color only
//   --traits FontResolution  the same with the font trait of Swift-Style-Engine on; the colours do not change
// Give each configuration its own --scratch-path.
//
// STYLE_ENGINE_REVISION=<commit> takes Swift-Style-Engine from GitHub at that commit instead of this checkout.
let styles = "https://github.com/ThorFuchs/Swift-Style-Engine.git"
let traits: Set<Package.Dependency.Trait> = [.trait(name: "FontResolution", condition: .when(traits: ["FontResolution"]))]
let revision = Context.environment["STYLE_ENGINE_REVISION"] ?? ""

let package = Package(
    name: "ChartScalesClient",
    platforms: [.macOS(.v15)],
    traits: [
        .trait(name: "FontResolution", description: "Turn on the font trait of Swift-Style-Engine."),
        .default(enabledTraits: []),
    ],
    dependencies: [
        revision.isEmpty ? .package(path: "../..", traits: traits) : .package(url: styles, revision: revision, traits: traits),
    ],
    targets: [
        .executableTarget(name: "chart-scales", dependencies: [
            .product(name: "DesignTokensCore", package: "Swift-Style-Engine"),
            .product(name: "DesignTokens", package: "Swift-Style-Engine", condition: .when(traits: ["FontResolution"])),
        ]),
    ],
    swiftLanguageModes: [.v6]
)
