// SPDX-License-Identifier: Apache-2.0
// `.installed("Avenir Next")`: the style names a font of the device. A device without it is an error with the
// name, never another font.
import DesignTokensCore
import DocumentStyles
@testable import DocumentStyleTokens
import Foundation
import Testing

private let avenir = InstalledFontCatalog([400, 700].flatMap { weight in
    [false, true].map {
        InstalledFontFace(familyName: "Avenir Next", postScriptName: "AvenirNext-\(weight)\($0)", weight: weight, italic: $0)
    }
})
private let nothing = InstalledFontCatalog([])

/// A built-in theme whose fonts are all `binding`.
private func style(_ binding: FontFamilyBinding) throws -> StyleDocument {
    var style = try StyleDocument(theme: BuiltinThemes.all[0])
    var draft = StyleProjectDraft(sources: style.sources, baseRevision: style.revision)
    for selector in style.sources.fontSelectors { try draft.setFontFamily(selector, binding) }
    style.sources = draft.sources
    return style
}

@Test func anInstalledFontIsStoredByNameAndSurvivesTheFile() throws {
    let written = try style(.installed("Avenir Next", generic: .serif)).data()
    let opened = try StyleDocument.open(written)
    let binding = try #require(opened.sources.fontFamilies.values.first)
    #expect(binding.family == "Avenir Next" && binding.installed == true && binding.generic == .serif)
    #expect(try opened.data() == written)
    #expect(try opened.compile().installedFamilies == ["Avenir Next"])
}

@Test func aStyleWithoutInstalledFontsIsUnchanged() throws {
    let json = String(decoding: try JSONEncoder().encode(FontFamilyBinding(family: "Georgia", generic: .serif)), as: UTF8.self)
    #expect(!json.contains("installed"))
    // A plain name never asks the device.
    let compiled = try style(FontFamilyBinding(family: "Georgia", generic: .serif)).compile()
    #expect(compiled.installedFonts.isEmpty)
    #expect(try compiled.checkInstalledFonts(nothing).isEmpty)
}

@Test func namesWithSpacesAndOtherScriptsWork() throws {
    for name in ["Avenir Next", "Hiragino Mincho ProN", "ヒラギノ角ゴ ProN", "O'Neill Sans", "3270 Nerd Font"] {
        let compiled = try style(.installed(name)).compile()
        #expect(compiled.installedFamilies == [name])
        #expect(throws: InstalledFontError.notInstalled([name])) { try compiled.checkInstalledFonts(nothing) }
    }
}

@Test func privateAndEmptyNamesAreRefused() throws {
    for name in ["", ".SFNS-Regular", "system-ui", " Avenir Next", "A\nB", "A\"B"] {
        #expect {
            try style(.installed(name)).compile()
        } throws: { error in
            guard case StyleCompileError.failed(let findings) = error else { return false }
            return findings.contains { $0.code == "installed-font-name" }
        }
    }
    // The interface font needs no lookup.
    #expect(try style(.system()).compile().installedFonts.isEmpty)
}

@Test func everyExportStopsWhenTheFontIsMissing() throws {
    let style = try style(.installed("Avenir Next"))
    for format in StyleExportFormat.allCases {
        if [.styleDocument, .designTokens].contains(format) {
            _ = try StyleExporter.export(style, as: format, installedFonts: nothing)
        } else {
            #expect(throws: InstalledFontError.notInstalled(["Avenir Next"]), "\(format)") {
                try StyleExporter.export(style, as: format, installedFonts: nothing)
            }
            let export = try StyleExporter.export(style, as: format, installedFonts: avenir)
            #expect(export.findings.allSatisfy { $0.severity != .error })
        }
    }
    let compiled = try style.compile()
    #expect(throws: InstalledFontError.notInstalled(["Avenir Next"])) { try compiled.typst(availableFamilies: []) }
    #expect(InstalledFontError.notInstalled(["Avenir Next"]).localizedDescription.contains("Avenir Next"))
}

@Test func aMissingWeightIsAWarning() throws {
    let regular = InstalledFontCatalog([
        InstalledFontFace(familyName: "Avenir Next", postScriptName: "AvenirNext-Regular", weight: 400, italic: false)
    ])
    let findings = try style(.installed("Avenir Next")).compile().checkInstalledFonts(regular)
    #expect(findings.contains { $0.code == "installed-face-missing" && $0.subject == "Avenir Next 700" })
    #expect(findings.allSatisfy { $0.severity == .warning })
}

@Test func aStyleWithAMissingFontCanStillBeEdited() throws {
    var draft = StyleProjectDraft(sources: try Petrol.sources(), baseRevision: 1)
    let selector = try #require(draft.sources.fontBindings.keys.sorted().first)
    let before = draft.sources
    try draft.useInstalledFont(selector, family: "Avenir Next")
    #expect(draft.sources.fontBindings[selector] == nil)
    #expect(draft.familyName(of: selector) == "Avenir Next")
    #expect(draft.sources.fontFamilies[selector]?.installed == true)
    let compiled = try draft.sources.compile()
    #expect(compiled.installedFonts.contains { $0.role == .body && $0.familyName == "Avenir Next" })
    try draft.undo()
    #expect(draft.sources == before)
}

@Test func aFileAndAnInstalledFontOfOneNameAreNotMixed() throws {
    var draft = StyleProjectDraft(sources: try Petrol.sources(), baseRevision: 1)
    let binding = try #require(draft.sources.fontBindings["sans.source"])
    try draft.setFontFamily("sans.device", .installed(binding.familyName))
    var sources = draft.sources
    try sources.styles.set(["resourceNames", "sans.device"], to: .string("device"))
    try sources.styles.set(["styles", "headline", "font"], to: .string("sans.device"))
    #expect {
        try sources.compile()
    } throws: { error in
        guard case StyleCompileError.failed(let findings) = error else { return false }
        return findings.contains { $0.code == "installed-font-ambiguous" }
    }
}

@Test func theSystemFontTakesThePlaceOfAFile() async throws {
    var draft = StyleProjectDraft(sources: try Petrol.sources(), baseRevision: 1)
    try draft.useInstalledFont("sans.source", family: "No Such Font 4711")
    #expect(draft.sources.installedFamilies == ["No Such Font 4711"])
    #expect(await InstalledFontCatalog.request(draft.sources.installedFamilies) == ["No Such Font 4711"])
    try draft.useSystemFont("sans.source")
    #expect(draft.sources.installedFamilies.isEmpty && draft.sources.fontBindings["sans.source"] == nil)
    let compiled = try draft.sources.compile()
    #expect(compiled.resolved.light.style(for: .body).font?.isSystem == true)
    #expect(try compiled.checkInstalledFonts(nothing).isEmpty)
}

// MARK: The device

@Test func theDeviceFindsItsFontsOnlyByTheirExactName() throws {
    let device = InstalledFontCatalog.device
    #expect(throws: Never.self) { try? device.faces(of: "x") }
    guard let families = try? device.families() else { return }  // Linux without Fontconfig
    #expect(!families.contains { $0.hasPrefix(".") })
    #expect(try device.faces(of: "No Such Font 4711").isEmpty)
    #expect(try device.faces(of: ".AppleSystemUIFont").isEmpty)
    if let family = families.first(where: { $0.contains(" ") }) {
        let faces = try device.faces(of: family)
        #expect(!faces.isEmpty && faces.allSatisfy { $0.familyName == family && (1...1000).contains($0.weight) })
        #expect(try device.faces(of: family.replacingOccurrences(of: " ", with: "")).isEmpty)
    }
}

#if os(macOS)
@Test func theMacKnowsTheWeightsOfAvenirNextAndHelveticaNeue() throws {
    for name in ["Avenir Next", "Helvetica Neue"] {
        let faces = try InstalledFontCatalog.device.faces(of: name)
        for italic in [false, true] {
            for weight in [400, 700] {
                #expect(faces.contains { $0.weight == weight && $0.italic == italic }, "\(name) \(weight) \(italic): \(faces)")
            }
        }
    }
}
#endif
