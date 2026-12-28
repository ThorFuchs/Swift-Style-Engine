// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import Foundation
import Testing
import UniformTypeIdentifiers

@testable import DocumentSharing

@Suite("Shared files")
struct SharedFileTests {
    /// What another app would get.
    private func receive(_ file: SharedFile, as type: UTType) async throws -> (name: String?, data: Data) {
        let provider = NSItemProvider()
        provider.register(file)
        let data = try await withCheckedThrowingContinuation { (done: CheckedContinuation<Data, any Error>) in
            _ = provider.loadDataRepresentation(for: type) { data, error in
                if let data { done.resume(returning: data) } else { done.resume(throwing: error ?? CocoaError(.fileReadUnknown)) }
            }
        }
        return (provider.suggestedName, data)
    }

    @Test("A known type goes out as itself, with its bytes", arguments: SharedFile.namedTypes)
    func known(_ type: UTType) async throws {
        let bytes = Data("bytes of \(type.identifier)".utf8)
        let file = SharedFile(fileName: "Report", contentType: type, data: bytes)
        let received = try await receive(file, as: type)
        #expect(received.data == bytes)
    }

    @Test("A type of an app's own goes out as data")
    func own() async throws {
        let type = try #require(UTType(filenameExtension: "styledoc"))
        let file = SharedFile(fileName: "Sheet.styledoc", contentType: type, data: Data([1, 2, 3]))
        #expect(try await receive(file, as: .data).data == Data([1, 2, 3]))
    }

    @Test("The bytes are made only when somebody takes them")
    func lazy() async throws {
        actor Counter { var count = 0; func add() { count += 1 } }
        let counter = Counter()
        let file = SharedFile(fileName: "A.pdf", contentType: .pdf) { await counter.add(); return Data([7]) }
        #expect(await counter.count == 0)
        #expect(try await receive(file, as: .pdf).data == Data([7]))
        #expect(await counter.count == 1)
    }
}
#endif
