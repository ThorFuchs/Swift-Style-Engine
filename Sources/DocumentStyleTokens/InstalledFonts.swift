// SPDX-License-Identifier: Apache-2.0
// Fonts a style expects on the device: `.installed("Avenir Next")`. The style holds only the name. Whether the
// font is there is answered where the style is used, by its exact family name. A system's own lookup answers
// every name with some font, so nothing here asks for the best match.
import DesignTokensCore
import DocumentStyles
import Foundation

/// A face of a font family that is installed on the device.
public struct InstalledFontFace: Hashable, Sendable {
    public var familyName: String
    public var postScriptName: String
    /// The CSS weight, 1 to 1000.
    public var weight: Int
    public var italic: Bool
    /// The font file, if the system says where it is.
    public var file: URL?

    public init(familyName: String, postScriptName: String, weight: Int, italic: Bool, file: URL? = nil) {
        self.familyName = familyName
        self.postScriptName = postScriptName
        self.weight = weight
        self.italic = italic
        self.file = file
    }
}

/// Why a style can't be used on this device.
public enum InstalledFontError: Error, Equatable, Sendable, CustomStringConvertible, LocalizedError {
    /// Families the style expects and the device doesn't have. No other font takes their place.
    case notInstalled([String])
    /// This device has no way to list its fonts, such as Linux without Fontconfig.
    case lookupUnavailable

    public var description: String {
        switch self {
        case .notInstalled(let names):
            "The style needs \(names.count == 1 ? "a font that isn’t" : "fonts that aren’t") installed on this device: "
                + names.joined(separator: ", ")
        case .lookupUnavailable: "The installed fonts of this device can’t be read."
        }
    }

    public var errorDescription: String? { description }
}

/// The fonts installed on a device, looked up by exact family name.
public struct InstalledFontCatalog: Sendable {
    private let lookup: @Sendable (String) throws -> [InstalledFontFace]
    private let list: @Sendable () throws -> [String]

    /// A fixed list, for tests or for a host that knows its fonts.
    public init(_ faces: [InstalledFontFace]) {
        lookup = { name in faces.filter { $0.familyName == name } }
        list = { Array(Set(faces.map(\.familyName))) }
    }

    init(lookup: @escaping @Sendable (String) throws -> [InstalledFontFace], list: @escaping @Sendable () throws -> [String]) {
        self.lookup = lookup
        self.list = list
    }

    /// The faces of a family, or none if it isn't installed.
    public func faces(of family: String) throws -> [InstalledFontFace] {
        guard FontFamilyBinding.isInstallableName(family) else { return [] }
        return try lookup(family).sorted {
            ($0.weight, $0.italic ? 1 : 0, $0.postScriptName) < ($1.weight, $1.italic ? 1 : 0, $1.postScriptName)
        }
    }

    /// The names a style can use, for a picker. iOS leaves out the fonts a person installed.
    public func families() throws -> [String] {
        try list().filter(FontFamilyBinding.isInstallableName).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

/// A role that is set in an installed font.
public struct InstalledFontUse: Hashable, Sendable {
    public var role: DocumentStyleRole
    public var familyName: String
    public var weight: Int
    public var italic: Bool
}

extension CompiledStyleProject {
    /// The roles set in a font that has to be installed, with the weight and slant they need.
    public var installedFonts: [InstalledFontUse] {
        guard !installedFamilies.isEmpty else { return [] }
        let body = resolved.light.style(for: .body)
        return resolved.light.styles.compactMap { style in
            guard Self.setsText(style.role), let family = (style.font ?? body.font)?.family,
                  installedFamilies.contains(family) else { return nil }
            return InstalledFontUse(role: style.role, familyName: family, weight: Self.weight(of: style),
                                    italic: style.text.slant == .italic)
        }
    }

    /// Looks up every installed font the style uses. Throws ``InstalledFontError/notInstalled(_:)`` with the names of
    /// all missing families. A family without the weight or slant of a role gives a warning.
    @discardableResult
    public func checkInstalledFonts(_ catalog: InstalledFontCatalog = .device) throws -> [StyleDiagnostic] {
        let uses = installedFonts
        var missing: [String] = []
        var cuts: [String: [String]] = [:]
        for (family, uses) in Dictionary(grouping: uses, by: \.familyName) {
            let faces = try catalog.faces(of: family)
            guard !faces.isEmpty else {
                missing.append(family)
                continue
            }
            for use in uses where !faces.contains(where: { $0.weight == use.weight && $0.italic == use.italic }) {
                cuts["\(family) \(use.weight)\(use.italic ? " italic" : "")", default: []].append(use.role.rawValue)
            }
        }
        guard missing.isEmpty else { throw InstalledFontError.notInstalled(missing.sorted()) }
        return cuts.sorted { $0.key < $1.key }.map { face, roles in
            StyleDiagnostic(.warning, "installed-face-missing", subject: face,
                            "the installed family has no such face for \(roles.sorted().joined(separator: ", ")); programs draw a near or slanted one")
        }
    }
}

extension StyleProjectSources {
    /// The families this style expects to be installed, by the names in the file.
    public var installedFamilies: [String] {
        Set(fontFamilies.values.filter { $0.installed == true }.compactMap(\.family)).sorted()
    }
}

extension StyleProjectDraft {
    /// Sets a selector in a font that has to be installed. It takes the place of a bound file or another family.
    public mutating func useInstalledFont(_ selector: String, family name: String) throws {
        try replaceFont(selector) { .installed(name, generic: $0, label: $1) }
    }

    /// Sets a selector in the device's own interface font. It takes the place of a bound file or another family.
    public mutating func useSystemFont(_ selector: String) throws {
        try replaceFont(selector) { .system(generic: $0, label: $1) }
    }

    private mutating func replaceFont(_ selector: String, with font: (GenericFontFamily, String?) -> FontFamilyBinding) throws {
        try replaceFonts([selector], with: font)
    }

    /// Replaces the fonts of several selectors in one step of the undo history.
    mutating func replaceFonts(_ selectors: [String], with font: (GenericFontFamily, String?) -> FontFamilyBinding) throws {
        var values: [String: JSONValue] = [:]
        for selector in selectors {
            let family = sources.fontFamilies[selector]
            guard let generic = sources.fontBindings[selector]?.generic ?? family?.generic else {
                throw StyleProjectError.tokenNotFound(selector)
            }
            values[selector] = try JSONValue(data: JSONEncoder().encode(font(generic, family?.label)))
        }
        try record {
            var families = $0.resources["families"]?.objectValue ?? [:]
            families.merge(values) { $1 }
            try $0.resources.set(["families"][...], to: .object(families))
            if var fonts = $0.resources["fonts"]?.objectValue, selectors.contains(where: { fonts[$0] != nil }) {
                for selector in selectors { fonts[selector] = nil }
                try $0.resources.set(["fonts"][...], to: .object(fonts))
            }
            try $0.styles.set(["format"], to: .string(StyleSheetDocument.extendedFormat))
        }
    }
}
