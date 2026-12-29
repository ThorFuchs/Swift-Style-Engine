// SPDX-License-Identifier: Apache-2.0
// Fonts a style takes from Google Fonts: `.web("https://fonts.google.com/specimen/Literata")`. This file only reads
// the address, keeps what was loaded in the style and says what is missing. It never uses the network; the product
// WebFonts loads the files when a person asks.
import DesignTokensCore
import DocumentStyles
import Foundation

/// Why an address isn't taken as a web font.
public enum WebFontAddressError: Error, Equatable, Sendable, CustomStringConvertible, LocalizedError {
    /// Not an `https` address of Google Fonts in one of the two known forms.
    case notGoogleFonts
    /// A CSS link that names more than one family.
    case severalFamilies
    /// The address is of Google Fonts, but names no family, or one with characters no family has.
    case invalidFamily

    public var description: String {
        switch self {
        case .notGoogleFonts:
            "Only addresses of Google Fonts are accepted, such as https://fonts.google.com/specimen/Literata."
        case .severalFamilies: "This address names several font families. Use one address for each."
        case .invalidFamily: "This address doesn’t name a font family."
        }
    }

    public var errorDescription: String? { description }
}

/// The family that an address of Google Fonts names.
///
/// Two forms are read: the page of a font, `https://fonts.google.com/specimen/Exo+2`, and a CSS link,
/// `https://fonts.googleapis.com/css2?family=Exo+2:wght@400;700`. Only the name is taken from them. Nothing ever
/// requests the address itself.
public struct WebFontAddress: Hashable, Sendable {
    public let family: String

    public init(_ address: String) throws(WebFontAddressError) {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= 4096, text.utf8.allSatisfy({ (0x21...0x7E).contains($0) && $0 != 0x5C }),
              let parts = URLComponents(string: text), parts.scheme?.lowercased() == "https",
              parts.user == nil, parts.password == nil, parts.port == nil
        else { throw .notGoogleFonts }
        let path = parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let names: [String]
        switch parts.host?.lowercased() {
        case "fonts.google.com":
            // The page may have a tab after the name, such as `/about`.
            guard (3...4).contains(path.count), path[0].isEmpty, path[1] == "specimen" else { throw .notGoogleFonts }
            names = [path[2]]
        case "fonts.googleapis.com":
            guard path == ["", "css2"] || path == ["", "css"] else { throw .notGoogleFonts }
            names = (parts.percentEncodedQuery ?? "").split(separator: "&").filter { $0.hasPrefix("family=") }
                .flatMap { Self.decoded(String($0.dropFirst(7))).split(separator: "|", omittingEmptySubsequences: false) }
                .map { String($0.prefix { $0 != ":" }) }
        default: throw .notGoogleFonts
        }
        guard names.count <= 1 else { throw .severalFamilies }
        let family = Self.decoded(names.first ?? "")
        guard Self.isFamilyName(family) else { throw .invalidFamily }
        self.family = family
    }

    private static func decoded(_ text: String) -> String {
        text.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? ""
    }

    /// Whether a name can be one of Google Fonts: ASCII letters and digits in words with one space or hyphen between.
    static func isFamilyName(_ name: String) -> Bool {
        name.utf8.count <= 100 && name.split(omittingEmptySubsequences: false, whereSeparator: { $0 == " " || $0 == "-" }).allSatisfy { word in
            !word.isEmpty && word.utf8.allSatisfy {
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
            }
        }
    }
}

/// A weight with its slant.
public struct WebFontCut: Hashable, Comparable, Sendable {
    /// The CSS weight, 1 to 1000.
    public var weight: Int
    public var italic: Bool

    public init(weight: Int, italic: Bool = false) {
        self.weight = weight
        self.italic = italic
    }

    /// Regular and bold, upright and italic: what a document needs even if no role names it.
    public static let standard: Set<WebFontCut> = [
        .init(weight: 400), .init(weight: 700), .init(weight: 400, italic: true), .init(weight: 700, italic: true),
    ]

    public static func < (a: Self, b: Self) -> Bool { (a.italic ? 1 : 0, a.weight) < (b.italic ? 1 : 0, b.weight) }
}

/// One loaded font file, by its bytes.
public struct WebFontFace: Codable, Hashable, Sendable {
    public var weight: Int
    /// `normal` or `italic`.
    public var style: String
    public var postScriptName: String
    /// Lowercase hex SHA-256 of the file.
    public var sha256: String

    public init(weight: Int, italic: Bool, postScriptName: String, sha256: String) {
        self.weight = weight
        style = italic ? "italic" : "normal"
        self.postScriptName = postScriptName
        self.sha256 = sha256
    }

    public var cut: WebFontCut { WebFontCut(weight: weight, italic: style == "italic") }
}

/// Where a web font comes from and the files that were loaded. Without faces it hasn't been loaded yet.
public struct WebFontBinding: Codable, Equatable, Sendable {
    /// The only provider so far.
    public static let googleFonts = "google-fonts"

    public var provider: String
    /// Google's version of the family, such as `v40`.
    public var version: String?
    public var license: String?
    public var faces: [WebFontFace]

    public init(provider: String = Self.googleFonts, version: String? = nil, license: String? = nil, faces: [WebFontFace] = []) {
        self.provider = provider
        self.version = version
        self.license = license
        self.faces = faces
    }

    public var isLoaded: Bool { !faces.isEmpty }

    /// What is wrong with the binding of a family in a style file, or `nil`.
    func problem(family: String) -> String? {
        guard provider == Self.googleFonts else { return "“\(provider)” is not a provider of web fonts" }
        guard WebFontAddress.isFamilyName(family) else { return "“\(family)” is not the name of a Google font" }
        guard isLoaded else { return nil }
        guard let version, !version.isEmpty, let license, !license.isEmpty else { return "version or license is missing" }
        for face in faces {
            guard (1...1000).contains(face.weight), ["normal", "italic"].contains(face.style),
                  Self.isPlain(face.postScriptName), face.sha256.utf8.count == 64,
                  face.sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
            else { return "a face is incomplete" }
        }
        guard Set(faces.map(\.cut)).count == faces.count, Set(faces.map(\.postScriptName)).count == faces.count else {
            return "two faces have the same weight and slant or the same name"
        }
        return nil
    }

    /// Whether a PostScript name can be a file name as it is.
    static func isPlain(_ name: String) -> Bool {
        (1...100).contains(name.utf8.count) && name.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }
    }

    /// The loaded files as bound faces, so that every output treats them like any other font with a file.
    func bindings(family: String, generic: GenericFontFamily) -> [FontResourceBinding] {
        let id = family.lowercased().filter { $0.isLetter || $0.isNumber }
        return faces.map { face in
            FontResourceBinding(
                provider: provider, revision: version ?? "", catalogRevision: nil, familyID: id, familyName: family,
                faceID: "\(provider)/\(id)/\(face.weight)-\(face.style)", faceIndex: 0, file: "\(face.postScriptName).ttf",
                sha256: face.sha256, weight: face.weight, style: face.style, generic: generic, license: license ?? "")
        }
    }
}

extension FontFamilyBinding {
    /// A font from Google Fonts, by the address of its page or its CSS link, such as
    /// `.web("https://fonts.google.com/specimen/Literata")`.
    ///
    /// Only the family name is read from the address, and nothing is loaded here. `WebFontLoader` in the product
    /// WebFonts loads the files and returns the binding with them.
    public static func web(_ address: String, generic: GenericFontFamily = .sansSerif, label: String? = nil) throws(WebFontAddressError) -> Self {
        var binding = Self(family: try WebFontAddress(address).family, generic: generic, label: label)
        binding.web = WebFontBinding()
        return binding
    }
}

/// Why a style can't be used with its web fonts.
public enum WebFontError: Error, Equatable, Sendable, CustomStringConvertible, LocalizedError {
    /// Families whose files aren't on this device. No other font takes their place.
    case notLoaded([String])

    public var description: String {
        switch self {
        case .notLoaded(let names):
            "The style needs \(names.count == 1 ? "a web font that isn’t" : "web fonts that aren’t") loaded on this device: "
                + names.joined(separator: ", ")
        }
    }

    public var errorDescription: String? { description }
}

/// The web font files on this device, looked up by their bytes.
public struct WebFontCatalog: Sendable {
    private let lookup: @Sendable (String) -> URL?

    /// - Parameter file: The checked file with this SHA-256, or `nil`.
    public init(file: @escaping @Sendable (_ sha256: String) -> URL?) { lookup = file }

    /// No web font is loaded.
    public static let none = WebFontCatalog { _ in nil }

    public func file(sha256: String) -> URL? { lookup(sha256) }
}

extension CompiledStyleProject {
    /// Checks that every file of the style's web fonts is on this device. Throws ``WebFontError/notLoaded(_:)`` with the
    /// names of all families that aren't complete.
    public func checkWebFonts(_ catalog: WebFontCatalog) throws(WebFontError) {
        let missing = webFamilies.filter { _, web in
            !web.isLoaded || web.faces.contains { catalog.file(sha256: $0.sha256) == nil }
        }
        guard missing.isEmpty else { throw .notLoaded(missing.keys.sorted()) }
    }

    /// The files of the web fonts by face ID, for `nativeText(mode:blocks:fontFiles:)`.
    public func webFontFiles(_ catalog: WebFontCatalog) throws(WebFontError) -> [String: URL] {
        try checkWebFonts(catalog)
        var files: [String: URL] = [:]
        for (family, web) in webFamilies {
            for binding in web.bindings(family: family, generic: .serif) { files[binding.faceID] = catalog.file(sha256: binding.sha256) }
        }
        return files
    }

    /// The weights and slants in which the style sets a family.
    public func fontCuts(of family: String) -> Set<WebFontCut> {
        let body = resolved.light.style(for: .body)
        return Set(resolved.light.styles.compactMap { style in
            guard Self.setsText(style.role), (style.font ?? body.font)?.family == family else { return nil }
            return WebFontCut(weight: Self.weight(of: style), italic: style.text.slant == .italic)
        })
    }
}

extension StyleProjectSources {
    /// The web fonts of the style, by the selector that names them.
    public var webFonts: [String: FontFamilyBinding] {
        fontFamilies.filter { fontBindings[$0.key] == nil && $0.value.web != nil }
    }
}

extension StyleProjectDraft {
    /// Sets a selector in a web font. It takes the place of a bound file or another family. Label and generic family
    /// stay as they were.
    public mutating func useWebFont(_ selector: String, _ binding: FontFamilyBinding) throws {
        guard let family = binding.family, let web = binding.web else { throw StyleProjectError.tokenNotFound(selector) }
        // One family has one set of files in a style, so the other selectors that use it follow.
        let others = sources.webFonts.filter { $0.key != selector && $0.value.family == family }.keys.sorted()
        try replaceFonts([selector] + others) { generic, label in
            var result = FontFamilyBinding(family: family, generic: generic, label: label)
            result.web = web
            return result
        }
    }
}
