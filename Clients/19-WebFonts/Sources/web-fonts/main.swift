// SPDX-License-Identifier: Apache-2.0
// Loads a few families of different kinds from Google Fonts and uses one in a style. Prints what it got and ends with an
// error if anything differs from what is expected.
import DocumentStyles
import DocumentStyleTokens
import Foundation
import ResourceDelivery
import WebFonts

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) { description = text }
}

func check(_ condition: Bool, _ text: String) throws {
    guard condition else { throw Failure(text) }
    FileHandle.standardOutput.write(Data("✓ \(text)\n".utf8))  // not lost when a later check ends the program
}

let root = FileManager.default.temporaryDirectory.appendingPathComponent("web-fonts-client-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: root) }
let loader = WebFontLoader(store: ResourceStore(root: root))

// Address → how many of regular, bold and their italics the family has.
let families = [
    ("https://fonts.google.com/specimen/Literata", 4), ("https://fonts.google.com/specimen/Exo+2", 4),
    ("https://fonts.googleapis.com/css2?family=IBM+Plex+Sans:wght@400&display=swap", 4), ("https://fonts.google.com/specimen/Ubuntu", 4),
    ("https://fonts.google.com/specimen/M+PLUS+1p", 2), ("https://fonts.google.com/specimen/Lobster", 1),
    ("https://fonts.google.com/specimen/Noto+Sans+JP", 2),
]
for (address, count) in families {
    let font = try await loader.load(.web(address))
    try check(font.web?.faces.count == count, "\(font.family ?? "") \(font.web?.version ?? ""): \(font.web?.faces.count ?? 0) of \(count) files, \(font.web?.license ?? "")")
}
for (address, expected) in [
    ("https://fonts.google.com/specimen/No+Such+Font+4711", WebFontLoadError.familyNotFound("No Such Font 4711")),
    ("https://fonts.googleapis.com/css2?family=Product+Sans", .noOpenLicense("Product Sans")),
] {
    do {
        _ = try await loader.load(.web(address))
        throw Failure("\(address) was loaded")
    } catch let error as WebFontLoadError {
        // A name without a folder in google/fonts ends at the license, before Google Fonts is asked.
        try check(error == expected || error == .noOpenLicense("No Such Font 4711"), "refused: \(error.localizedDescription)")
    }
}

// A style with the font: written, opened again, and loaded on a “second device” with the same bytes.
var style = try StyleDocument(theme: BuiltinThemes.all[0])
var draft = StyleProjectDraft(sources: style.sources, baseRevision: style.revision)
for selector in style.sources.fontSelectors {
    try draft.useWebFont(selector, await loader.load(.web("https://fonts.google.com/specimen/Literata")))
}
style.sources = draft.sources
let opened = try StyleDocument.open(style.data())
let compiled = try opened.compile()
_ = try StyleExporter.export(opened, as: .word, webFonts: loader.catalog)
try await loader.remove(family: "Literata")
do {
    _ = try StyleExporter.export(opened, as: .word, webFonts: loader.catalog)
    throw Failure("exported without the font")
} catch let error as WebFontError {
    try check(error == .notLoaded(["Literata"]), "\(error)")
}
let named = opened.sources.webFonts.values.first!
let again = try await loader.load(named)
try check(again.web == named.web, "the same files came again")

#if canImport(CoreText)
let layout = try compiled.nativeText(
    mode: .light, blocks: [(.h1, "Webfonts"), (.paragraph, "Text with **strong** and _emphasis_.")],
    fontFiles: compiled.webFontFiles(loader.catalog))
try check(layout.report.runs.allSatisfy { $0.postScriptName.hasPrefix("Literata-") }, "Core Text drew \(Set(layout.report.runs.map(\.postScriptName)).sorted())")
#else
_ = compiled
#endif
