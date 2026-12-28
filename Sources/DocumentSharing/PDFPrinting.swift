// SPDX-License-Identifier: Apache-2.0
#if canImport(PDFKit) && (os(macOS) || os(iOS))
import PDFKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Why nothing was printed. The app says it in its own words.
public enum PDFPrintingFailure: Error, Equatable, Sendable {
    /// The data isn't a PDF, is locked or has no pages.
    case unreadable
    /// The system can't print here.
    case unavailable
}

/// Prints a finished PDF with the system's panel.
@MainActor
public enum PDFPrinting {
    /// Whether this device can print at all. A Mac can always show the panel.
    public static var isAvailable: Bool {
        #if os(macOS)
        true
        #else
        UIPrintInteractionController.isPrintingAvailable
        #endif
    }

    /// Checks what `run` would print.
    static func document(_ pdf: Data) throws(PDFPrintingFailure) -> PDFDocument {
        guard let document = PDFDocument(data: pdf), !document.isLocked, document.pageCount > 0 else {
            throw .unreadable
        }
        return document
    }

    #if os(macOS)
    /// Shows the print panel as a sheet of `window`, or on its own without one.
    ///
    /// Pass the window the document is in. The key window may be another one by the time the PDF is ready.
    ///
    /// - Parameter jobName: The name of the document, also proposed for “Save as PDF”.
    /// - Returns: Whether it was printed. `false` after Cancel.
    @discardableResult
    public static func run(_ pdf: Data, jobName: String, in window: NSWindow?) async throws -> Bool {
        let operation = try Self.operation(for: pdf, jobName: jobName)
        guard let window else { return operation.run() }
        return await withCheckedContinuation { continuation in
            // AppKit doesn't keep the delegate, so it holds itself until it is called.
            let completion = Unmanaged.passRetained(PrintCompletion(continuation))
            operation.runModal(
                for: window, delegate: completion.takeUnretainedValue(),
                didRun: #selector(PrintCompletion.printOperationDidRun(_:success:contextInfo:)),
                contextInfo: completion.toOpaque())
        }
    }

    static func operation(for pdf: Data, jobName: String) throws(PDFPrintingFailure) -> NSPrintOperation {
        // A copy, so the choices of one document don't change the app's defaults.
        let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
        info.jobDisposition = .spool
        guard
            let operation = try document(pdf).printOperation(
                for: info, scalingMode: .pageScaleDownToFit, autoRotate: true)
        else { throw .unavailable }
        operation.jobTitle = jobName
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        return operation
    }
    #else
    /// Shows the print sheet.
    ///
    /// - Parameter jobName: The name of the document.
    /// - Returns: Whether it was printed. `false` after Cancel.
    @discardableResult
    public static func run(_ pdf: Data, jobName: String) async throws -> Bool {
        _ = try document(pdf)
        guard isAvailable, UIPrintInteractionController.canPrint(pdf) else { throw PDFPrintingFailure.unavailable }
        let info = UIPrintInfo.printInfo()
        info.outputType = .general
        info.jobName = jobName
        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printingItem = pdf
        return try await withCheckedThrowingContinuation { continuation in
            controller.present(animated: true) { _, completed, error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: completed) }
            }
        }
    }
    #endif
}

#if os(macOS)
/// AppKit may call this on its print thread, so it isn't bound to the main actor.
private final class PrintCompletion: NSObject, Sendable {
    private let continuation: CheckedContinuation<Bool, Never>

    init(_ continuation: CheckedContinuation<Bool, Never>) { self.continuation = continuation }

    @objc func printOperationDidRun(
        _ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?
    ) {
        continuation.resume(returning: success)
        if let contextInfo { Unmanaged<PrintCompletion>.fromOpaque(contextInfo).release() }
    }
}
#endif
#endif
