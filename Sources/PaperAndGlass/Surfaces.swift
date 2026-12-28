// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import SwiftUI

// The window is translucent, and what a person reads or works in lies on it as opaque paper.
//
// Liquid Glass belongs to the controls: the system draws it for the sidebar, the toolbar, the inspector, sheets and
// menus. None of this goes into those places, where it would cover the real glass. The one glass drawn here is
// `floatingPanel()`, for controls of an app's own that float over the content.

extension View {
    /// Puts the system's material behind the whole window of a Mac app. Once for each window, at its root.
    ///
    /// It is a standard material, not Liquid Glass, which isn't meant for the background of an app. With reduced
    /// transparency, the system makes it opaque.
    ///
    /// The toolbar has no background of its own then, and the system draws no edge below which content fades. So
    /// what scrolls has to end at the toolbar: put it on a `paperPanel` or clip it.
    ///
    /// On iPhone and iPad this changes nothing. The background of an app stays the system's there.
    @ViewBuilder
    public func windowMaterial() -> some View {
        #if os(macOS)
        modifier(WindowMaterialBackground())
        #else
        self
        #endif
    }

    /// Lays the view on an opaque sheet with a thin edge and no shadow.
    ///
    /// The content isn't clipped. A picture that reaches the edge needs a `clipShape` with the same radius before this.
    /// A PDF needs no sheet, because its pages already are paper.
    ///
    /// - Parameter fill: The color of the sheet, for example that of the document's own style.
    public func paper(fill: Color = .paper, cornerRadius: CGFloat = Radius.sheet) -> some View {
        modifier(Paper(fill: fill, cornerRadius: cornerRadius))
    }

    /// Lays a list, a table or a form that fills its column on one sheet, with the window's material around it.
    ///
    /// On iPhone and iPad this changes nothing. Lists reach the edges there, or the system groups them.
    @ViewBuilder
    public func paperPanel(fill: Color = .paper) -> some View {
        #if os(macOS)
        scrollContentBackground(.hidden)
            .clipShape(.rect(cornerRadius: Radius.sheet, style: .continuous))
            .paper(fill: fill)
            .padding(Spacing.m)
        #else
        self
        #endif
    }

    /// Lays the view on a card: opaque like paper, with room inside, and an outline in the accent color when selected.
    ///
    /// Say in words or with a trait that it is selected, too: `.accessibilityAddTraits(.isSelected)`.
    public func paperCard(selected: Bool = false, padding: CGFloat = Spacing.m) -> some View {
        modifier(PaperCard(isSelected: selected, padding: padding))
    }

    /// The background of the selected row in a list of an app's own. A `List` with a selection has the system's.
    public func rowHighlight(_ isOn: Bool) -> some View {
        modifier(RowHighlight(isOn: isOn))
    }

    /// Puts controls of the app's own that float over the content on Liquid Glass, such as a palette or a dock.
    ///
    /// Never for content. Several that lie close together belong in one `GlassEffectContainer`. Before macOS 26 and
    /// iOS 26, it is a standard material.
    ///
    /// - Parameter interactive: Whether the panel itself reacts to the pointer or a finger, as a button does.
    public func floatingPanel(cornerRadius: CGFloat = Radius.sheet, interactive: Bool = false) -> some View {
        modifier(FloatingPanel(cornerRadius: cornerRadius, isInteractive: interactive))
    }
}

extension Color {
    /// The color of paper: white or nearly black on the Mac, and that of a group in a grouped list on iPhone and iPad,
    /// where it lies on the system's grouped background.
    public static var paper: Color {
        #if os(macOS)
        Color(nsColor: .textBackgroundColor)
        #else
        Color(uiColor: .secondarySystemGroupedBackground)
        #endif
    }
}

#if os(macOS)
struct WindowMaterialBackground: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .background { WindowMaterial().ignoresSafeArea().accessibilityHidden(true) }
            // An open inspector gives the toolbar an opaque background, which would cover the material.
            .toolbarBackgroundVisibility(
                reducesTransparency || contrast == .increased ? .automatic : .hidden, for: .windowToolbar)
    }
}

/// An AppKit view, because a `containerBackground` for the window reached accessibility as a group without a name.
struct WindowMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
#endif

struct Paper: ViewModifier {
    let fill: Color
    let cornerRadius: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let sheet = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(fill, in: sheet)
            .overlay {
                sheet.strokeBorder(.separator, lineWidth: contrast == .increased ? 1 : 0.5)
                    .allowsHitTesting(false)
            }
    }
}

struct PaperCard: ViewModifier {
    let isSelected: Bool
    let padding: CGFloat

    func body(content: Content) -> some View {
        let card = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        content
            .padding(padding)
            .paper(cornerRadius: Radius.card)
            .overlay {
                if isSelected {
                    card.strokeBorder(Color.accentColor, lineWidth: 2).allowsHitTesting(false)
                }
            }
            .contentShape(card)
    }
}

struct RowHighlight: ViewModifier {
    let isOn: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let row = RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
        content.background(isOn ? Color.accentColor.opacity(contrast == .increased ? 0.32 : 0.18) : .clear, in: row)
    }
}

struct FloatingPanel: ViewModifier {
    let cornerRadius: CGFloat
    let isInteractive: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if os(visionOS)
        // This system has a glass of its own, and no `glassEffect`.
        content.glassBackgroundEffect(in: shape)
        #else
        if #available(macOS 26, iOS 26, *) {
            content.glassEffect(isInteractive ? .regular.interactive() : .regular, in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
        }
        #endif
    }
}
#endif
