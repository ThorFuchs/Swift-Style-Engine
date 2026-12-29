// SPDX-License-Identifier: Apache-2.0
// `.web("https://fonts.google.com/specimen/Literata")`: what an address may be, and what a style says about files that
// aren't there. Nothing here uses the network.
import DesignTokensCore
import DocumentStyles
@testable import DocumentStyleTokens
import Foundation
import Testing

private let literata = "https://fonts.google.com/specimen/Literata"

private func loaded(_ digit: Character = "a", weights: [Int] = [400, 700]) -> WebFontBinding {
    WebFontBinding(version: "v40", license: "SIL Open Font License 1.1", faces: weights.flatMap { weight in
        [false, true].map { italic in
            WebFontFace(weight: weight, italic: italic, postScriptName: "Literata-\(weight)\(italic ? "Italic" : "")",
                        sha256: String(repeating: digit, count: 60) + String(format: "%03d", weight) + (italic ? "1" : "0"))
        }
    })
}

private func style(_ binding: FontFamilyBinding) throws -> StyleDocument {
    var style = try StyleDocument(theme: BuiltinThemes.all[0])
    var draft = StyleProjectDraft(sources: style.sources, baseRevision: style.revision)
    for selector in style.sources.fontSelectors { try draft.setFontFamily(selector, binding) }
    style.sources = draft.sources
    return style
}

private func literataBinding(_ web: WebFontBinding) throws -> FontFamilyBinding {
    var binding = try FontFamilyBinding.web(literata, generic: .serif)
    binding.web = web
    return binding
}

private let everything = WebFontCatalog { URL(fileURLWithPath: "/fonts/\($0).ttf") }

@Test(arguments: [
    (literata, "Literata"),
    (" https://fonts.google.com/specimen/Exo+2?query=exo#styles\n", "Exo 2"),
    ("https://fonts.google.com/specimen/Exo%202/about", "Exo 2"),
    ("HTTPS://FONTS.GOOGLE.COM/specimen/M+PLUS+1p", "M PLUS 1p"),
    ("https://fonts.googleapis.com/css2?family=Source+Serif+4:ital,opsz,wght@0,8..60,200..900&display=swap", "Source Serif 4"),
    ("https://fonts.googleapis.com/css?family=Open+Sans:400,700", "Open Sans"),
])
func anAddressOfGoogleFontsNamesAFamily(address: String, family: String) throws {
    #expect(try WebFontAddress(address).family == family)
}

@Test(arguments: [
    "", "Literata", "http://fonts.google.com/specimen/Literata", "file:///fonts.google.com/specimen/Literata",
    "https://example.com/specimen/Literata", "https://fonts.google.com.example.com/specimen/Literata",
    "https://example.com/https://fonts.google.com/specimen/Literata", "https://fonts.google.com@example.com/specimen/Literata",
    "https://user@fonts.google.com/specimen/Literata", "https://fonts.google.com:444/specimen/Literata",
    "https://fonts.google.com\\@example.com/specimen/Literata", "https://fonts.google.com/", "https://fonts.google.com/icons/Literata",
    "https://fonts.google.com/specimen/Literata/a/b", "https://fonts.gstatic.com/s/literata/v40/font.ttf",
    "https://fonts.googleapis.com/icon?family=Material+Icons", "https://use.typekit.net/abc1def.css", "https://fonts.google.com/specimen/Lit rata",
])
func anyOtherAddressIsRefused(address: String) {
    #expect(throws: WebFontAddressError.notGoogleFonts) { try WebFontAddress(address) }
}

@Test func aNameThatCouldChangeTheRequestIsRefused() {
    for name in ["", "..", "%2E%2E", "A%2FB", "A%26family=B", "A%3AB", "A++B", "+A", "A%0AB", "%C3%84", "A%00", "%ZZ", "a.b", String(repeating: "A", count: 101)] {
        #expect(throws: WebFontAddressError.invalidFamily, "\(name)") { try WebFontAddress("https://fonts.google.com/specimen/\(name)") }
    }
    #expect(throws: WebFontAddressError.invalidFamily) { try WebFontAddress("https://fonts.googleapis.com/css2?display=swap") }
    for query in ["family=A&family=B", "family=A%7CB", "family=A|B"] where URLComponents(string: "https://a.b/?\(query)") != nil {
        #expect(throws: WebFontAddressError.severalFamilies, "\(query)") { try WebFontAddress("https://fonts.googleapis.com/css2?\(query)") }
    }
}

@Test func aWebFontSurvivesTheFileWithItsDigests() throws {
    let fresh = try FontFamilyBinding.web(literata, generic: .serif)
    #expect(fresh.family == "Literata" && fresh.web?.isLoaded == false && fresh.installed == nil)
    let binding = try literataBinding(loaded())
    let written = try style(binding).data()
    let opened = try StyleDocument.open(written)
    #expect(opened.sources.webFonts.values.allSatisfy { $0.web == binding.web } && !opened.sources.webFonts.isEmpty)
    #expect(try opened.data() == written)
    // The file holds what was loaded, not the address.
    #expect(!String(decoding: written, as: UTF8.self).contains("fonts.google.com"))
    let plain = String(decoding: try JSONEncoder().encode(FontFamilyBinding(family: "Georgia", generic: .serif)), as: UTF8.self)
    #expect(!plain.contains("web"))
}

@Test func aFontThatWasNeverLoadedCanBeEditedButNotExported() throws {
    let style = try style(.web(literata))
    let compiled = try style.compile()
    #expect(compiled.webFamilies.keys.sorted() == ["Literata"] && compiled.boundFaces.isEmpty)
    #expect(throws: WebFontError.notLoaded(["Literata"])) { try compiled.checkWebFonts(everything) }
    #expect(throws: WebFontError.notLoaded(["Literata"])) { try compiled.typst(availableFamilies: []) }
    for format in StyleExportFormat.allCases {
        if [.styleDocument, .designTokens].contains(format) {
            _ = try StyleExporter.export(style, as: format)
        } else {
            #expect(throws: WebFontError.notLoaded(["Literata"]), "\(format)") {
                try StyleExporter.export(style, as: format, webFonts: everything)
            }
        }
    }
}

@Test func anExportNeedsEveryFileOnThisDevice() throws {
    let web = loaded()
    let style = try style(literataBinding(web))
    let lost = web.faces[0].sha256
    let partial = WebFontCatalog { $0 == lost ? nil : URL(fileURLWithPath: "/fonts/\($0)") }
    for format in StyleExportFormat.allCases where ![.styleDocument, .designTokens].contains(format) {
        for catalog in [WebFontCatalog.none, partial] {
            #expect(throws: WebFontError.notLoaded(["Literata"]), "\(format)") {
                try StyleExporter.export(style, as: format, webFonts: catalog)
            }
        }
        let export = try StyleExporter.export(style, as: format, webFonts: everything)
        #expect(export.findings.contains { $0.code == "web-font-needed" && $0.detail.contains("specimen/Literata") }, "\(format)")
        #expect(export.findings.allSatisfy { $0.severity != .error })
    }
    #expect(WebFontError.notLoaded(["Literata"]).localizedDescription.contains("Literata"))
}

@Test func loadedFilesAreBoundFaces() throws {
    let compiled = try style(literataBinding(loaded())).compile()
    #expect(compiled.boundFaces.count == 4)
    let body = try #require(compiled.faces.first { $0.role == .body }?.binding)
    #expect(body.sha256 == loaded().faces[0].sha256 && body.file == "Literata-400.ttf" && body.provider == "google-fonts")
    #expect(try compiled.webFontFiles(everything)[body.faceID]?.lastPathComponent == "\(body.sha256).ttf")
    #expect(compiled.fontCuts(of: "Literata").isSuperset(of: [WebFontCut(weight: 400), WebFontCut(weight: 700)]))
    #expect(try compiled.css(mode: .light).source.contains("Literata-400.ttf"))
}

@Test func aDamagedBindingIsRefused() throws {
    func refused(_ code: String, _ change: (inout FontFamilyBinding) -> Void) throws {
        var binding = try literataBinding(loaded())
        change(&binding)
        #expect(throws: StyleCompileError.self) { try style(binding).compile() }
        do { _ = try style(binding).compile() } catch StyleCompileError.failed(let findings) {
            #expect(findings.contains { $0.code == code }, "\(findings)")
        }
    }
    try refused("web-font-invalid") { $0.web?.provider = "example.com" }
    try refused("web-font-invalid") { $0.family = "../Literata" }
    try refused("web-font-invalid") { $0.installed = true }
    try refused("web-font-invalid") { $0.web?.license = nil }
    try refused("web-font-invalid") { $0.web?.faces[0].sha256 = "ABC" }
    try refused("web-font-invalid") { $0.web?.faces[0].postScriptName = "../../font" }
    try refused("web-font-invalid") { $0.web?.faces[0].weight = 0 }
    try refused("web-font-invalid") { $0.web?.faces.append(loaded("b").faces[0]) }
}

@Test func aWebFontTakesThePlaceOfAFileAndIsUndoneInOneStep() throws {
    var draft = StyleProjectDraft(sources: try Petrol.sources(), baseRevision: 1)
    let selector = try #require(draft.sources.fontBindings.keys.sorted().first)
    let before = draft.sources
    try draft.useWebFont(selector, .web(literata))
    #expect(draft.sources.fontBindings[selector] == nil && draft.familyName(of: selector) == "Literata")
    #expect(try draft.sources.compile().webFamilies["Literata"]?.isLoaded == false)
    try draft.undo()
    #expect(draft.sources == before)
}

@Test func selectorsWithOneWebFontShareItsFiles() throws {
    var draft = StyleProjectDraft(sources: try style(.web(literata, generic: .serif)).sources, baseRevision: 1)
    let selectors = draft.sources.webFonts.keys.sorted()
    try #require(selectors.count > 1)
    let before = draft.sources
    try draft.useWebFont(selectors[0], literataBinding(loaded()))
    #expect(draft.sources.webFonts.values.allSatisfy { $0.web == loaded() })
    _ = try draft.sources.compile()
    try draft.undo()
    #expect(draft.sources == before)
}

@Test func thePreviewWarnsAndCanStillApply() throws {
    var session = StyleStudioSession(style: try style(literataBinding(loaded())))
    let without = session.preview()
    #expect(without.diagnostics.contains { $0.code == "web-font-missing" && $0.severity == .warning } && without.canApply)
    #expect(!session.preview(webFonts: everything).diagnostics.contains { $0.code == "web-font-missing" })
    session.cancel()
}
