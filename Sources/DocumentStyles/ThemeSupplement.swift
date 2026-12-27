// SPDX-License-Identifier: Apache-2.0
import Foundation

/// What an output needs beside a ``ResolvedTheme``: patterns and font files, as finished texts and named files.
///
/// A resolved theme holds one color for a patterned surface and only the names of its fonts. A producer that knows
/// more, such as `CompiledStyleProject` in `DocumentStyleTokens`, writes the rest here. A document writer puts the
/// texts and files in place and needs to know neither paint nor tokens.
///
/// The theme stays the base. A text comes after the one that a projector wrote for the same theme:
///
/// ```swift
/// try supplement.validate(for: theme)
/// let css = CSSThemeProjector.epubStylesheet(for: theme)
///     + (supplement.text(for: .book) { "fonts/\($0.name)" } ?? "")
/// ```
public struct ThemeSupplement: Equatable, Sendable {
    /// Where a text belongs. More places can be added without changing existing code, so this isn't an enum.
    public struct Output: RawRepresentable, Hashable, Sendable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        /// CSS after ``CSSThemeProjector/stylesheet(for:mode:scope:)`` in the same mode.
        public static func page(_ mode: ThemeMode) -> Output { Output(rawValue: mode == .light ? "css.light" : "css.dark") }
        /// CSS after ``CSSThemeProjector/epubStylesheet(for:scope:)``, for both modes.
        public static let book = Output(rawValue: "css.book")
        /// A Typst module with the function `supplement`, used after the module of ``TypstThemeProjector``; see
        /// ``ThemeSupplement/typstImportLines(path:mode:)``.
        public static let typst = Output(rawValue: "typst")
    }

    /// A file that belongs to the outputs, such as a font.
    public struct File: Equatable, Sendable {
        /// A plain file name: ASCII letters, digits, `.`, `-` and `_`.
        public let name: String
        /// The media type, such as `font/otf`.
        public let mediaType: String
        public let data: Data
        /// Lower-case hex SHA-256 of `data`.
        public let sha256: String

        public init(name: String, mediaType: String, data: Data) throws {
            guard Self.isPlain(name) else { throw ThemeSupplementError.invalidFileName(name) }
            self.name = name
            self.mediaType = mediaType
            self.data = data
            sha256 = SHA256Digest.hex(of: data)
        }

        /// What stands for the file's address in a CSS text, in quotes, until ``ThemeSupplement/text(for:url:)``
        /// replaces it.
        public var reference: String { ThemeSupplement.referencePrefix + sha256 }

        private static func isPlain(_ name: String) -> Bool {
            !name.isEmpty && name.utf8.count <= 200 && !name.hasPrefix(".") && name.unicodeScalars.allSatisfy {
                ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || "._-".unicodeScalars.contains($0)
            }
        }
    }

    /// The ``ResolvedTheme/styleIdentity`` of the theme that this belongs to.
    public let styleIdentity: String
    /// The texts with ``File/reference`` in place of addresses. Use ``text(for:url:)`` to write them.
    public let texts: [Output: String]
    /// The files. A page or book links or embeds those its text names; a Typst compiler gets all of them as fonts,
    /// because Typst can't load a font from its source.
    public let files: [File]
    /// What a target shows differently although the style asks for it, such as a pattern in Word.
    public let losses: [ThemePropertyLoss]
    /// A digest of the texts and files. Two styles can share a `styleIdentity` and differ only here, for example in the
    /// color of a pattern, so a cache of outputs needs both values in its key.
    public let digest: String

    static let referencePrefix = "swift-styles-file:"

    public init(theme: ResolvedTheme, texts: [Output: String] = [:], files: [File] = [], losses: [ThemePropertyLoss] = []) throws {
        var names = Set<String>()
        // Some file systems and archive programs ignore case.
        for file in files where !names.insert(file.name.lowercased()).inserted {
            throw ThemeSupplementError.duplicateFileName(file.name)
        }
        let known = Set(files.map(\.sha256))
        for text in texts.values {
            for part in text.components(separatedBy: Self.referencePrefix).dropFirst() where !known.contains(String(part.prefix(64))) {
                throw ThemeSupplementError.missingFile(String(part.prefix(64)))
            }
        }
        styleIdentity = theme.styleIdentity
        self.texts = texts
        self.files = files
        self.losses = losses
        var lines = ["theme-supplement/1", styleIdentity]
        lines += texts.sorted { $0.key.rawValue < $1.key.rawValue }
            .map { "text \($0.key.rawValue) \(SHA256Digest.hex(of: Data($0.value.utf8)))" }
        lines += files.sorted { $0.name < $1.name }.map { "file \($0.name) \($0.mediaType) \($0.sha256)" }
        digest = SHA256Digest.hex(of: Data(lines.joined(separator: "\n").utf8))
    }

    /// Whether the outputs of the theme need nothing more.
    public var isEmpty: Bool { texts.isEmpty && files.isEmpty }

    /// Throws ``ThemeSupplementError/themeMismatch(expected:found:)`` unless this was written for `theme`, including the
    /// changes a document made to it.
    public func validate(for theme: ResolvedTheme) throws {
        guard theme.styleIdentity == styleIdentity else {
            throw ThemeSupplementError.themeMismatch(expected: styleIdentity, found: theme.styleIdentity)
        }
    }

    /// The finished text for a place, or `nil` if it needs none.
    ///
    /// - Parameter url: The address of a file as the text's reader finds it: a relative path, or a `data:` URL.
    public func text(for output: Output, url: (File) -> String) -> String? {
        guard var text = texts[output] else { return nil }
        for file in files where text.contains(file.reference) {
            text = text.replacingOccurrences(of: "\"\(file.reference)\"", with: CSSThemeProjector.string(url(file)))
        }
        return text
    }

    /// The files that the text for a place names, in the order of `files`.
    public func files(for output: Output) -> [File] {
        guard let text = texts[output] else { return [] }
        return files.filter { text.contains($0.reference) }
    }

    /// The losses of one target. Books count as ``ThemeTarget/css``.
    public func losses(in target: ThemeTarget) -> [ThemePropertyLoss] { losses.filter { $0.target == target } }

    /// The lines that use the Typst text as a module at `path`. They follow those of
    /// ``TypstThemeProjector/importLines(path:mode:)``.
    public static func typstImportLines(path: String = "supplement.typ", mode: ThemeMode = .light) -> String {
        let show = mode == .light ? "#show: supplement" : "#show: supplement.with(mode: \"dark\")"
        return "#import \"\(path)\": supplement\n\(show)\n"
    }
}

public enum ThemeSupplementError: Error, Equatable, Sendable, LocalizedError {
    case invalidFileName(String)
    case duplicateFileName(String)
    /// A text names a file, by its SHA-256, that isn't there.
    case missingFile(String)
    /// The supplement was written for another theme, or for the same one with other changes.
    case themeMismatch(expected: String, found: String)

    public var errorDescription: String? {
        switch self {
        case .invalidFileName(let name): "“\(name)” can't be used as a file name."
        case .duplicateFileName(let name): "Two files are called “\(name)”."
        case .missingFile(let digest): "The file \(digest.prefix(12)) is named but missing."
        case .themeMismatch: "The patterns and fonts belong to another style than the theme."
        }
    }
}
