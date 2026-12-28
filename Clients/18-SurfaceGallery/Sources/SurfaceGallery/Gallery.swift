// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import DocumentSharing
import PaperAndGlass
import SwiftUI

/// The reference for the look of the apps: every shared surface once, the way an app uses it.
struct GalleryApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(GalleryDelegate.self) private var delegate
    #endif

    var body: some Scene {
        WindowGroup("SurfaceGallery") { GalleryWindow() }
            #if os(macOS)
            .defaultSize(width: 1100, height: 720)
            #endif
    }
}

#if os(macOS)
/// Started with `swift run`, the gallery has no app bundle and would stay in the background. As an app it leaves the
/// focus to the system, so `open -g` doesn't take it from the person at the Mac.
final class GalleryDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard Bundle.main.bundleIdentifier == nil else { return }
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
    }
}
#endif

enum GalleryPage: String, CaseIterable, Identifiable {
    case cards = "Cards"
    case list = "List"
    case document = "Document"

    var id: Self { self }
    var symbol: String {
        switch self {
        case .cards: "square.grid.2x2"
        case .list: "list.bullet"
        case .document: "doc.text"
        }
    }

    /// `SurfaceGallery -page list` opens a page, for screenshots.
    static var first: GalleryPage {
        UserDefaults.standard.string(forKey: "page").flatMap { name in allCases.first { "\($0)" == name } } ?? .cards
    }
}

struct GalleryWindow: View {
    @State private var page: GalleryPage? = .first
    @State private var showsInspector = UserDefaults.standard.bool(forKey: "inspector")

    var body: some View {
        NavigationSplitView {
            List(GalleryPage.allCases, selection: $page) { Label($0.rawValue, systemImage: $0.symbol) }
                .navigationTitle("Gallery")
        } detail: {
            detail
                .navigationTitle(page?.rawValue ?? "")
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        ShareFileButton("Share", help: "Share this page as text", file: file)
                        Button("Inspector", systemImage: "sidebar.trailing") { showsInspector.toggle() }
                    }
                }
                .inspector(isPresented: $showsInspector) {
                    Form {
                        LabeledContent("Surface", value: page?.rawValue ?? "")
                        LabeledContent("Glass", value: "From the system")
                    }
                    .formStyle(.grouped)
                }
        }
        .windowMaterial()
        .preferredColorScheme(look)
    }

    /// `-look dark` or `-look light` for pictures, without changing the system.
    private var look: ColorScheme? {
        switch UserDefaults.standard.string(forKey: "look") {
        case "dark": .dark
        case "light": .light
        default: nil
        }
    }

    private var file: SharedFile? {
        guard let page else { return nil }
        return SharedFile(fileName: "\(page.rawValue).txt", contentType: .plainText, data: Data(page.rawValue.utf8))
    }

    @ViewBuilder private var detail: some View {
        switch page {
        case .cards: CardsPage()
        case .list: ListPage()
        case .document: DocumentPage()
        case nil: ContentUnavailableView("Nothing Selected", systemImage: "square.dashed")
        }
    }
}

private struct CardsPage: View {
    @State private var selected = 1

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: Spacing.l)], spacing: Spacing.l) {
                ForEach(1..<7) { number in
                    Button { selected = number } label: {
                        VStack(alignment: .leading, spacing: Spacing.s) {
                            Text(verbatim: "Card \(number)").font(TextRole.cardTitle)
                            Text("A card is paper. It carries what a person reads.")
                                .font(TextRole.detail).foregroundStyle(.secondary)
                            Text("28 December").font(TextRole.metadata).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .paperCard(selected: selected == number)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected == number ? .isSelected : [])
                }
            }
            .padding(Spacing.l)
        }
        #if os(macOS)
        .clipped()
        #else
        .background(Color(uiColor: .systemGroupedBackground))
        #endif
    }
}

private struct ListPage: View {
    @State private var selection: Int? = 2

    var body: some View {
        List(1..<30, id: \.self, selection: $selection) { number in
            VStack(alignment: .leading, spacing: Spacing.hairline) {
                Text(verbatim: "Row \(number)")
                Text("The list lies on one sheet of paper").font(TextRole.metadata).foregroundStyle(.secondary)
            }
        }
        .paperPanel()
    }
}

private struct DocumentPage: View {
    @State private var highlighted = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("Paper and Glass").font(TextRole.pageTitle)
                Text("The window is translucent, controls are Liquid Glass, and what a person reads lies on opaque paper.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 480, alignment: .topLeading)
            .padding(Spacing.xxl)
            .paper()
            .padding(Spacing.m)
        }
        #if os(macOS)
        .clipped()
        #else
        .background(Color(uiColor: .systemGroupedBackground))
        #endif
        .overlay(alignment: .bottom) {
            VStack(spacing: Spacing.hairline) {
                ForEach(0..<3) { row in
                    Button { highlighted = row } label: {
                        Text(verbatim: "Floating control \(row + 1)")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(Spacing.s)
                            .rowHighlight(highlighted == row)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(highlighted == row ? .isSelected : [])
                }
            }
            .padding(Spacing.s)
            .frame(width: 280)
            .floatingPanel()
            .padding(Spacing.xxl)
        }
    }
}
#endif
