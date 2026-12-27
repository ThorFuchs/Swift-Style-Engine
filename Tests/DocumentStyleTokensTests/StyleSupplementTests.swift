// SPDX-License-Identifier: Apache-2.0
// Patterns and fonts for a document writer that knows only DocumentStyles.
import DesignTokensCore
@testable import DocumentStyles
@testable import DocumentStyleTokens
import Foundation
import Testing

/// Petrol with changed resource bindings.
private func petrol(
    overrides: DocumentStyleOverrides = .init(), _ change: (inout StyleResourceBindings) throws -> Void = { _ in }
) throws -> CompiledStyleProject {
    let decoder = JSONDecoder()
    var resources = try decoder.decode(StyleResourceBindings.self, from: Data(contentsOf: Petrol.resourcesURL))
    try change(&resources)
    return try CompiledStyleProject.compile(
        resolver: DTCGResolver(data: Data(contentsOf: Petrol.resolverURL)), resources: resources,
        sheet: decoder.decode(StyleSheetDocument.self, from: Data(contentsOf: Petrol.stylesURL)), overrides: overrides)
}

/// Bytes that start like an OpenType font, different for every selector.
private func fakeFont(_ selector: String, magic: String = "OTTO") -> Data { Data((magic + selector).utf8) }

private func bindFakeFonts(_ resources: inout StyleResourceBindings, magic: String = "OTTO") {
    for selector in resources.fonts.keys {
        resources.fonts[selector]?.sha256 = SHA256Digest.hex(of: fakeFont(selector, magic: magic))
    }
}

/// The bytes for a binding made by `bindFakeFonts`.
private func fakeData(_ binding: FontResourceBinding, magic: String = "OTTO") -> Data? {
    ["sans.source", "sans.source.bold", "sans.source.italic"].map { fakeFont($0, magic: magic) }
        .first { SHA256Digest.hex(of: $0) == binding.sha256 }
}

@Test func thePatternReachesPagesBooksAndTypst() throws {
    let style = try petrol()
    let supplement = try style.supplement()
    try supplement.validate(for: style.resolved)
    for mode in ThemeMode.allCases {
        let page = try #require(supplement.text(for: .page(mode)) { $0.name })
        // The same rule as in the sheet of the project.
        let rule = try #require(page.split(separator: "\n").first { $0.hasPrefix("main thead tr { background-image:") })
        #expect(try style.css(mode: mode).source.contains(rule))
    }
    let book = try #require(supplement.text(for: .book) { $0.name })
    #expect(book.components(separatedBy: "body thead tr { background-image:").count == 3)
    #expect(book.contains("@media (prefers-color-scheme: dark) {\n  body thead tr"))
    let typst = try #require(supplement.texts[.typst])
    #expect(typst.contains("\n  light: (\n    header-row: tiling(") && typst.contains("\n  dark: (\n    header-row: tiling("))
    #expect(typst.contains("#let supplement(mode: \"light\", body)"))
    #expect(typst.components(separatedBy: "tiling(size:").count == 3)
}

@Test func theDigestTellsPatternsApartThatShareAStyleIdentity() throws {
    let style = try petrol()
    let other = try petrol { resources in
        var paint = try #require(resources.paints["surface.header"])
        paint.channels["primary"] = paint.channels["background"]
        resources.paints["surface.header"] = paint
    }
    #expect(style.resolved.styleIdentity == other.resolved.styleIdentity)
    #expect(try style.supplement().digest != other.supplement().digest)
    #expect(try style.supplement() == petrol().supplement())
}

@Test func onlyAPatternInItsOwnSurfaceIsDrawn() throws {
    // A document can give the header row another surface of the style. Then that one shows.
    let decoder = JSONDecoder()
    var resources = try decoder.decode(StyleResourceBindings.self, from: Data(contentsOf: Petrol.resourcesURL))
    resources.fills["surface.plain"] = FillBinding(color: "color.ink")
    var sheet = try decoder.decode(StyleSheetDocument.self, from: Data(contentsOf: Petrol.stylesURL))
    sheet.resourceNames["surface.plain"] = "plain"
    sheet.assignments["blockquote"] = "note"
    sheet.styles["note"] = StyleDefinition(surface: .value("surface.plain"))
    func compile(_ surface: String) throws -> CompiledStyleProject {
        try .compile(
            resolver: DTCGResolver(data: Data(contentsOf: Petrol.resolverURL)), resources: resources, sheet: sheet,
            overrides: .init(styles: ["table.header-row": .init(surfaceRef: surface)]))
    }
    #expect(try compile("surface/header").supplement().texts[.typst] != nil)
    #expect(try compile("surface/plain").supplement().isEmpty)

    // A document that changes other parts of the theme has another identity, so the supplement of the plain theme
    // doesn't fit it.
    let larger = DocumentStyleOverrides(styles: ["paragraph": .init(text: .init(weight: .bold))])
    let changed = try petrol(overrides: larger)
    #expect(throws: ThemeSupplementError.self) { try petrol().supplement().validate(for: changed.resolved) }
    #expect(try changed.supplement().texts[.page(.light)] != nil)
    #expect(throws: Never.self) { try changed.supplement().validate(for: changed.resolved) }
}

@Test func targetsWithoutPatternsSaySo() throws {
    let supplement = try petrol().supplement()
    for target in [ThemeTarget.docx, .odt, .latex] {
        #expect(supplement.losses(in: target).contains { $0.role == .tableHeaderRow && $0.property == .surface }, "\(target)")
    }
    for target in [ThemeTarget.css, .typst] {
        #expect(!supplement.losses(in: target).contains { $0.property == .surface }, "\(target)")
    }
}

@Test func aStyleWithoutPatternsAndFilesNeedsNothing() throws {
    for theme in BuiltinThemes.all {
        let style = try StyleDocument(theme: theme).compile()
        let supplement = try style.supplement()
        #expect(supplement.isEmpty && supplement.losses.isEmpty, "\(theme.name)")
    }
}

@Test func fontFilesComeWithTheirRules() throws {
    let style = try petrol { bindFakeFonts(&$0) }
    let supplement = try style.supplement { fakeData($0) }
    #expect(Set(supplement.files.map(\.name)) == ["SourceSans3-Regular.otf", "SourceSans3-Bold.otf", "SourceSans3-It.otf"])
    #expect(supplement.files.allSatisfy { $0.mediaType == "font/otf" && $0.sha256 == SHA256Digest.hex(of: $0.data) })
    for output in [ThemeSupplement.Output.page(.light), .page(.dark), .book] {
        let css = try #require(supplement.text(for: output) { "fonts/\($0.name)" })
        #expect(css.components(separatedBy: "@font-face").count == 4)
        #expect(css.contains("src: url('fonts/SourceSans3-Bold.otf') format('opentype'); font-weight: 700"))
        #expect(!css.contains(ThemeSupplement.referencePrefix))
        #expect(supplement.files(for: output).count == 3)
    }
    #expect(!supplement.losses(in: .css).contains { $0.property == .font })
    #expect(supplement.losses(in: .docx).contains { $0.property == .font && $0.role == .body })
    #expect(try supplement.digest != style.supplement().digest)
}

@Test func aFontWithoutItsOwnBytesStaysAName() throws {
    let style = try petrol { bindFakeFonts(&$0) }
    for data in [nil, Data("OTTO other bytes".utf8)] {
        let supplement = try style.supplement { _ in data }
        #expect(supplement.files.isEmpty)
        #expect(!(supplement.texts.values.contains { $0.contains("@font-face") }))
        let loss = try #require(supplement.losses(in: .css).first { $0.property == .font })
        #expect(loss.reason.contains(data == nil ? "no file" : "differs"))
    }
}

@Test func formatsThatATargetCantUseAreNamed() throws {
    let collection = try petrol { bindFakeFonts(&$0, magic: "ttcf") }.supplement { fakeData($0, magic: "ttcf") }
    #expect(collection.files.count == 3 && collection.files(for: .book).isEmpty)
    #expect(collection.losses(in: .css).contains { $0.property == .font })
    #expect(!collection.losses(in: .typst).contains { $0.property == .font })
    let web = try petrol { bindFakeFonts(&$0, magic: "wOF2") }.supplement { fakeData($0, magic: "wOF2") }
    #expect(web.files(for: .book).count == 3)
    #expect(web.losses(in: .typst).contains { $0.property == .font })
}

@Test func filesWithTheSameNameStayApart() throws {
    let style = try petrol { resources in
        bindFakeFonts(&resources)
        for selector in resources.fonts.keys { resources.fonts[selector]?.file = "\(selector)/Größe 1.otf" }
    }
    let names = try style.supplement { fakeData($0) }.files.map(\.name)
    #expect(Set(names).count == 3 && names.contains("Gr--e-1.otf"))
}
