// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import Foundation
import Testing

private func theme(_ index: Int = 0) throws -> ResolvedTheme { try ResolvedTheme(BuiltinThemes.all[index]) }

@Test func aSupplementBelongsToOneTheme() throws {
    let supplement = try ThemeSupplement(theme: theme(0))
    #expect(supplement.isEmpty)
    try supplement.validate(for: theme(0))
    #expect(throws: ThemeSupplementError.themeMismatch(
        expected: try theme(0).styleIdentity, found: try theme(1).styleIdentity)) {
        try supplement.validate(for: theme(1))
    }
}

@Test func theDigestCoversTextsAndFiles() throws {
    let file = try ThemeSupplement.File(name: "a.otf", mediaType: "font/otf", data: Data("a".utf8))
    #expect(file.sha256 == "ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb")
    let renamed = try ThemeSupplement.File(name: "b.otf", mediaType: "font/otf", data: Data("a".utf8))
    let digests = try [
        ThemeSupplement(theme: theme()),
        ThemeSupplement(theme: theme(1)),
        ThemeSupplement(theme: theme(), texts: [.typst: "a"]),
        ThemeSupplement(theme: theme(), texts: [.book: "a"]),
        ThemeSupplement(theme: theme(), texts: [.typst: "b"]),
        ThemeSupplement(theme: theme(), files: [file]),
        ThemeSupplement(theme: theme(), files: [renamed]),
    ].map(\.digest)
    #expect(Set(digests).count == digests.count)
}

@Test func unsafeAndMissingFilesAreRefused() throws {
    for name in ["", ".otf", "../a.otf", "a/b.otf", "a b.otf", "ä.otf", "a\".otf"] {
        #expect(throws: ThemeSupplementError.invalidFileName(name)) {
            try ThemeSupplement.File(name: name, mediaType: "font/otf", data: Data())
        }
    }
    let a = try ThemeSupplement.File(name: "a.otf", mediaType: "font/otf", data: Data("a".utf8))
    let b = try ThemeSupplement.File(name: "A.otf", mediaType: "font/otf", data: Data("b".utf8))
    #expect(throws: ThemeSupplementError.duplicateFileName("A.otf")) { try ThemeSupplement(theme: theme(), files: [a, b]) }
    #expect(throws: ThemeSupplementError.missingFile(b.sha256)) {
        try ThemeSupplement(theme: theme(), texts: [.book: "src: url(\"\(b.reference)\")"], files: [a])
    }
}

@Test func anAddressCantLeaveItsString() throws {
    let file = try ThemeSupplement.File(name: "a.otf", mediaType: "font/otf", data: Data("a".utf8))
    let supplement = try ThemeSupplement(theme: theme(), texts: [.book: "src: url(\"\(file.reference)\");"], files: [file])
    #expect(supplement.text(for: .book) { "fonts/\($0.name)" } == "src: url('fonts/a.otf');")
    let hostile = try #require(supplement.text(for: .book) { _ in "x'); } </style>" })
    #expect(!hostile.contains("x')") && !hostile.contains("</style>"))
    #expect(supplement.text(for: .typst) { $0.name } == nil)
}
