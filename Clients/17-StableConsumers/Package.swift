// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Client 17: the packages that draw with Swift-Styles, all resolved by version as an app does. It draws the same
// synthetic charts and one document with whatever versions SwiftPM picks, so that two resolutions can be compared.
// Scripts/check-consumers.sh runs it, also with candidates that have no public tag yet.
// Swift-Chart-Graphics declares its drawing products only on Apple platforms. Elsewhere the client compares plans,
// tokens and what the script engines write.
#if os(macOS)
let apple: [Target.Dependency] = [.product(name: "ChartGraphicsExport", package: "Swift-Chart-Graphics")]
#else
let apple: [Target.Dependency] = []
#endif

let package = Package(
    name: "StableConsumers",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-Styles.git", "0.12.1"..<"2.0.0", traits: ["FontResolution"]),
        .package(url: "https://github.com/ThorFuchs/Swift-Diagram-Engine.git", "0.11.0"..<"1.0.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-Chart-Graphics.git", "0.7.0"..<"1.0.0"),
        // The stable line. A release candidate of 1.0 is not what an app gets.
        .package(url: "https://github.com/ThorFuchs/Swift-Markdown-Engine.git", "0.5.0"..<"1.0.0"),
    ],
    targets: [
        .executableTarget(name: "stable-consumers", dependencies: [
            .product(name: "DesignTokens", package: "Swift-Styles"),
            .product(name: "DocumentStyles", package: "Swift-Styles"),
            .product(name: "DocumentStyleTokens", package: "Swift-Styles"),
            .product(name: "Diagrams", package: "Swift-Diagram-Engine"),
            .product(name: "DiagramEngines", package: "Swift-Diagram-Engine"),
            .product(name: "DiagramRuntime", package: "Swift-Diagram-Engine"),
            .product(name: "ChartGraphicsCore", package: "Swift-Chart-Graphics"),
            .product(name: "ChartGraphicsStyles", package: "Swift-Chart-Graphics"),
            .product(name: "MarkdownCompiler", package: "Swift-Markdown-Engine"),
            .product(name: "MarkdownSemantics", package: "Swift-Markdown-Engine"),
        ] + apple),
    ],
    swiftLanguageModes: [.v6]
)
