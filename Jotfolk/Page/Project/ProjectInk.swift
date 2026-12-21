import SwiftUI
import JotfolkCore
import JotfolkData
import JotfolkDesign

// The look of code projects: each file's Apple symbol in its language's soft color, the
// language bar, and a page's mark wherever lists show it.

extension EnvironmentValues {
    /// True inside a code file's editor: its code block shows line numbers and no card.
    @Entry var isCodeFile = false
}

extension FileType {
    /// The language's soft color, a little stronger in dark mode so it reads on dark paper.
    var color: Color { Color(fileTint: tint) }
}

extension Color {
    init(fileTint hex: UInt32) {
        self = Color.dynamic(light: hex, dark: Self.lifted(hex))
    }

    /// The same hue, lighter, for dark backgrounds.
    private static func lifted(_ hex: UInt32) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let value = Double((hex >> shift) & 0xFF)
            return UInt32(min(255, value + (255 - value) * 0.28))
        }
        return (channel(16) << 16) | (channel(8) << 8) | channel(0)
    }
}

extension ProjectKind {
    /// An outline Apple symbol for the kind.
    var symbol: String {
        switch self {
        case .swiftUIApp: "swift"
        case .swiftPackage: "shippingbox"
        case .web: "globe"
        case .python: "terminal"
        case .node: "curlybraces"
        case .generic: "folder"
        }
    }
}

/// A file's Apple symbol, outlined, in its language's color.
struct FileSymbol: View {
    let type: FileType?
    var isFolder = false
    var size: CGFloat = 16

    var body: some View {
        Image(systemName: isFolder ? "folder" : (type?.symbol ?? "doc.text"))
            .font(.system(size: size, weight: .regular))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(isFolder ? Theme.graphite : (type?.color ?? Theme.graphite))
            .frame(width: size + 6, height: size + 4)
            .accessibilityHidden(true)
    }
}

/// A page's mark in lists: the face of its format (`FormatFace`) until it's given an icon of its
/// own, or, for a file left with the default icon, the
/// file's symbol, so ContentView.swift shows the Swift bird.
struct PageGlyph: View {
    let page: Page
    var size: CGFloat = 20
    var weight: CGFloat = GlyphStroke.weight

    var body: some View {
        if let type = page.fileType, page.icon == nil || page.icon == Glyph.fileText.rawValue {
            // A file's kind, drawn in the page's ink like every other mark.
            if let glyph = Glyph(chatSymbol: type.symbol) {
                GlyphIcon(glyph, size: size, weight: weight)
            } else {
                Image(systemName: type.symbol)
                    .font(.system(size: size * 0.86, weight: .regular))
                    .frame(width: size, height: size)
                    .accessibilityHidden(true)
            }
        } else if let format = page.format {
            FormatFace(format: format, size: size)
        } else {
            PageIconView(page.icon, size: size, weight: weight)
        }
    }
}

/// A file's name with its extension set back in gray: ContentView .swift.
struct FileNameText: View {
    let name: String
    var type: FileType?

    var body: some View {
        if let type, !type.fileExtension.isEmpty, name.count > type.fileExtension.count + 1 {
            Text(verbatim: type.baseName).foregroundStyle(Theme.ink)
                + Text(verbatim: "." + type.fileExtension).foregroundStyle(Theme.graphite)
        } else {
            Text(verbatim: name).foregroundStyle(Theme.ink)
        }
    }
}

/// The share of each language in a project, as one fine bar of watercolor: the colors bleed in
/// from the left when it appears, one after another.
struct LanguageBar: View {
    let languages: [ProjectSummary.Language]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn: CGFloat = 0

    var body: some View {
        let total = max(1, languages.reduce(0) { $0 + $1.lines })
        GeometryReader { proxy in
            let gap: CGFloat = languages.count > 1 ? 2 : 0
            let usable = proxy.size.width - gap * CGFloat(max(0, languages.count - 1))
            HStack(spacing: gap) {
                ForEach(languages) { language in
                    let color = Color(fileTint: language.tint)
                    // Paint pools a little at the bottom, as watercolor does.
                    Rectangle()
                        .fill(LinearGradient(colors: [color.opacity(0.78), color], startPoint: .top, endPoint: .bottom))
                        .frame(width: max(3, usable * CGFloat(language.lines) / CGFloat(total)))
                }
            }
            .frame(width: proxy.size.width, alignment: .leading)
            .mask(alignment: .leading) {
                Rectangle().frame(width: proxy.size.width * drawn)
            }
        }
        .clipShape(.capsule)
        .background(Theme.line.opacity(0.5), in: .capsule)
        .onAppear {
            guard drawn == 0 else { return }
            if reduceMotion {
                drawn = 1
            } else {
                withAnimation(.easeOut(duration: 0.9).delay(0.15)) { drawn = 1 }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Text(languages.map { "\($0.label) \(Int((Double($0.lines) / Double(total) * 100).rounded())) %" }.joined(separator: ", ")))
    }
}
