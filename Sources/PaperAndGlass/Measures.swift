// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Distances, in points. Use the names, not the numbers.
public enum Spacing {
    /// Between a title and the line below it.
    public static let hairline: CGFloat = 2
    /// Inside a chip, and between lines of small text.
    public static let xxs: CGFloat = 4
    /// Between a symbol and its text.
    public static let xs: CGFloat = 6
    /// Between the parts of a card or a row.
    public static let s: CGFloat = 8
    /// Inside a card, and around a sheet of paper.
    public static let m: CGFloat = 12
    /// Between cards, and at the edges of a page.
    public static let l: CGFloat = 16
    /// Inside a sheet or a dialog.
    public static let xl: CGFloat = 20
    /// Between the sections of a page.
    public static let xxl: CGFloat = 24
}

/// Corners of content. Windows, bars, sheets and controls get theirs from the system.
public enum Radius {
    /// A highlighted row.
    public static let row: CGFloat = 6
    /// A picture or a field on a sheet.
    public static let inset: CGFloat = 8
    /// A card.
    public static let card: CGFloat = 10
    /// A sheet that fills a column, and a panel that floats over it.
    public static let sheet: CGFloat = 16
}
