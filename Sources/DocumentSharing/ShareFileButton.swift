// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import SwiftUI

/// The Share button of a toolbar or a menu, with the same symbol in every app. Without a file it stays in its place
/// and is disabled, so the toolbar doesn't move while a document is being prepared.
///
/// The texts come from the app's own string catalog.
public struct ShareFileButton: View {
    private let title: String
    private let help: String
    private let file: SharedFile?

    /// - Parameter help: What is shared, or why nothing can be shared right now.
    public init(_ title: String, help: String, file: SharedFile?) {
        self.title = title
        self.help = help
        self.file = file
    }

    public var body: some View {
        Group {
            if let file {
                ShareLink(item: file, preview: SharePreview(file.fileName)) { label }
            } else {
                Button {} label: { label }.disabled(true)
            }
        }
        .help(Text(verbatim: help))
    }

    private var label: some View {
        Label { Text(verbatim: title) } icon: { Image(systemName: "square.and.arrow.up") }
    }
}
#endif
