// SPDX-License-Identifier: Apache-2.0
#if canImport(SwiftUI)
import SwiftUI

/// Fonts of an app's own surface by what the text is. The fonts are the system's, so they follow its text size on
/// iPhone and iPad. A document's fonts come from its style, not from here.
public enum TextRole {
    /// The heading of a page inside a window, only where it differs from the window's title.
    public static let pageTitle: Font = .title2.weight(.semibold)
    /// The heading of a sheet.
    public static let sheetTitle: Font = .title3.weight(.semibold)
    /// The title of a card or a section.
    public static let cardTitle: Font = .headline
    /// Summaries and descriptions.
    public static let detail: Font = .callout
    /// Dates, counts and sizes.
    public static let metadata: Font = .subheadline
    /// Badges and footnotes. Never in a tertiary color, which is too faint at this size.
    public static let annotation: Font = .caption
}
#endif
