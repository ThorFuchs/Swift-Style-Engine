// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import AppKit
import SwiftUI

/// Keeps a window from growing when a `NavigationSplitView` in it shows its sidebar.
///
/// AppKit leaves the detail column as wide as it is and widens the window by the sidebar. A studio whose layout
/// depends on the width would then take a narrow window for a wide one.
@MainActor
package final class WindowWidth {
    fileprivate weak var view: NSView?

    package init() {}

    /// Holds the width of the window until the sidebar is there. Call it right before the change of the columns.
    package func hold() {
        guard let content = view?.window?.contentView else { return }
        let width = content.widthAnchor.constraint(equalToConstant: content.frame.width)
        // Stronger than the window's wish to fit its content, weaker than someone who drags its edge.
        width.priority = NSLayoutConstraint.Priority(NSLayoutConstraint.Priority.windowSizeStayPut.rawValue + 1)
        width.isActive = true
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            width.isActive = false
        }
    }
}

extension View {
    /// Tells `width` which window the view is in.
    package func windowWidth(_ width: WindowWidth) -> some View {
        background(WindowReader(width: width).accessibilityHidden(true))
    }
}

private struct WindowReader: NSViewRepresentable {
    let width: WindowWidth

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        width.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { width.view = view }
}
#endif
