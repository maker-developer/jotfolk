import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Jotfolk design tokens. See `docs/BRAND.md`.
public enum Theme {
    // MARK: Color

    /// The background of every screen and sheet: white, the same everywhere.
    public static let page = Color.dynamic(light: 0xFFFFFF, dark: 0x121212)
    /// Rows of grouped lists, panels and highlighted blocks: a neutral gray on the white.
    public static let paper = Color.dynamic(light: 0xF5F5F5, dark: 0x1C1C1C)
    /// Hover and neutral selection.
    public static let well = Color.dynamic(light: 0xEBEBEB, dark: 0x262626)
    /// Cards and fields that sit on paper.
    public static let card = Color.dynamic(light: 0xFFFFFF, dark: 0x1C1C1C)
    /// Hairline separators and borders.
    public static let line = Color.dynamic(light: 0xE5E5E5, dark: 0x2E2E2E)
    /// Primary text.
    public static let ink = Color.dynamic(light: 0x111111, dark: 0xEDEDED)
    /// Secondary body text.
    public static let ink2 = Color.dynamic(light: 0x3A3A3A, dark: 0xCFCFCF)
    /// Muted text and resting icons.
    public static let graphite = Color.dynamic(light: 0x737373, dark: 0x9A9A9A)
    /// Ink blue, the app accent: actions and selection. Fountain-pen blue, a cousin of the
    /// blue dot in the logo.
    public static let accent = Color.dynamic(light: 0x2F5B8C, dark: 0x8FB4E0)
    /// Text and icons drawn on an accent fill: white in light mode, dark ink in dark mode
    /// (white on the light blue of dark mode does not read well).
    public static let onAccent = Color.dynamic(light: 0xFFFFFF, dark: 0x121212)
    /// Overdue: a calm brick red, for dates that have passed. Only for that, so it keeps
    /// its meaning.
    public static let overdue = Color.dynamic(light: 0xB0412E, dark: 0xF0927F)
    /// Text highlight.
    public static let marker = Color.dynamic(light: 0xF6E36B, dark: 0x6B5F1C)

    // MARK: Spacing (4-point grid)

    public enum Space {
        public static let xxs: CGFloat = 2
        public static let xs: CGFloat = 4
        public static let s: CGFloat = 8
        public static let m: CGFloat = 12
        public static let l: CGFloat = 16
        public static let xl: CGFloat = 24
        public static let xxl: CGFloat = 32
        public static let xxxl: CGFloat = 48
        /// Above and below the text of a list row.
        public static let row: CGFloat = 10
        /// Above and below the text of a compact row (menus, tight lists).
        public static let rowCompact: CGFloat = 6
    }

    // MARK: Radius

    public enum Radius {
        /// Bars, highlights and other marks smaller than a word.
        public static let mark: CGFloat = 3
        /// Checkboxes, swatches and other small squares.
        public static let small: CGFloat = 5
        public static let tag: CGFloat = 6
        public static let control: CGFloat = 10
        public static let card: CGFloat = 14
        public static let panel: CGFloat = 22
    }

    // MARK: Layout

    /// Maximum width of the reading column.
    public static let readingWidth: CGFloat = 720
}

/// Soft background colors for tags and status options.
public enum TagColor: String, CaseIterable, Codable, Sendable {
    case sand, sage, sky, lavender, rose, peach, mint, mist

    public var background: Color {
        switch self {
        case .sand: Color.dynamic(light: 0xEDE6D6, dark: 0x3A3427)
        case .sage: Color.dynamic(light: 0xDDEAD8, dark: 0x24342A)
        case .sky: Color.dynamic(light: 0xDCE5F8, dark: 0x1F2B45)
        case .lavender: Color.dynamic(light: 0xE6E1F7, dark: 0x2E2944)
        case .rose: Color.dynamic(light: 0xF6E0E5, dark: 0x432A31)
        case .peach: Color.dynamic(light: 0xF8E4D2, dark: 0x45321F)
        case .mint: Color.dynamic(light: 0xD7EFE8, dark: 0x1E3A33)
        case .mist: Color.dynamic(light: 0xE8E6E1, dark: 0x2C2B28)
        }
    }
}

// MARK: - Typography

extension Font {
    /// Page title (34 pt on iPhone and iPad), scales with Dynamic Type.
    public static let jfPageTitle = Font.system(.largeTitle, design: .default, weight: .bold)
    public static let jfHeading1 = Font.system(.title, design: .default, weight: .bold)
    public static let jfHeading2 = Font.system(.title2, design: .default, weight: .semibold)
    public static let jfHeading3 = Font.system(.title3, design: .default, weight: .semibold)
    public static let jfBody = Font.system(.body)
    public static let jfSecondary = Font.system(.subheadline)
    public static let jfLabel = Font.system(.footnote, design: .default, weight: .medium)
}

// MARK: - Dynamic colors

extension Color {
    /// A color that adapts to light and dark appearance.
    public static func dynamic(light: UInt32, dark: UInt32) -> Color {
        #if canImport(UIKit)
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? platformColor(dark) : platformColor(light)
        })
        #elseif canImport(AppKit)
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? platformColor(dark) : platformColor(light)
        })
        #endif
    }

    #if canImport(UIKit)
    private static func platformColor(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
    #elseif canImport(AppKit)
    private static func platformColor(_ hex: UInt32) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
    #endif
}
