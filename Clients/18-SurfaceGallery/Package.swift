// swift-tools-version: 6.0
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// Client 18: every surface of PaperAndGlass in one window, the reference for the look of an app.
#if os(macOS)
let ui: [Target.Dependency] = [
    .product(name: "PaperAndGlass", package: "Swift-Style-Engine"),
    .product(name: "DocumentSharing", package: "Swift-Style-Engine"),
]
#else
let ui: [Target.Dependency] = []
#endif

let package = Package(
    name: "SurfaceGalleryClient",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [.executable(name: "SurfaceGallery", targets: ["SurfaceGallery"])],
    dependencies: [.package(path: "../..")],
    targets: [.executableTarget(name: "SurfaceGallery", dependencies: ui)],
    swiftLanguageModes: [.v6]
)
