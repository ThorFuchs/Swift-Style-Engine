// SPDX-License-Identifier: Apache-2.0
// Takes a font from Google Fonts in Font Studio: an address that is refused, one that is loaded, and the same style on a
// device without the file. Uses the real service, so it runs only with `--web-fonts`.
#if os(macOS)
import AppKit
import DocumentStyleTokens
import DocumentStyles
import DocumentStylesUI
import ResourceDelivery
import SwiftUI
import WebFonts

@MainActor
func checkWebFonts() async throws {
    let root = output.appendingPathComponent("web-fonts")
    try? FileManager.default.removeItem(at: root)
    let library = StyleDocumentLibrary(root: root.appendingPathComponent("styles"))
    let style = try library.save(StyleDocument(theme: BuiltinThemes.all[0]))
    let model = try StyleStudioModel(styles: library, style: style.id)
    model.section = .fonts
    guard let selector = model.sources.fontFamilies.keys.sorted().first else {
        return check(false, "web fonts: the style has a font selector")
    }
    let app = AXUIElementCreateApplication(getpid())

    let window = webFontWindow(model, store: root.appendingPathComponent("first"))
    await pause(1200)
    check(axPressSegment("Use", in: app), "web fonts: “Use” can be opened")
    await pause(800)
    capture(window, "web-fonts-1-use")
    check(axPress("font-studio.web.\(selector)", in: app), "web fonts: the Google Font button can be pressed")
    await pause(1000)
    guard let sheet = window.attachedSheet else { return check(false, "web fonts: the button opens a sheet") }
    capture(sheet, "web-fonts-2-sheet")
    let sheetNodes = axSheet(in: app)
    check(!sheetNodes.isEmpty, "web fonts: the accessibility tree lists the sheet")
    let unnamed = sheetNodes.filter {
        controlRoles.contains($0.role) && !windowButtons.contains($0.subrole)
            && $0.label.trimmingCharacters(in: .whitespaces).isEmpty
    }
    check(unnamed.isEmpty, "web fonts: every control of the sheet has an accessible name",
          unnamed.map { "\($0.role)/\($0.subrole) \($0.identifier)" }.joined(separator: ", "))

    check(type("https://example.com/font.ttf", into: sheet), "web fonts: an address can be typed")
    await pause()
    check(axPress("font-studio.web.load", in: app), "web fonts: Load can be pressed")
    await pause(800)
    check(tree(sheet).contains { $0.identifier == "font-studio.web.problem" } && model.sources.webFonts.isEmpty,
          "web fonts: another address is refused in the sheet")
    capture(sheet, "web-fonts-3-refused")

    _ = type("https://fonts.google.com/specimen/Literata", into: sheet)
    await pause()
    _ = axPress("font-studio.web.load", in: app)
    for _ in 0..<100 where window.attachedSheet != nil { await pause(300) }
    let loaded = model.sources.webFonts[selector]
    check(window.attachedSheet == nil && loaded?.family == "Literata" && loaded?.web?.isLoaded == true,
          "web fonts: Literata is loaded into the style", "\(axSheet(in: app).map(\.label)) \(model.message ?? "")")
    check(NSFont(name: "Literata-Regular", size: 12) != nil, "web fonts: the sample can use the loaded font")
    check(!model.preview.diagnostics.contains { $0.code == "web-font-missing" }, "web fonts: nothing is missing after loading")
    await pause(800)
    capture(window, "web-fonts-4-loaded")
    window.close()

    // A style that was made elsewhere, on a device that has no file yet. Lobster can't be mistaken for another font.
    let elsewhere = WebFontLoader(store: ResourceStore(root: root.appendingPathComponent("elsewhere")))
    let lobster = try await elsewhere.load(.web("https://fonts.googleapis.com/css2?family=Lobster"))
    let second = try StyleStudioModel(styles: library, style: library.save(StyleDocument(theme: BuiltinThemes.all[0])).id)
    second.section = .fonts
    for selector in second.fontSelectors { second.edit { try $0.useWebFont(selector, lobster) } }
    let sources = second.sources
    let isMissing = { second.preview.diagnostics.contains { $0.code == "web-font-missing" } }
    let other = webFontWindow(second, store: root.appendingPathComponent("second"))
    await pause(1200)
    _ = axPressSegment("Use", in: app)
    await pause(800)
    check(isMissing(), "web fonts: a missing file is a warning")
    check(NSFont(name: "Lobster-Regular", size: 12) == nil, "web fonts: a missing font isn't used by the sample")
    capture(other, "web-fonts-5-missing")
    let button = "font-studio.web.load-missing.Lobster"
    check(axPress(button, in: app), "web fonts: a missing font has a Load button")
    for _ in 0..<100 where isMissing() { await pause(300) }
    await pause(800)
    check(!isMissing() && second.sources == sources, "web fonts: the missing file is loaded and the style stays the same",
          second.message ?? "")
    var nodes: [Node] = []
    axWalk(app, into: &nodes)
    check(!nodes.contains { $0.identifier == button }, "web fonts: a loaded font leaves the list of missing ones")
    check(NSFont(name: "Lobster-Regular", size: 12) != nil, "web fonts: the sample can use the font that was missing")
    capture(other, "web-fonts-6-loaded-again")
    other.close()
}

/// The nodes of the open sheet only. `tree(_:)` reads the whole app when a window has few nodes, as the sheet does.
private func axSheet(in element: AXUIElement, depth: Int = 0) -> [Node] {
    guard depth < 80 else { return [] }
    if axString(element, "AXRole") == "AXSheet" {
        var nodes: [Node] = []
        axWalk(element, into: &nodes)
        return nodes
    }
    var children: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, "AXChildren" as CFString, &children) == .success,
          let list = children as? [AXUIElement] else { return [] }
    return list.lazy.map { axSheet(in: $0, depth: depth + 1) }.first { !$0.isEmpty } ?? []
}

@MainActor
private func webFontWindow(_ model: StyleStudioModel, store: URL) -> NSWindow {
    let fonts = FontSessionModel(studio: nil, files: nil)
    fonts.webFonts = WebFontLoader(store: ResourceStore(root: store))
    let controller = NSHostingController(rootView: StyleStudioView(model: model, fonts: fonts).frame(minHeight: 600))
    controller.sceneBridgingOptions = [.toolbars, .title]
    let window = NSWindow(contentViewController: controller)
    window.styleMask = [.titled, .closable, .resizable]
    window.isReleasedWhenClosed = false
    window.setContentSize(NSSize(width: 1180, height: 760))
    window.makeKeyAndOrderFront(nil)
    return window
}

/// Replaces the text of the window's only text field as typing does.
@MainActor
private func type(_ text: String, into window: NSWindow) -> Bool {
    func field(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap(field).first
    }
    guard let content = window.contentView, let field = field(in: content), window.makeFirstResponder(field),
          let editor = field.currentEditor() as? NSTextView else { return false }
    editor.selectAll(nil)
    editor.insertText(text, replacementRange: editor.selectedRange())
    return field.stringValue == text
}
#endif
