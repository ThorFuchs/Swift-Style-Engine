// SPDX-License-Identifier: Apache-2.0
// The loader against recorded answers and small made-up fonts. No network: a request that a test doesn't expect fails.
import DocumentStyles
import DocumentStyleTokens
import Foundation
import ResourceDelivery
import Testing
@testable import WebFonts

/// The smallest file with the tables and names that the check reads. It draws nothing.
func fakeFont(family: String, postScript: String, typographic: String? = nil, salt: String = "", variable: Bool = false) -> Data {
    func u16(_ value: Int) -> [UInt8] { [UInt8(value >> 8 & 255), UInt8(value & 255)] }
    func u32(_ value: Int) -> [UInt8] { u16(value >> 16) + u16(value & 0xFFFF) }
    var records: [UInt8] = [], strings: [UInt8] = []
    let names = [(1, family), (6, postScript)] + (typographic.map { [(16, $0)] } ?? [])
    for (id, text) in names {
        let encoded = text.utf16.flatMap { u16(Int($0)) }
        records += [3, 1, 0x409, id, encoded.count, strings.count].flatMap(u16)
        strings += encoded
    }
    let name = u16(0) + u16(names.count) + u16(6 + records.count) + records + strings
    var tables: [(String, [UInt8])] = ["OS/2", "cmap", "glyf", "head", "hhea", "hmtx", "maxp"].map { ($0, Array("x\(salt)".utf8)) }
    if variable { tables.append(("fvar", [0])) }
    tables.append(("name", name))
    var directory: [UInt8] = u32(0x0001_0000) + u16(tables.count) + [0, 0, 0, 0, 0, 0], body: [UInt8] = []
    for (tag, bytes) in tables {
        directory += Array(tag.utf8) + u32(0) + u32(12 + 16 * tables.count + body.count) + u32(bytes.count)
        body += bytes
    }
    return Data(directory + body)
}

/// Google Fonts with one family.
private final class FakeGoogle: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [URL] = []
    var requests: [URL] { lock.withLock { asked } }

    var family = "Literata"
    var version = "v40"
    var cuts: Set<WebFontCut> = WebFontCut.standard
    var salt = ""
    var licenseText: String? = "This Font Software is licensed under the SIL Open Font License, Version 1.1. " + String(repeating: "Text. ", count: 20)
    /// Changes the finished answer to an address.
    var change: (URL, Data) throws -> Data = { $1 }

    func name(_ cut: WebFontCut) -> String { "\(family.filter { $0 != " " })-\(cut.weight)\(cut.italic ? "Italic" : "")" }

    func answer(_ url: URL, _ maximum: Int) throws -> Data {
        lock.withLock { asked.append(url) }
        let data = try change(url, plain(url))
        guard data.count <= maximum else { throw ResourceSourceError.tooLarge("") }
        return data
    }

    private func plain(_ url: URL) throws -> Data {
        switch url.host {
        case "raw.githubusercontent.com":
            guard url.path == "/google/fonts/main/ofl/\(family.lowercased().filter { $0 != " " })/OFL.txt", let licenseText else {
                throw ResourceSourceError.notFound("")
            }
            return Data(licenseText.utf8)
        case "fonts.googleapis.com":
            let query = url.query ?? ""
            let parts = query.components(separatedBy: ":ital,wght@")
            #expect(url.path == "/css2" && parts.count == 2)
            let wanted = parts[1].split(separator: ";").map { pair in
                let values = pair.split(separator: ",").compactMap { Int($0) }
                return WebFontCut(weight: values[1], italic: values[0] == 1)
            }
            // Google leaves out the cuts that don't exist, and refuses a request without any.
            let found = wanted.filter(cuts.contains)
            guard parts[0] == "family=\(family.replacingOccurrences(of: " ", with: "+"))", !found.isEmpty else {
                throw ResourceSourceError.status(400, "")
            }
            return Data(found.map(rule).joined().utf8)
        case "fonts.gstatic.com":
            let file = url.deletingPathExtension().lastPathComponent
            let cut = try #require(cuts.first { name($0) == file })
            return fakeFont(family: cut.weight == 400 || cut.weight == 700 ? family : "\(family) \(cut.weight)",
                            postScript: name(cut), typographic: family, salt: salt)
        default:
            Issue.record("unexpected request: \(url)")
            throw ResourceSourceError.unreachable("")
        }
    }

    func rule(_ cut: WebFontCut) -> String {
        """
        @font-face {
          font-family: '\(family)';
          font-style: \(cut.italic ? "italic" : "normal");
          font-weight: \(cut.weight);
          src: url(https://fonts.gstatic.com/s/\(family.lowercased().filter { $0 != " " })/\(version)/\(name(cut)).ttf) format('truetype');
        }

        """
    }
}

private struct Bench {
    let google = FakeGoogle()
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("web-fonts-\(UUID().uuidString)")
    var store: ResourceStore { ResourceStore(root: root) }
    var loader: WebFontLoader { WebFontLoader(store: store) { [google] in try google.answer($0, $1) } }
    func clean() { try? FileManager.default.removeItem(at: root) }

    /// Whatever fails, nothing may stay behind.
    func expectNothing(_ error: WebFontLoadError, _ binding: FontFamilyBinding, sourceLocation: SourceLocation = #_sourceLocation) async {
        await #expect(throws: error, sourceLocation: sourceLocation) { try await loader.load(binding) }
        #expect(store.installedPacks().isEmpty, sourceLocation: sourceLocation)
    }
}

private func literata() throws -> FontFamilyBinding { try .web("https://fonts.google.com/specimen/Literata", generic: .serif) }

// The made-up fonts have no outlines, and Core Text refuses them. On Apple platforms the client in Clients/19-WebFonts
// loads real ones.
#if !canImport(CoreText)
@Test func aLoadedFontIsKeptWithItsLicenseAndFoundOffline() async throws {
    let bench = Bench()
    defer { bench.clean() }
    let loaded = try await bench.loader.load(literata())
    let web = try #require(loaded.web)
    #expect(web.faces.map(\.cut) == WebFontCut.standard.sorted() && web.version == "v40" && loaded.generic == .serif)
    #expect(web.license == "SIL Open Font License 1.1")
    let pack = try #require(bench.store.installedPacks().first)
    #expect(pack.pack.files.filter { $0.role == "notice" }.count == 1 && bench.store.check(pack).isEmpty)
    let count = bench.google.requests.count
    #expect(count == 6)  // license, style sheet, four files

    // A new start of the app asks for nothing.
    let again = bench.loader
    for face in web.faces { #expect(again.catalog.file(sha256: face.sha256) != nil) }
    #expect(try await again.load(loaded) == loaded && bench.google.requests.count == count)

    // Another weight keeps the files that are known.
    bench.google.cuts.insert(WebFontCut(weight: 600))
    let more = try await again.load(loaded, cuts: [WebFontCut(weight: 600)])
    #expect(more.web?.faces.count == 5 && web.faces.allSatisfy { more.web?.faces.contains($0) == true })

    try await again.remove(family: "Literata")
    #expect(bench.store.installedPacks().isEmpty && again.catalog.file(sha256: web.faces[0].sha256) == nil)
}

@Test func cutsThatDontExistAreLeftOut() async throws {
    let bench = Bench()
    defer { bench.clean() }
    bench.google.family = "M PLUS 1p"
    bench.google.cuts = [WebFontCut(weight: 400), WebFontCut(weight: 700)]
    let loaded = try await bench.loader.load(.web("https://fonts.google.com/specimen/M+PLUS+1p"))
    #expect(loaded.web?.faces.map(\.weight) == [400, 700])
}

@Test func otherFilesThanTheStyleNamesAreNotTakenSilently() async throws {
    let bench = Bench()
    defer { bench.clean() }
    let loaded = try await bench.loader.load(literata())
    try await bench.loader.remove(family: "Literata")
    bench.google.salt = "new"
    bench.google.version = "v41"
    await bench.expectNothing(.changed("Literata"), loaded)
    let updated = try await bench.loader.load(loaded, acceptingChanges: true)
    #expect(updated.web?.version == "v41" && updated.web?.faces[0].sha256 != loaded.web?.faces[0].sha256)
}

@Test func aDamagedFileIsLoadedAgain() async throws {
    let bench = Bench()
    defer { bench.clean() }
    let loaded = try await bench.loader.load(literata())
    let digest = try #require(loaded.web?.faces.first?.sha256)
    let file = try #require(bench.loader.catalog.file(sha256: digest))
    try Data("other".utf8).write(to: file)
    #expect(bench.loader.catalog.file(sha256: digest) == nil)
    #expect(try await bench.loader.load(loaded) == loaded)
    #expect(bench.loader.catalog.file(sha256: digest) != nil)
}
#endif

@Test func anUnknownFamilyIsNamed() async throws {
    let bench = Bench()
    defer { bench.clean() }
    bench.google.family = "Inter"
    bench.google.cuts = []
    await bench.expectNothing(.familyNotFound("Inter"), try .web("https://fonts.google.com/specimen/Inter"))
}

@Test func withoutAnOpenLicenseNoFontIsRequested() async throws {
    for text in [nil, "All rights reserved. " + String(repeating: "Text. ", count: 40)] {
        let bench = Bench()
        defer { bench.clean() }
        bench.google.licenseText = text
        await bench.expectNothing(.noOpenLicense("Literata"), try literata())
        #expect(bench.google.requests.allSatisfy { $0.host == "raw.githubusercontent.com" })
    }
}

@Test func filesFromAnotherPlaceAreNeverRequested() async throws {
    for (from, to) in [("fonts.gstatic.com", "example.com"), ("https://", "http://"), ("/s/literata", "/l/literata"),
                       (".ttf", ".woff2"), ("fonts.gstatic.com", "fonts.gstatic.com@example.com"), ("/v40/", "/v40/../../")] {
        let bench = Bench()
        defer { bench.clean() }
        bench.google.change = { url, data in
            url.host == "fonts.googleapis.com" ? Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: from, with: to).utf8) : data
        }
        await bench.expectNothing(.unexpectedAnswer, try literata())
        #expect(!bench.google.requests.contains { !["raw.githubusercontent.com", "fonts.googleapis.com"].contains($0.host) })
    }
}

@Test func piecesOfAFontAreRefused() async throws {
    let bench = Bench()
    defer { bench.clean() }
    bench.google.change = { url, data in
        url.host == "fonts.googleapis.com"
            ? Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "font-weight", with: "unicode-range: U+0370-03FF; font-weight").utf8) : data
    }
    await bench.expectNothing(.unexpectedAnswer, try literata())
}

@Test func aFileOfAnotherFamilyOrNoFontIsRefused() async throws {
    let wrong = [
        Data(), Data("<html>".utf8), fakeFont(family: "Other", postScript: "Literata-400"),
        fakeFont(family: "Literata", postScript: "../Literata"), fakeFont(family: "Literata", postScript: "Literata-400", variable: true),
        fakeFont(family: "Literata", postScript: "Literata-400").dropLast(),
    ]
    for file in wrong {
        let bench = Bench()
        defer { bench.clean() }
        bench.google.change = { url, data in url.host == "fonts.gstatic.com" ? file : data }
        await bench.expectNothing(.invalidFont("Literata"), try literata())
    }
}

@Test func aFileThatIsTooLargeAndAServerThatFailsAreTold() async throws {
    let bench = Bench()
    defer { bench.clean() }
    bench.google.change = { url, data in url.host == "fonts.gstatic.com" ? Data(count: 21 * 1024 * 1024) : data }
    await bench.expectNothing(.tooLarge("Literata"), try literata())
    bench.google.change = { _, _ in throw ResourceSourceError.unreachable("") }
    await bench.expectNothing(.offline, try literata())
    bench.google.change = { _, _ in throw ResourceSourceError.status(503, "") }
    await bench.expectNothing(.server(status: 503), try literata())
    // A redirect ends as its status.
    bench.google.change = { _, _ in throw ResourceSourceError.status(302, "") }
    await bench.expectNothing(.server(status: 302), try literata())
}

@Test func aBindingMadeByHandDoesntReachARequest() async throws {
    let bench = Bench()
    defer { bench.clean() }
    var plain = try literata()
    plain.web = nil
    var other = try literata()
    other.web?.provider = "example.com"
    var name = try literata()
    name.family = "A&family=B"
    for binding in [plain, other, name] { await bench.expectNothing(.notAWebFont, binding) }
    #expect(bench.google.requests.isEmpty)
}

@Test func theNamesInAFontAreRead() throws {
    let names = try #require(FontFileNames(fakeFont(family: "Literata SemiBold", postScript: "Literata-SemiBold", typographic: "Literata")))
    #expect(names.family == "Literata" && names.postScriptName == "Literata-SemiBold" && !names.isVariable)
    let whole = fakeFont(family: "Literata", postScript: "Literata-Regular")
    for length in 0..<whole.count { #expect(FontFileNames(whole.prefix(length)) == nil) }
}
