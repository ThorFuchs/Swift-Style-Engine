// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import AppKit
import SwiftUI
import Testing

@testable import PaperAndGlass

@Suite("Surfaces")
@MainActor
struct SurfaceTests {
    /// The color in the middle of `view` as it is drawn, on a green background that shows through what isn't opaque.
    private func center(of view: some View, in scheme: ColorScheme) throws -> NSColor {
        let sample = view.frame(width: 60, height: 60).background(Color(red: 0, green: 1, blue: 0))
            .environment(\.colorScheme, scheme)
        let image = try #require(ImageRenderer(content: sample).cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)
        return try #require(bitmap.colorAt(x: image.width / 2, y: image.height / 2)?.usingColorSpace(.sRGB))
    }

    @Test("Paper and cards are opaque in light and dark", arguments: [ColorScheme.light, .dark])
    func opaque(_ scheme: ColorScheme) throws {
        for color in [
            try center(of: Color.clear.paper(), in: scheme),
            try center(of: Color.clear.paperCard(), in: scheme),
        ] {
            // Nothing of the green: paper is a gray, white or nearly black.
            #expect(abs(color.greenComponent - color.redComponent) < 0.05)
            #expect(scheme == .light ? color.redComponent > 0.95 : color.redComponent < 0.25)
        }
    }

    @Test("A document's own color replaces the system's")
    func fill() throws {
        let color = try center(of: Color.clear.paper(fill: Color(red: 1, green: 0, blue: 0)), in: .light)
        #expect(color.redComponent > 0.9 && color.greenComponent < 0.2)
    }

    @Test("Only a highlighted row has a background")
    func highlight() throws {
        let off = try center(of: Color.clear.rowHighlight(false), in: .light)
        let on = try center(of: Color.clear.rowHighlight(true), in: .light)
        #expect(off.greenComponent > 0.95 && off.redComponent < 0.05)
        #expect(on.greenComponent < off.greenComponent)
    }

    @Test("The window's material lies behind the window and is no element for accessibility")
    func material() throws {
        let host = NSHostingView(rootView: Text(verbatim: "Content").windowMaterial())
        host.frame = NSRect(x: 0, y: 0, width: 200, height: 200)
        let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()

        func effects(in view: NSView) -> [NSVisualEffectView] {
            (view as? NSVisualEffectView).map { [$0] } ?? view.subviews.flatMap(effects)
        }
        let view = try #require(effects(in: host).first)
        #expect(view.material == .underWindowBackground)
        #expect(view.blendingMode == .behindWindow)
        #expect(!view.isAccessibilityElement())
    }
}
#endif
