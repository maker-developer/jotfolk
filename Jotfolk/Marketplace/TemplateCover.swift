import SwiftUI
import JotfolkCore
import JotfolkDesign

/// A product cover: the template's name set large over its colour, and its first page shown
/// on a tablet, drawn from the template itself (so every cover is true to what you get).
struct TemplateCover: View {
    let item: MarketplaceItem
    var showsTitle = true
    var badge: Bool = true

    @Environment(MarketplaceStore.self) private var store

    var body: some View {
        let palette = MarketplacePalette.named(item.palette)
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let tabletHeight = h * (showsTitle ? 0.6 : 0.82)
            ZStack(alignment: .top) {
                LinearGradient(colors: [palette.background, palette.background.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                Circle()
                    .fill(palette.deep.opacity(0.08))
                    .frame(width: w * 0.8, height: w * 0.8)
                    .position(x: w * 0.92, y: h * 0.05)
                if showsTitle {
                    Text(item.name.value())
                        .font(.system(size: min(18, w * 0.07), weight: .heavy, design: .rounded))
                        .foregroundStyle(palette.deep)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .frame(width: w * 0.68, height: h * 0.3)
                        .position(x: w / 2, y: h * 0.18)
                }
                TabletFrame(size: CGSize(width: w * 0.7, height: tabletHeight)) {
                    MiniPage(template: item.pageTemplate())
                        .fixedSize(horizontal: false, vertical: true)
                }
                .rotationEffect(.degrees(-3))
                .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
                .position(x: w / 2, y: showsTitle ? h * 0.36 + tabletHeight / 2 : h / 2 + h * 0.06)
            }
            .frame(width: w, height: h)
        }
        .overlay(alignment: .bottomLeading) {
            if badge, item.isNew {
                Text("New")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.92), in: .capsule)
                    .overlay(Capsule().strokeBorder(Theme.line))
                    .padding(10)
            }
        }
        .overlay(alignment: .topTrailing) {
            if badge {
                Button { withAnimation(Theme.Motion.quick) { store.toggleSaved(item) } } label: {
                    GlyphIcon(.heart, size: Theme.Icon.s)
                        .foregroundStyle(store.isSaved(item) ? Color.white : Theme.ink)
                        .frame(width: 30, height: 30)
                        .background(store.isSaved(item) ? Color(red: 0.86, green: 0.3, blue: 0.38) : .white.opacity(0.92), in: .circle)
                        .overlay(Circle().strokeBorder(Theme.line.opacity(store.isSaved(item) ? 0 : 1)))
                        .contentShape(.circle)
                }
                .buttonStyle(.pressable)
                .sensoryFeedback(.selection, trigger: store.isSaved(item))
                .accessibilityLabel(store.isSaved(item) ? Text("Remove from Saved") : Text("Save"))
                .padding(8)
            }
        }
        .clipShape(.rect(cornerRadius: Theme.Radius.card))
    }
}

/// A dark tablet bezel around a white page.
struct TabletFrame<Content: View>: View {
    let size: CGSize
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(width: max(size.width - 12, 1), height: max(size.height - 12, 1), alignment: .top)
            .background(Color.white)
            .clipShape(.rect(cornerRadius: Theme.Radius.tag))
            .padding(6)
            .background(Color(white: 0.12), in: .rect(cornerRadius: Theme.Radius.control))
            .frame(width: size.width, height: size.height)
    }
}

/// A template's page drawn small: real headings and labels, lines for the text to come,
/// boxes for to-dos and a grid for tables.
struct MiniPage: View {
    let template: PageTemplate
    var scale: CGFloat = 1
    var maxBlocks = 14

    private let ink = Color(white: 0.15)
    private let soft = Color(white: 0.82)

    var body: some View {
        VStack(alignment: .leading, spacing: 3 * scale) {
            if !template.name.isEmpty {
                Text(template.name)
                    .font(.system(size: 8 * scale, weight: .bold))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .padding(.bottom, 1 * scale)
            }
            ForEach(Array(template.blocks.prefix(maxBlocks).enumerated()), id: \.offset) { _, block in
                row(block)
                    .padding(.leading, CGFloat(block.indent) * 6 * scale)
            }
        }
        .padding(8 * scale)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.colorScheme, .light)
    }

    @ViewBuilder
    private func row(_ block: TemplateBlock) -> some View {
        switch block.type {
        case .heading1, .heading2, .heading3:
            Text(block.text.isEmpty ? " " : block.text)
                .font(.system(size: (block.type == .heading3 ? 5.5 : 6.5) * scale, weight: .semibold))
                .foregroundStyle(ink)
                .lineLimit(1)
                .padding(.top, 2 * scale)
        case .todo:
            HStack(spacing: 3 * scale) {
                RoundedRectangle(cornerRadius: 1).strokeBorder(Color(white: 0.55), lineWidth: 0.6).frame(width: 5 * scale, height: 5 * scale)
                line(block.text)
            }
        case .bulleted, .numbered, .toggle:
            HStack(spacing: 3 * scale) {
                Circle().fill(Color(white: 0.55)).frame(width: 2.5 * scale, height: 2.5 * scale)
                line(block.text)
            }
        case .callout:
            line(block.text)
                .padding(3 * scale)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(white: 0.95), in: .rect(cornerRadius: 2))
        case .quote:
            HStack(spacing: 3 * scale) {
                Rectangle().fill(Color(white: 0.4)).frame(width: 1)
                line(block.text)
            }
        case .table:
            if let table = block.table {
                MiniTable(table: table, scale: scale)
            }
        case .equation:
            MathView(block.text, size: 6 * scale, color: ink)
        case .divider:
            Rectangle().fill(soft).frame(height: 0.6)
        default:
            line(block.text)
        }
    }

    @ViewBuilder
    private func line(_ text: String) -> some View {
        if text.isEmpty {
            Capsule().fill(soft).frame(width: 60 * scale, height: 2.2 * scale).frame(height: 5 * scale)
        } else {
            Text(text)
                .font(.system(size: 5 * scale))
                .foregroundStyle(Color(white: 0.35))
                .lineLimit(1)
        }
    }
}

private struct MiniTable: View {
    let table: TableContent
    let scale: CGFloat

    var body: some View {
        let rows = Array(table.rows.prefix(5))
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                HStack(spacing: 0) {
                    ForEach(Array(row.prefix(5).enumerated()), id: \.offset) { _, cell in
                        Text(cell)
                            .font(.system(size: 4.2 * scale, weight: r == 0 ? .semibold : .regular))
                            .foregroundStyle(Color(white: r == 0 ? 0.2 : 0.4))
                            .lineLimit(1)
                            .padding(.horizontal, 2 * scale)
                            .frame(maxWidth: .infinity, minHeight: 7 * scale, alignment: .leading)
                            .background(r == 0 ? Color(white: 0.94) : .clear)
                            .overlay(Rectangle().strokeBorder(Color(white: 0.85), lineWidth: 0.4))
                    }
                }
            }
        }
    }
}
