// SPDX-License-Identifier: Apache-2.0
#if os(macOS)
import AppKit
import PDFKit
import Testing

@testable import DocumentSharing

@Suite("Printing")
@MainActor
struct PDFPrintingTests {
    private func pdf() throws -> Data {
        let document = PDFDocument()
        document.insert(PDFPage(), at: 0)
        return try #require(document.dataRepresentation())
    }

    @Test("What isn't a PDF is refused instead of printing nothing")
    func unreadable() {
        #expect(throws: PDFPrintingFailure.unreadable) { try PDFPrinting.document(Data("no pdf".utf8)) }
        #expect(throws: PDFPrintingFailure.unreadable) { try PDFPrinting.document(Data()) }
    }

    @Test("The job carries the document's name and asks first")
    func operation() throws {
        let operation = try PDFPrinting.operation(for: pdf(), jobName: "Report")
        #expect(operation.jobTitle == "Report")
        #expect(operation.showsPrintPanel)
        #expect(operation.printInfo !== NSPrintInfo.shared)
    }
}
#endif
