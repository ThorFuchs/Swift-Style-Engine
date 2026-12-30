// SPDX-License-Identifier: Apache-2.0
// Loads the web fonts of a style from Google Fonts, without an API key. Call it only when a person asked: Google sees
// the network address.
import DocumentStyles
import DocumentStyleTokens
import FontLibrary
import Foundation
import ResourceDelivery

/// Why a web font could not be loaded. The style and earlier files stay as they were.
public enum WebFontLoadError: Error, Equatable, Sendable, LocalizedError {
    /// The binding doesn't name a web font.
    case notAWebFont
    /// Google Fonts has no family with this name.
    case familyNotFound(String)
    /// The family isn't in Google's public font repository with an open license.
    case noOpenLicense(String)
    /// Google now has other files than the style names. ``WebFontLoader/load(_:cuts:acceptingChanges:)`` can take them.
    case changed(String)
    /// The answer isn't in the form this version reads.
    case unexpectedAnswer
    /// A file is not a font, or belongs to another family.
    case invalidFont(String)
    case tooLarge(String)
    case offline
    case server(status: Int)
    case storage(String)

    public var errorDescription: String? {
        switch self {
        case .notAWebFont: "This isn’t a web font."
        case .familyNotFound(let name): "Google Fonts has no font named “\(name)”. Check the address, including capital letters."
        case .noOpenLicense(let name): "No open license was found for “\(name)”, so it wasn’t loaded."
        case .changed(let name): "Google Fonts now has another version of “\(name)” than this style uses. Nothing was changed."
        case .unexpectedAnswer: "Google Fonts answered in a form this app can’t read. Nothing was loaded."
        case .invalidFont(let name): "A file for “\(name)” isn’t a font of that family. Nothing was loaded."
        case .tooLarge(let name): "A file for “\(name)” is too large. Nothing was loaded."
        case .offline: "Google Fonts can’t be reached. Check the connection and try again."
        case .server(let status): "Google Fonts answered with error \(status). Try again later."
        case .storage(let detail): "The font could not be saved: \(detail)"
        }
    }
}

/// Loads web fonts into a ``ResourceStore`` and finds them there again.
///
/// ```swift
/// let loader = WebFontLoader(store: ResourceStore(root: folder))
/// let font = try await loader.load(.web("https://fonts.google.com/specimen/Literata"))   // only after a click
/// try draft.useWebFont("font.body", font)
/// let export = try StyleExporter.export(style, as: .word, webFonts: loader.catalog)
/// ```
///
/// Before a file is kept, the family needs an open license in Google's font repository, the file has to come from
/// `fonts.gstatic.com`, and it has to be a font with the same family name inside. Redirects aren't followed.
public struct WebFontLoader: Sendable {
    public let store: ResourceStore
    /// The loaded files. Each is checked against its digest before it is first used.
    public let catalog: WebFontCatalog
    private let request: Request

    /// Returns at most the given number of bytes, or throws a `ResourceSourceError`.
    typealias Request = @Sendable (URL, Int) async throws -> Data

    public init(store: ResourceStore) {
        self.init(store: store) { url, maximum in
            // Google answers a browser with pieces of a font and everything else with the whole file. The name is
            // fixed, so that the system doesn't send the app's own.
            try await BoundedTransfer.data(from: url, maximum: maximum, path: url.lastPathComponent, timeout: 30,
                                           userAgent: "Swift-Style-Engine")
        }
    }

    init(store: ResourceStore, request: @escaping Request) {
        self.store = store
        self.request = request
        let files = CheckedFiles(store: store)
        catalog = WebFontCatalog { files.url(sha256: $0) }
    }

    /// Loads a web font and returns the binding with its files, for `StyleProjectDraft.useWebFont(_:_:)`.
    ///
    /// Files that are here already aren't requested again. A binding that names files gets exactly those, or
    /// ``WebFontLoadError/changed(_:)``.
    ///
    /// - Parameters:
    ///   - cuts: The weights and slants to load. Those that the family doesn't have are left out.
    ///   - acceptingChanges: Take Google's current files in place of the ones that the binding names.
    public func load(_ binding: FontFamilyBinding, cuts: Set<WebFontCut> = WebFontCut.standard,
                     acceptingChanges: Bool = false) async throws -> FontFamilyBinding {
        // Reading the name again keeps a hand-made binding from reaching the request.
        guard let web = binding.web, web.provider == WebFontBinding.googleFonts, let family = binding.family,
              let address = try? WebFontAddress(GoogleStylesheet.url(family: family, cuts: []).absoluteString),
              address.family == family, let slug = GoogleFontsPolicy.familySlug(family)
        else { throw WebFontLoadError.notAWebFont }
        let known = Dictionary(web.faces.map { ($0.cut, $0) }) { first, _ in first }
        let wanted = cuts.union(known.keys)
        guard !wanted.isEmpty, wanted.allSatisfy({ (1...1000).contains($0.weight) }) else { throw WebFontLoadError.notAWebFont }
        if !acceptingChanges, wanted == Set(known.keys), web.faces.allSatisfy({ catalog.file(sha256: $0.sha256) != nil }) {
            return binding
        }

        let license = try await license(of: family)
        let sources = try await sources(of: family, cuts: wanted)
        if !acceptingChanges, !Set(known.keys).isSubset(of: sources.map(\.cut)) { throw WebFontLoadError.changed(family) }

        var faces: [WebFontFace] = []
        var contents: [String: Data] = [:]
        var files: [ResourceFile] = []
        func add(_ path: String, _ data: Data, role: String) -> String {
            let digest = SHA256Digest.hex(of: data)
            contents[digest] = data
            files.append(ResourceFile(path: path, sha256: digest, bytes: data.count, role: role))
            return digest
        }
        for source in sources {
            try Task.checkCancellation()
            let data = try await self.data(from: source.url, maximum: GoogleFontsPolicy.maximumFontBytes, family: family)
            guard let names = FontFileNames(data), !names.isVariable,
                  names.family.caseInsensitiveCompare(family) == .orderedSame,
                  names.postScriptName.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }),
                  !files.contains(where: { $0.path == "\(names.postScriptName).ttf" })
            else { throw WebFontLoadError.invalidFont(family) }
            #if canImport(CoreText)
            guard FontFileReader.coreText(data)?.count == 1 else { throw WebFontLoadError.invalidFont(family) }
            #endif
            let digest = add("\(names.postScriptName).ttf", data, role: "font")
            if !acceptingChanges, let expected = known[source.cut], expected.sha256 != digest {
                throw WebFontLoadError.changed(family)
            }
            faces.append(WebFontFace(weight: source.cut.weight, italic: source.cut.italic,
                                     postScriptName: names.postScriptName, sha256: digest))
        }
        _ = add("LICENSE.txt", license.text, role: "notice")

        let pack = ResourcePack(id: slug, title: family, version: sources[0].version, license: license.name, files: files)
        do {
            try await store.install(pack, provider: WebFontBinding.googleFonts, from: Contents(files: contents))
        } catch let error as CancellationError {
            throw error
        } catch {
            throw WebFontLoadError.storage(error.localizedDescription)
        }
        var loaded = binding
        loaded.web = WebFontBinding(version: pack.version, license: pack.license, faces: faces)
        return loaded
    }

    /// Deletes every loaded version of a family. Styles keep naming it, and it can be loaded again.
    public func remove(family: String) async throws {
        let slug = GoogleFontsPolicy.familySlug(family)
        for installed in store.installedPacks() where installed.provider == WebFontBinding.googleFonts && installed.pack.id == slug {
            try await store.remove(installed)
        }
    }

    // MARK: Requests

    /// The files of the wanted cuts. Google leaves out those that the family doesn't have, and says status 400 if it has
    /// none of them or doesn't know the family.
    private func sources(of family: String, cuts: Set<WebFontCut>) async throws -> [GoogleStylesheet.Face] {
        let data: Data
        do {
            data = try await self.data(from: GoogleStylesheet.url(family: family, cuts: cuts),
                                       maximum: GoogleStylesheet.maximumBytes, family: family)
        } catch WebFontLoadError.server(status: 400) {
            throw WebFontLoadError.familyNotFound(family)
        }
        guard let faces = GoogleStylesheet.faces(in: data, family: family, cuts: cuts) else {
            throw WebFontLoadError.unexpectedAnswer
        }
        return faces
    }

    private func license(of family: String) async throws -> (name: String, text: Data) {
        for (url, name) in GoogleFontsPolicy.licenseCandidates(family: family) {
            let text: Data
            do {
                text = try await data(from: url, maximum: GoogleFontsPolicy.maximumLicenseBytes, family: family)
            } catch WebFontLoadError.server(status: 404) {
                continue
            }
            guard GoogleFontsPolicy.verifiesLicense(text, label: name) else { break }
            return (name, text)
        }
        throw WebFontLoadError.noOpenLicense(family)
    }

    private func data(from url: URL, maximum: Int, family: String) async throws -> Data {
        do {
            return try await request(url, maximum)
        } catch let error as ResourceSourceError {
            throw switch error {
            case .notFound: WebFontLoadError.server(status: 404)
            case .status(let status, _): WebFontLoadError.server(status: status)
            case .tooLarge: WebFontLoadError.tooLarge(family)
            case .unreachable: WebFontLoadError.offline
            case .insecureAddress: WebFontLoadError.unexpectedAnswer
            }
        }
    }

    /// Hands the store what was already downloaded and checked.
    private struct Contents: ResourceSource {
        let files: [String: Data]

        func data(for file: ResourceFile) async throws -> Data {
            guard let data = files[file.sha256] else { throw ResourceSourceError.notFound(file.path) }
            return data
        }
    }
}

/// Remembers which files were checked, so that a preview doesn't read every font after each edit.
private final class CheckedFiles: @unchecked Sendable {
    private let store: ResourceStore
    private let lock = NSLock()
    private var checked: [String: URL] = [:]

    init(store: ResourceStore) { self.store = store }

    func url(sha256: String) -> URL? {
        if let url = lock.withLock({ checked[sha256] }), FileManager.default.fileExists(atPath: url.path) { return url }
        let found = store.file(sha256: sha256).map { $0.pack.url(of: $0.file) }
        lock.withLock { checked[sha256] = found }
        return found
    }
}
