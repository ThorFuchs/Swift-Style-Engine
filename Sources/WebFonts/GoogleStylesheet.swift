// SPDX-License-Identifier: Apache-2.0
import DocumentStyleTokens
import FontLibrary
import Foundation

/// The CSS that Google Fonts answers with. Only the form that names one whole TrueType file per cut is read.
struct GoogleStylesheet {
    struct Face: Equatable {
        var cut: WebFontCut
        var url: URL
        var version: String
    }

    static let maximumBytes = 256 * 1024

    /// The request for these cuts of a family. It is built here from the name alone.
    static func url(family: String, cuts: Set<WebFontCut>) -> URL {
        let axes = cuts.sorted().map { "\($0.italic ? 1 : 0),\($0.weight)" }.joined(separator: ";")
        return URL(string: "https://fonts.googleapis.com/css2?family=\(family.replacingOccurrences(of: " ", with: "+")):ital,wght@\(axes)")!
    }

    /// The files of those `cuts` that the family has, or `nil` if the answer has any other form. Google sends browsers pieces by script, which
    /// would leave a document without letters.
    static func faces(in data: Data, family: String, cuts: Set<WebFontCut>) -> [Face]? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let blocks = text.components(separatedBy: "@font-face").dropFirst()
        var faces: [Face] = []
        for block in blocks {
            guard let start = block.firstIndex(of: "{"), let end = block.firstIndex(of: "}"), start < end else { return nil }
            var values: [String: String] = [:]
            for line in block[block.index(after: start)..<end].split(separator: ";") {
                guard let colon = line.firstIndex(of: ":") else {
                    if line.allSatisfy(\.isWhitespace) { continue }
                    return nil
                }
                let key = line[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)
                values[key] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard values["unicode-range"] == nil,
                  values["font-family"]?.trimmingCharacters(in: CharacterSet(charactersIn: "'\"")) == family,
                  let style = values["font-style"], ["normal", "italic"].contains(style),
                  let weight = values["font-weight"].flatMap({ Int($0) }),
                  let source = values["src"], source.hasPrefix("url(https://"), source.hasSuffix(") format('truetype')"),
                  let url = GoogleFontsPolicy.fontURL(String(source.dropFirst(4).dropLast(") format('truetype')".count))),
                  // /s/literata/v40/….ttf
                  case let path = url.path.split(separator: "/"), path.count == 4, path[2].first == "v",
                  path[2].dropFirst().allSatisfy(\.isNumber)
            else { return nil }
            faces.append(Face(cut: WebFontCut(weight: weight, italic: style == "italic"), url: url, version: String(path[2])))
        }
        let found = Set(faces.map(\.cut))
        guard !faces.isEmpty, found.isSubset(of: cuts), found.count == faces.count, Set(faces.map(\.version)).count == 1
        else { return nil }
        return faces.sorted { $0.cut < $1.cut }
    }
}
