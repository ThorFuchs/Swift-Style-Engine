#if canImport(SwiftUI)
// SPDX-License-Identifier: Apache-2.0
// Loads a font from Google Fonts for a style, after the person gave its address and pressed Load.
import DocumentStyleTokens
import SwiftUI
import WebFonts

/// A web font that a style names and this device lacks.
struct WebFontRequest: Identifiable {
    static let notice = "Google Fonts is contacted only when you press Load, and then sees your network address."

    var family: String
    var selectors: [String]
    var id: String { family }

    @MainActor static func missing(in style: StyleStudioModel, loader: WebFontLoader) -> [WebFontRequest] {
        let missing = style.sources.webFonts.filter { _, binding in
            guard let web = binding.web else { return false }
            return !web.isLoaded || web.faces.contains { loader.catalog.file(sha256: $0.sha256) == nil }
        }
        return Dictionary(grouping: missing.keys) { missing[$0]?.family ?? "" }
            .map { WebFontRequest(family: $0, selectors: $1.sorted()) }.sorted { $0.family < $1.family }
    }

    /// Loads `binding` in the cuts the style needs beside the usual ones, and puts it into the draft.
    @MainActor static func load(_ binding: FontFamilyBinding, for selector: String, style: StyleStudioModel, loader: WebFontLoader,
                                acceptingChanges: Bool = false) async throws {
        var cuts = WebFontCut.standard
        // The cuts of the font whose place it takes, or its own.
        if let compiled = style.preview.compiled,
           let family = style.sources.fontBindings[selector]?.familyName ?? style.session.draft.familyName(of: selector) {
            cuts.formUnion(compiled.fontCuts(of: family))
        }
        let loaded = try await loader.load(binding, cuts: cuts, acceptingChanges: acceptingChanges)
        try Task.checkCancellation()
        // Loading the files that the style names already changes nothing in it.
        if style.sources.fontBindings[selector] == nil, style.sources.fontFamilies[selector]?.web == loaded.web,
           style.sources.fontFamilies[selector]?.family == loaded.family {
            style.recheckFonts()
        } else {
            style.edit { try $0.useWebFont(selector, loaded) }
        }
    }
}

struct WebFontSheet: View {
    let selector: String
    let style: StyleStudioModel
    let loader: WebFontLoader
    let done: () -> Void
    @State private var address = ""
    @State private var problem: String?
    @State private var task: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Google Font for \(selector)").font(.headline)
            TextField("Address", text: $address, prompt: Text(verbatim: "https://fonts.google.com/specimen/Literata"))
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                #if os(iOS) || os(visionOS)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                #endif
                .disabled(task != nil)
                .onChange(of: address) { problem = nil }
                .accessibilityLabel("Address of the font on Google Fonts")
                .accessibilityIdentifier("font-studio.web.address")
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("font-studio.web.problem")
            }
            Text("Copy the address of the font’s page. \(WebFontRequest.notice) The font then stays on this device.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if task != nil { ProgressView().controlSize(.small).accessibilityLabel("Loading") }
                Spacer()
                Button("Cancel", role: .cancel) {
                    task?.cancel()
                    done()
                }
                .keyboardShortcut(.cancelAction)
                Button("Load", action: load)
                    .keyboardShortcut(.defaultAction)
                    .disabled(task != nil || address.isEmpty)
                    .accessibilityIdentifier("font-studio.web.load")
            }
        }
        .padding()
        .frame(minWidth: 340, idealWidth: 420)
        .onDisappear { task?.cancel() }
    }

    private func load() {
        let binding: FontFamilyBinding
        do {
            binding = try .web(address)
        } catch {
            problem = error.localizedDescription
            return
        }
        problem = nil
        task = Task {
            defer { task = nil }
            do {
                // A family that the style has already keeps its files.
                let known = style.sources.webFonts.values.first { $0.family == binding.family && $0.web?.isLoaded == true }
                try await WebFontRequest.load(known ?? binding, for: selector, style: style, loader: loader)
                done()
            } catch is CancellationError {
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

/// A missing web font with the button that loads it.
struct MissingWebFontRow: View {
    let request: WebFontRequest
    let style: StyleStudioModel
    let loader: WebFontLoader
    @State private var problem: String?
    @State private var changed = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(request.family)
                Text(problem ?? request.selectors.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let task {
                Button("Cancel") { task.cancel() }.accessibilityLabel("Cancel loading \(request.family)")
            } else {
                Button(changed ? "Use New Version" : "Load") { load() }
                    .accessibilityLabel(changed ? "Use the new version of \(request.family)" : "Load \(request.family)")
                    .accessibilityIdentifier("font-studio.web.load-missing.\(request.family)")
            }
        }
        .onDisappear { task?.cancel() }
    }

    private func load() {
        guard let selector = request.selectors.first, let binding = style.sources.webFonts[selector] else { return }
        let accepting = changed
        problem = nil
        task = Task {
            defer { task = nil }
            do {
                try await WebFontRequest.load(binding, for: selector, style: style, loader: loader, acceptingChanges: accepting)
            } catch is CancellationError {
            } catch {
                problem = error.localizedDescription
                changed = error as? WebFontLoadError == .changed(request.family)
            }
        }
    }
}
#endif
