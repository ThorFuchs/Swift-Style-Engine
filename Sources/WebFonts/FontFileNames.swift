// SPDX-License-Identifier: Apache-2.0
import Foundation

/// The names in a font file, read without the system so that every platform checks the same.
struct FontFileNames: Equatable {
    var family: String
    var postScriptName: String
    var isVariable: Bool

    /// `nil` if the bytes are not one complete TrueType or OpenType font with names.
    init?(_ data: Data) {
        let bytes = [UInt8](data)
        func u16(_ at: Int) -> Int? { at >= 0 && at + 2 <= bytes.count ? Int(bytes[at]) << 8 | Int(bytes[at + 1]) : nil }
        func u32(_ at: Int) -> Int? {
            guard let high = u16(at), let low = u16(at + 2) else { return nil }
            return high << 16 | low
        }
        guard let kind = u32(0), kind == 0x0001_0000 || kind == 0x4F54_544F, let count = u16(4), count > 0 else { return nil }
        var tables: [String: Range<Int>] = [:]
        for index in 0..<count {
            let entry = 12 + 16 * index
            guard let offset = u32(entry + 8), let length = u32(entry + 12), offset + length <= bytes.count,
                  let tag = String(bytes: bytes[entry..<entry + 4], encoding: .ascii), tables[tag] == nil
            else { return nil }
            tables[tag] = offset..<(offset + length)
        }
        guard ["cmap", "head", "hhea", "hmtx", "maxp", "name", "OS/2"].allSatisfy({ tables[$0]?.isEmpty == false }),
              tables["glyf"] != nil || tables["CFF "] != nil || tables["CFF2"] != nil || tables["CBDT"] != nil,
              let name = tables["name"], let records = u16(name.lowerBound + 2), let strings = u16(name.lowerBound + 4)
        else { return nil }

        var names: [Int: String] = [:]
        for index in 0..<records {
            let record = name.lowerBound + 6 + 12 * index
            // Windows, Unicode, US English: every font of Google has these.
            guard record + 12 <= name.upperBound else { return nil }
            guard u16(record) == 3, [1, 10].contains(u16(record + 2)), u16(record + 4) == 0x409,
                  let id = u16(record + 6), let length = u16(record + 8), let offset = u16(record + 10) else { continue }
            let start = name.lowerBound + strings + offset
            guard start + length <= name.upperBound else { return nil }
            names[id] = String(bytes: bytes[start..<start + length], encoding: .utf16BigEndian)
        }
        // Name 16 is the whole family; name 1 of a semibold cut is “Literata SemiBold”.
        guard let family = names[16] ?? names[1], !family.isEmpty, let postScriptName = names[6], !postScriptName.isEmpty
        else { return nil }
        self.family = family
        self.postScriptName = postScriptName
        isVariable = tables["fvar"] != nil
    }
}
