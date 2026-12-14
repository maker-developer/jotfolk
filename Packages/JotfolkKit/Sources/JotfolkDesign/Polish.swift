import SwiftUI

// The details that make Jotfolk feel made, not assembled: one set of icon sizes, one way of
// moving, type with its own spacing, a press that answers the finger, and cards that sit on
// the page instead of being drawn on it. Screens use these instead of numbers of their own.

extension Theme {
    /// Icon sizes. Glyphfolk icons are drawn on a 24-point grid and read best at these.
    public enum Icon {
        /// Inside small labels and chips.
        public static let xs: CGFloat = 12
        /// Beside secondary text and in compact rows.
        public static let s: CGFloat = 14
        /// Rows, menus and buttons: the usual size.
        public static let m: CGFloat = 18
        /// Toolbars and headers.
        public static let l: CGFloat = 22
        /// Page icons and empty states.
        public static let xl: CGFloat = 28
        /// The drawing over an empty screen ("Nothing due", an empty trash).
        public static let empty: CGFloat = 32
    }

    /// Sizes of icon buttons and round badges, so a button means the same size everywhere.
    public enum Control {
        /// Icon buttons inside dense rows: chevrons, checkboxes, steppers.
        public static let compact: CGFloat = 32
        /// Round badges and send buttons in sheets.
        public static let regular: CGFloat = 36
        /// Glass buttons in bars and large pickers.
        public static let large: CGFloat = 40
        /// The smallest area a finger should have to hit.
        public static let touch: CGFloat = 44
    }

    /// How things move. Every animation in the app is one of these, so it all feels the same.
    public enum Motion {
        /// Taps, toggles, small things appearing: over before the finger lifts.
        public static let quick = Animation.snappy(duration: 0.22, extraBounce: 0)
        /// Content changing, rows coming and going, panels.
        public static let standard = Animation.smooth(duration: 0.32)
        /// Large changes the eye should follow: screens, celebrations.
        public static let gentle = Animation.smooth(duration: 0.48)
        /// A little life, for moments of success.
        public static let lively = Animation.spring(duration: 0.45, bounce: 0.28)
        /// Values that follow something live, such as a voice level.
        public static let follow = Animation.easeOut(duration: 0.12)
        /// Something leaving: quick to start, quicker to finish.
        public static let leave = Animation.easeIn(duration: 0.15)
        /// A mark being drawn, like a check or an underline.
        public static let draw = Animation.easeOut(duration: 0.34)
        /// A slow stroke the eye follows from start to end.
        public static let trace = Animation.smooth(duration: 0.9)
        /// A slow, endless pulse for work in progress.
        public static let breathe = Animation.easeInOut(duration: 0.9)
        /// A ring that spreads out from something just done.
        public static let ripple = Animation.easeOut(duration: 0.55)
        /// A slow ring calling attention to one place, repeated.
        public static let beacon = Animation.easeOut(duration: 1.6)
    }

    /// Shadows for things that sit above the page. Soft and close, like paper on paper;
    /// they disappear in dark mode, where depth comes from color.
    public enum Elevation {
        public static let card = Color.dynamicOpacity(light: 0.05, dark: 0)
        public static let raised = Color.dynamicOpacity(light: 0.09, dark: 0)
    }
}

extension View {
    /// A list whose sections are rounded paper cards on the white page, as in Settings. Rows
    /// set `listRowBackground(Theme.paper)`.
    public func jfCardList() -> some View {
        #if os(iOS)
        listStyle(.insetGrouped)
            .listSectionSpacing(Theme.Space.l)
            .jfGroupedBackground()
        #else
        listStyle(.inset)
            .jfGroupedBackground()
        #endif
    }

    /// Padding for a small tag inside a row: a status, a count.
    public func jfTagPadding() -> some View {
        padding(.horizontal, Theme.Space.s).padding(.vertical, 3)
    }

    /// Padding for a tappable chip or pill.
    public func jfChipPadding() -> some View {
        padding(.horizontal, Theme.Space.row).padding(.vertical, Theme.Space.rowCompact)
    }
}

extension Color {
    /// Black at one opacity in light mode and another in dark mode.
    static func dynamicOpacity(light: Double, dark: Double) -> Color {
        #if canImport(UIKit)
        Color(uiColor: UIColor { traits in
            UIColor.black.withAlphaComponent(traits.userInterfaceStyle == .dark ? dark : light)
        })
        #elseif canImport(AppKit)
        Color(nsColor: NSColor(name: nil) { appearance in
            NSColor.black.withAlphaComponent(appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light)
        })
        #endif
    }
}

// MARK: - Type

/// Jotfolk's text styles: the system font at Dynamic Type sizes, with spacing tuned for each.
/// Large type is set a touch tighter, as in print; small labels a touch looser so they stay
/// legible.
public enum JFTextStyle: Sendable {
    case pageTitle
    case heading1
    case heading2
    case heading3
    case body
    case secondary
    case label
    /// Small capitals over a group of rows ("FAVORITES", "TODAY").
    case sectionLabel

    public var font: Font {
        switch self {
        case .pageTitle: .jfPageTitle
        case .heading1: .jfHeading1
        case .heading2: .jfHeading2
        case .heading3: .jfHeading3
        case .body: .jfBody
        case .secondary: .jfSecondary
        case .label: .jfLabel
        case .sectionLabel: .system(.caption, design: .default, weight: .semibold)
        }
    }

    /// Letter spacing, in points.
    public var tracking: CGFloat {
        switch self {
        case .pageTitle: -0.7
        case .heading1: -0.5
        case .heading2: -0.35
        case .heading3: -0.2
        case .body, .secondary: 0
        case .label: 0.05
        case .sectionLabel: 0.7
        }
    }

    /// Extra space between lines, in points.
    public var lineSpacing: CGFloat {
        switch self {
        case .pageTitle, .heading1: -1
        case .heading2, .heading3: 0
        case .body: 2
        case .secondary: 1
        case .label, .sectionLabel: 0
        }
    }
}

extension View {
    /// Sets a Jotfolk text style: font, letter spacing and line spacing together.
    public func jfText(_ style: JFTextStyle) -> some View {
        font(style.font)
            .tracking(style.tracking)
            .lineSpacing(style.lineSpacing)
            .textCase(style == .sectionLabel ? .uppercase : nil)
    }
}

// MARK: - Press

/// A button that answers the finger: it sinks a little and dims while pressed, and springs
/// back. Used instead of `.plain` everywhere a custom button is drawn.
public struct PressableButtonStyle: ButtonStyle {
    var scale: CGFloat
    var dim: Double

    public init(scale: CGFloat = 0.97, dim: Double = 0.82) {
        self.scale = scale
        self.dim = dim
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? dim : 1)
            .animation(configuration.isPressed ? .snappy(duration: 0.12) : Theme.Motion.quick, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    /// Sinks a little while pressed. The default for custom buttons.
    public static var pressable: PressableButtonStyle { PressableButtonStyle() }
    /// For cards: they sink a little further and stay bright.
    public static var pressableCard: PressableButtonStyle { PressableButtonStyle(scale: 0.96, dim: 0.92) }
    /// For full-width rows, where shrinking would look like a jump: they barely move and dim.
    public static var pressableRow: PressableButtonStyle { PressableButtonStyle(scale: 0.99, dim: 0.6) }
}

// MARK: - Surfaces

extension View {
    /// A card: white (or near-black) on the page, a hairline edge and a soft shadow, so it
    /// sits on the page rather than being outlined on it.
    public func jfCard(radius: CGFloat = Theme.Radius.card, fill: Color = Theme.card) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(fill)
                .shadow(color: Theme.Elevation.card, radius: 1, y: 1)
                .shadow(color: Theme.Elevation.card, radius: 12, y: 4)
        }
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.line.opacity(0.8), lineWidth: 0.75)
        }
    }

    /// A grouped list or form on the app's white, like every other screen (not the system's
    /// gray). Its rows take `Theme.paper` (`.listRowBackground`) so they read on the white.
    public func jfGroupedBackground() -> some View {
        scrollContentBackground(.hidden).background(Theme.page)
    }

    /// A quiet well for grouped controls and secondary panels: tinted, no edge, no shadow.
    public func jfWell(radius: CGFloat = Theme.Radius.control) -> some View {
        background(Theme.paper, in: .rect(cornerRadius: radius, style: .continuous))
    }
}
