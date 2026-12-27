// SPDX-License-Identifier: Apache-2.0
// Patterns and font files of a style for a document writer that knows only DocumentStyles.
import DocumentStyles
import Foundation

extension CompiledStyleProject {
    /// What an output of ``resolved`` needs beside it: its patterns and font files.
    ///
    /// ```swift
    /// let style = try document.compile()
    /// let supplement = try style.supplement { binding in
    ///     binding.license == "OFL-1.1" ? try Data(contentsOf: url(of: binding)) : nil
    /// }
    /// ```
    ///
    /// A pattern is left out where a document's own changes gave its role another surface.
    ///
    /// - Parameters:
    ///   - pageScope: The element that holds the document on a page, as for `CSSThemeProjector.stylesheet`.
    ///   - bookScope: The same in a book, as for `CSSThemeProjector.epubStylesheet`.
    ///   - fontData: The bytes of a bound font file, or `nil` if the host doesn't have it or its license doesn't let it
    ///     be passed on. Without the bytes, or with others than the style names, the font stays a name and
    ///     ``ThemeSupplement/losses`` says so.
    public func supplement(
        pageScope: String = "main", bookScope: String = "body",
        fontData: (FontResourceBinding) throws -> Data? = { _ in nil }
    ) throws -> ThemeSupplement {
        let tiles = visibleTiles
        var fonts = SupplementFonts()
        for (_, binding) in boundFaces { try fonts.add(binding, data: fontData(binding)) }

        var texts: [ThemeSupplement.Output: String] = [:]
        func add(_ output: ThemeSupplement.Output, _ lines: [String]) {
            guard !lines.isEmpty else { return }
            texts[output] = (["/* Patterns and fonts of the style. */"] + lines).joined(separator: "\n") + "\n"
        }
        for mode in ThemeMode.allCases {
            add(.page(mode), try fonts.rules + Self.tileRules(tiles, mode: mode, scope: pageScope))
        }
        let light = try Self.tileRules(tiles, mode: .light, scope: bookScope)
        let dark = try Self.tileRules(tiles, mode: .dark, scope: bookScope).filter { !light.contains($0) }
        add(.book, fonts.rules + light
            + (dark.isEmpty ? [] : ["@media (prefers-color-scheme: dark) {"] + dark.map { "  " + $0 } + ["}"]))
        texts[.typst] = try typstSupplement(tiles)

        var losses: [ThemePropertyLoss] = []
        for target in [ThemeTarget.css, .typst, .latex, .docx, .odt] {
            for use in tiles {
                guard let reason = Self.supplementReason(use, target: target) else { continue }
                losses.append(ThemePropertyLoss(
                    target: target, role: use.role, property: .surface,
                    reason: "\(reason); the pattern “\(use.pattern.key)” becomes a plain color."))
            }
            for use in self.fonts {
                let missing = fonts.missing(in: target, family: use.binding.familyName)
                guard !missing.isEmpty else { continue }
                losses.append(ThemePropertyLoss(
                    target: target, role: use.role, property: .font,
                    reason: "“\(use.binding.familyName)” is named, not included: \(missing.joined(separator: ", "))."))
            }
        }
        return try ThemeSupplement(theme: resolved, texts: texts, files: fonts.files, losses: losses)
    }

    /// The tiles whose role still has the surface that the style gave it.
    private var visibleTiles: [TileUse] {
        tiles.filter { use in
            ThemeMode.allCases.allSatisfy { mode in
                guard let color = use.fallbackColors?[mode] ?? (try? use.fills[mode]?.colors[.background]?.hex()),
                      case .solid(let shown)? = resolved.mode(mode).style(for: use.role).surface else { return false }
                return shown.hex.caseInsensitiveCompare(color) == .orderedSame
            }
        }
    }

    private static func supplementReason(_ use: TileUse, target: ThemeTarget) -> String? {
        switch target {
        case .css, .typst: unsupportedReason(use, target: target.rawValue)
        case .latex: "The LaTeX package draws no patterns"
        case .docx: "Word has no background patterns of this kind"
        default: "OpenDocument styles draw no patterns"
        }
    }

    /// A module whose function sets the fill of tables again, with the pattern in the header row.
    private func typstSupplement(_ tiles: [TileUse]) throws -> String? {
        // A cell covers its row, as in `theme.typ`.
        guard let use = tiles.last(where: { Self.drawsTile($0, target: "typst") }),
              resolved.light.style(for: .tableHeader).surface == nil else { return nil }
        var lines = ["// Patterns of the style, after the module of its theme.", "#let fills = ("]
        for mode in ThemeMode.allCases {
            let style = resolved.mode(mode)
            // The function replaces the fill of `theme.typ`, so it repeats the one of the other rows.
            let body = [DocumentStyleRole.tableBodyCell, .tableBodyRow, .table].lazy
                .compactMap { style.style(for: $0).surface }.first
            lines.append("  \(mode == .light ? "light" : "dark"): (")
            lines.append("    header-row: \(try tiling(use, mode: mode)),")
            lines.append("    body-row: \(body.map(Self.typstFill) ?? "none"),")
            lines.append("  ),")
        }
        lines += [
            ")", "",
            "#let supplement(mode: \"light\", body) = {",
            "  let fill = fills.at(mode)",
            "  set table(fill: (_, y) => if y == 0 { fill.header-row } else { fill.body-row })",
            "  body",
            "}",
        ]
        return lines.joined(separator: "\n") + "\n"
    }

    private static func typstFill(_ surface: ResolvedSurface) -> String {
        switch surface {
        case .solid(let color): "rgb(\"\(color.hex)\")"
        case .linear(let from, let to, let degrees):
            "gradient.linear(rgb(\"\(from.hex)\"), rgb(\"\(to.hex)\"), angle: \(TypstNumber.format(degrees))deg)"
        }
    }
}

/// The font files of a supplement, their CSS rules, and the faces that stay a name.
private struct SupplementFonts {
    var files: [ThemeSupplement.File] = []
    var rules: [String] = []
    /// Why a face can't be used, by family, for every target or for one.
    private var problems: [(family: String, target: ThemeTarget?, text: String)] = []

    mutating func add(_ binding: FontResourceBinding, data: Data?) throws {
        let face = "\(binding.weight)\(binding.style == "italic" ? " italic" : "")"
        func problem(_ text: String, _ target: ThemeTarget? = nil) {
            problems.append((binding.familyName, target, "\(face) (\(text))"))
        }
        guard let data else { return problem("no file") }
        guard SHA256Digest.hex(of: data) == binding.sha256.lowercased() else {
            return problem("the file differs from the one in the style")
        }
        guard let format = Self.format(of: data) else { return problem("not a font file") }
        let file: ThemeSupplement.File
        // Two faces of a collection share one file.
        if let known = files.first(where: { $0.sha256 == binding.sha256.lowercased() }) {
            file = known
        } else {
            file = try ThemeSupplement.File(name: fileName(binding), mediaType: format.mediaType, data: data)
            files.append(file)
        }
        if let css = format.css {
            rules.append("@font-face { font-family: \(CSSThemeProjector.string(binding.familyName)); "
                + "src: url(\"\(file.reference)\") format('\(css)'); font-weight: \(binding.weight); "
                + "font-style: \(binding.style == "italic" ? "italic" : "normal"); }")
        } else {
            problem("CSS can't choose a face of a collection", .css)
        }
        if format.mediaType.hasPrefix("font/woff") { problem("Typst reads no web fonts", .typst) }
    }

    func missing(in target: ThemeTarget, family: String) -> [String] {
        guard [.css, .typst].contains(target) else { return ["fonts are not embedded in this format"] }
        return problems.filter { $0.family == family && ($0.target == nil || $0.target == target) }.map(\.text)
    }

    /// The name of the bound file with plain characters. A name that is taken gets the start of the digest.
    private func fileName(_ binding: FontResourceBinding) -> String {
        let last = binding.file.split(separator: "/").last.map(String.init) ?? ""
        var name = String(last.unicodeScalars.map { scalar in
            scalar.isASCII && (scalar.properties.isAlphabetic || scalar.properties.numericType != nil || "._-".unicodeScalars.contains(scalar))
                ? Character(scalar) : "-"
        }.suffix(120))
        if name.isEmpty || name.hasPrefix(".") { name = "font" + name }
        let isTaken = files.contains { $0.name.lowercased() == name.lowercased() }
        return isTaken ? "\(binding.sha256.lowercased().prefix(12))-\(name)" : name
    }

    /// The format by the first bytes, because a name can be wrong.
    private static func format(of data: Data) -> (mediaType: String, css: String?)? {
        switch Array(data.prefix(4)) {
        case Array("OTTO".utf8): ("font/otf", "opentype")
        case [0, 1, 0, 0], Array("true".utf8): ("font/ttf", "truetype")
        case Array("ttcf".utf8): ("font/collection", nil)
        case Array("wOFF".utf8): ("font/woff", "woff")
        case Array("wOF2".utf8): ("font/woff2", "woff2")
        default: nil
        }
    }
}
