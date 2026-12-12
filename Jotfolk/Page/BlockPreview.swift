import SwiftUI
import JotfolkData
import JotfolkDesign

/// Read-only rendering of a block. Replaced by the editable block view in the next part.
struct BlockPreview: View {
    @Bindable var block: Block

    var body: some View {
        Group {
            switch block.type {
            case .heading1:
                Text(block.plainText).font(.jfHeading1).padding(.top, Theme.Space.l)
            case .heading2:
                Text(block.plainText).font(.jfHeading2).padding(.top, Theme.Space.m)
            case .heading3:
                Text(block.plainText).font(.jfHeading3).padding(.top, Theme.Space.s)
            case .bulleted, .numbered:
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Text("•").foregroundStyle(Theme.graphite)
                    Text(block.plainText)
                }
            case .todo:
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Button {
                        block.isChecked.toggle()
                        block.updatedAt = .now
                    } label: {
                        Checkbox(isChecked: block.isChecked)
                    }
                    .buttonStyle(.plain)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                    Text(block.plainText)
                        .strikethrough(block.isChecked, color: Theme.graphite)
                        .foregroundStyle(block.isChecked ? Theme.graphite : Theme.ink)
                }
            case .quote:
                Text(block.plainText)
                    .foregroundStyle(Theme.ink2)
                    .padding(.leading, Theme.Space.m)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Theme.ink).frame(width: 2)
                    }
            case .callout:
                HStack(alignment: .top, spacing: Theme.Space.s) {
                    GlyphIcon(.brain, size: 18).foregroundStyle(Theme.accent)
                    Text(block.plainText)
                }
                .padding(Theme.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
            case .code:
                Text(block.plainText)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(Theme.ink2)
                    .padding(Theme.Space.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.control))
            case .divider:
                Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, Theme.Space.s)
            default:
                Text(block.plainText)
            }
        }
        .font(.jfBody)
        .foregroundStyle(Theme.ink)
        .padding(.leading, CGFloat(block.indent) * 24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The to-do checkbox: a rounded square, filled in blue with a check when done.
struct Checkbox: View {
    let isChecked: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5)
                .fill(isChecked ? Theme.accent : .clear)
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(isChecked ? Theme.accent : Theme.graphite, lineWidth: 1.5)
            if isChecked {
                GlyphIcon(.check, size: 13)
                    .foregroundStyle(.white)
            }
        }
        .frame(width: 18, height: 18)
        .accessibilityElement()
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isChecked ? Text("Done") : Text("Not done"))
    }
}
