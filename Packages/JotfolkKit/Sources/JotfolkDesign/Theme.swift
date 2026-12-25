import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Jotfolk design tokens. See `docs/BRAND.md`.
public enum Theme {
    // MARK: Color

    /// The background of every screen and sheet: a near white, the same everywhere.
    public static let page = Color.dynamic(light: 0xFCFCFC, dark: 0x121212)
    /// Rows of grouped lists, panels and highlighted blocks: a neutral gray on the page.
    public static let paper = Color.dynamic(light: 0xF4F4F4, dark: 0x1C1C1C)
    /// Hover and neutral selection.
    public static let well = Color.dynamic(light: 0xEAEAEA, dark: 0x262626)
    /// Cards and fields that sit on paper: white.
    public static let card = Color.dynamic(light: 0xFFFFFF, dark: 0x1C1C1C)
    /// The one chosen among several, raised over its well.
    public static let chosen = Color.dynamic(light: 0xFFFFFF, dark: 0x45474D)
    /// Hairline separators and borders.
    public static let line = Color.dynamic(light: 0xE4E6EB, dark: 0x2E2F33)
    /// Primary text: a cool near black.
    public static let ink = Color.dynamic(light: 0x111217, dark: 0xE4E6EB)
    /// Secondary body text.
    public static let ink2 = Color.dynamic(light: 0x3A3B40, dark: 0xCFD1D6)
    /// Muted text and resting icons: a cool gray.
    public static let graphite = Color.dynamic(light: 0x676A71, dark: 0xB0B3B8)
    /// The app accent, a clear social blue: actions, switches and selection.
    public static let accent = Color.dynamic(light: 0x2962CD, dark: 0x3D82F0)
    /// The accent's light tint: the person's own words in the chat, and strong selection.
    public static let accentTint = Color.dynamic(light: 0xC0DAFD, dark: 0x24406B)
    /// The accent's palest wash: the current row in a list, and soft notices.
    public static let accentWash = Color.dynamic(light: 0xEDF4FE, dark: 0x18253A)
    /// Text and icons drawn on an accent fill: white, in both modes.
    public static let onAccent = Color.dynamic(light: 0xFFFFFF, dark: 0xFFFFFF)
    /// Overdue and destructive: a calm crimson. Only for dates that have passed and for
    /// what can't be undone, so it keeps its meaning.
    public static let overdue = Color.dynamic(light: 0xB93A45, dark: 0xF0858F)
    /// Text highlight.
    public static let marker = Color.dynamic(light: 0xF8E7A2, dark: 0x5C5222)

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
        /// Between what's on a screen and its sides, the same on all of them: where the system puts
        /// the bar's own buttons, so everything starts on one line.
        public static let edge: CGFloat = 16
        /// Above and below the text of a list row.
        public static let row: CGFloat = 10
        /// Above and below the text of a compact row (menus, tight lists).
        public static let rowCompact: CGFloat = 6
    }

    // MARK: Radius

    /// Five corners, each the next one's curve seen from inside: what sits 10 points in from a
    /// panel is a card, 16 in from it (or 6 in from a card) a control. Never another number.
    public enum Radius {
        /// Bars, highlights and other marks smaller than a word.
        public static let mark: CGFloat = 3
        /// Checkboxes, tags, swatches and other small squares.
        public static let small: CGFloat = 6
        /// Fields, chips that aren't capsules, pictures in a row.
        public static let control: CGFloat = 10
        /// What sits on a panel or a page: a block, a miniature, a menu's row.
        public static let card: CGFloat = 16
        /// Widgets, floating menus, glass panels.
        public static let panel: CGFloat = 26

        /// The corner of something this far inside another, so both curves run together.
        public static func inside(_ outer: CGFloat, by distance: CGFloat) -> CGFloat { max(mark, outer - distance) }
    }

    // MARK: Type that doesn't grow

    /// Letters and symbols inside something of a fixed size (a cell, a badge, a key). All other
    /// text is one of `JFTextStyle`'s, which grow with the person's own setting.
    public enum Size {
        public static let micro: CGFloat = 10
        public static let note: CGFloat = 12
        public static let label: CGFloat = 14
        public static let control: CGFloat = 16
        public static let title: CGFloat = 18
        public static let figure: CGFloat = 32
        public static let hero: CGFloat = 64
    }

    // MARK: Layout

    /// Maximum width of the reading column.
    public static let readingWidth: CGFloat = 720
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
