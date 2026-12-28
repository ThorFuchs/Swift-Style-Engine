// SPDX-License-Identifier: Apache-2.0
@main
enum Entry {
    @MainActor static func main() {
        #if canImport(SwiftUI)
        GalleryApp.main()
        #else
        print("SurfaceGallery needs macOS or iOS.")
        #endif
    }
}
