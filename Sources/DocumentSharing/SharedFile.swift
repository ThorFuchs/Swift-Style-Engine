// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// A file that an app made, to share, to drag or to paste: its name, its type and a way to get its bytes.
///
/// The bytes are asked for when the receiver takes the file, so an expensive export runs only then. What throws there
/// reaches the receiver as a failed transfer, and the person sees little of it. So make the bytes before you offer the
/// file whenever they can fail for a reason the person should read.
public struct SharedFile: Transferable, Sendable {
    /// With its extension.
    public let fileName: String
    public let contentType: UTType
    let load: @Sendable () async throws -> Data

    public init(fileName: String, contentType: UTType, load: @escaping @Sendable () async throws -> Data) {
        self.fileName = fileName
        self.contentType = contentType
        self.load = load
    }

    public init(fileName: String, contentType: UTType, data: Data) {
        self.init(fileName: fileName, contentType: contentType) { data }
    }

    /// A transfer has to name its types in advance. These go out as what they are, all others as plain data under
    /// their file name.
    static let namedTypes: [UTType] = [.pdf, .png, .jpeg, .svg, .html, .json, .zip, .epub, .plainText]

    private func goes(out type: UTType) -> Bool { contentType == type }
    private var isUnnamed: Bool { !Self.namedTypes.contains(contentType) }

    public static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { (file: SharedFile) in try await file.load() }
            .exportingCondition { $0.goes(out: .pdf) }
            .suggestedFileName { $0.fileName }
        DataRepresentation(exportedContentType: .png) { (file: SharedFile) in try await file.load() }
            .exportingCondition { $0.goes(out: .png) }
            .suggestedFileName { $0.fileName }
        DataRepresentation(exportedContentType: .jpeg) { (file: SharedFile) in try await file.load() }
            .exportingCondition { $0.goes(out: .jpeg) }
            .suggestedFileName { $0.fileName }
        DataRepresentation(exportedContentType: .svg) { (file: SharedFile) in try await file.load() }
            .exportingCondition { $0.goes(out: .svg) }
            .suggestedFileName { $0.fileName }
        DataRepresentation(exportedContentType: .html) { (file: SharedFile) in try await file.load() }
            .exportingCondition { $0.goes(out: .html) }
            .suggestedFileName { $0.fileName }
        DataRepresentation(exportedContentType: .json) { (file: SharedFile) in try await file.load() }
            .exportingCondition { $0.goes(out: .json) }
            .suggestedFileName { $0.fileName }
        DataRepresentation(exportedContentType: .zip) { (file: SharedFile) in try await file.load() }
            .exportingCondition { $0.goes(out: .zip) }
            .suggestedFileName { $0.fileName }
        DataRepresentation(exportedContentType: .epub) { (file: SharedFile) in try await file.load() }
            .exportingCondition { $0.goes(out: .epub) }
            .suggestedFileName { $0.fileName }
        DataRepresentation(exportedContentType: .plainText) { (file: SharedFile) in try await file.load() }
            .exportingCondition { $0.goes(out: .plainText) }
            .suggestedFileName { $0.fileName }
        DataRepresentation(exportedContentType: .data) { (file: SharedFile) in try await file.load() }
            .exportingCondition { $0.isUnnamed }
            .suggestedFileName { $0.fileName }
    }
}
#endif
