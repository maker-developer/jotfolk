import SwiftUI
import PhotosUI
import JotfolkData
import JotfolkDesign

/// The app's own covers: soft gradients in the colors of paper, ink and the accent.
enum CoverPreset: String, CaseIterable, Identifiable {
    case paper, dawn, sky, marker, sage, dusk, ink

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .paper: "Paper"
        case .dawn: "Dawn"
        case .sky: "Sky"
        case .marker: "Highlighter"
        case .sage: "Sage"
        case .dusk: "Dusk"
        case .ink: "Ink"
        }
    }

    var gradient: LinearGradient {
        let colors: [Color] = switch self {
        case .paper: [Theme.paper, Theme.well]
        case .dawn: [Color(red: 0.98, green: 0.86, blue: 0.78), Color(red: 0.93, green: 0.78, blue: 0.86)]
        case .sky: [Color(red: 0.80, green: 0.86, blue: 1.0), Color(red: 0.62, green: 0.68, blue: 1.0)]
        case .marker: [Color(red: 0.99, green: 0.95, blue: 0.70), Color(red: 0.96, green: 0.86, blue: 0.48)]
        case .sage: [Color(red: 0.84, green: 0.90, blue: 0.83), Color(red: 0.66, green: 0.77, blue: 0.68)]
        case .dusk: [Color(red: 0.36, green: 0.38, blue: 0.62), Color(red: 0.70, green: 0.52, blue: 0.68)]
        case .ink: [Color(red: 0.16, green: 0.16, blue: 0.15), Color(red: 0.30, green: 0.29, blue: 0.27)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// The same gradient in CSS, for the page published to the web and its PDF (light colors).
    var css: String {
        let stops: (String, String) = switch self {
        case .paper: ("#F4F4F4", "#EAEAEA")
        case .dawn: ("#FADBC7", "#EDC7DB")
        case .sky: ("#CCDBFF", "#9EADFF")
        case .marker: ("#FCF2B3", "#F5DB7A")
        case .sage: ("#D6E6D4", "#A8C4AD")
        case .dusk: ("#5C619E", "#B385AD")
        case .ink: ("#292926", "#4D4A45")
        }
        return "linear-gradient(135deg, \(stops.0), \(stops.1))"
    }
}

/// The picture across the top of a page. Tap it to change or remove it.
struct PageCover: View {
    let page: Page
    let asset: Asset
    /// Room added on top, for a cover that runs up under the status bar and the bar.
    var extraHeight: CGFloat = 0
    @Binding var isPickingPhoto: Bool
    let onPreset: (CoverPreset) -> Void
    let onRemove: () -> Void

    @State private var image: Image?

    static let height: CGFloat = 190

    var body: some View {
        Menu {
            CoverMenuItems(isPickingPhoto: $isPickingPhoto, onPreset: onPreset)
            Divider()
            Button(role: .destructive, action: onRemove) {
                Label("Remove Cover", glyph: .trash)
            }
        } label: {
            // The picture fills a frame of the page's width: laid over it, so a wide photo never
            // widens the page under it.
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: Self.height + extraHeight)
                .overlay { artwork }
                .clipped()
                // Pulled down past the top, the picture stretches to fill the gap instead of
                // leaving the page's paper above it.
                .visualEffect { content, proxy in
                    let pull = max(0, proxy.frame(in: .scrollView).minY)
                    let height = max(proxy.size.height, 1)
                    return content
                        .scaleEffect((height + pull) / height, anchor: .bottom)
                }
                .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(Text("Change Cover"))
        .task(id: asset.uuid) {
            image = PageRepository.coverPreset(of: asset) == nil ? await ImageData.decode(asset.data) : nil
        }
    }

    @ViewBuilder
    private var artwork: some View {
        if let name = PageRepository.coverPreset(of: asset), let preset = CoverPreset(rawValue: name) {
            Rectangle().fill(preset.gradient)
        } else if let image {
            image
                .resizable()
                .scaledToFill()
        } else {
            Rectangle().fill(Theme.paper)
        }
    }
}

/// The choices for a cover: a photo, or one of the app's own.
struct CoverMenuItems: View {
    @Binding var isPickingPhoto: Bool
    let onPreset: (CoverPreset) -> Void

    var body: some View {
        Button { isPickingPhoto = true } label: { Label("Choose Photo…", glyph: .images) }
        Menu {
            ForEach(CoverPreset.allCases) { preset in
                Button { onPreset(preset) } label: { Text(preset.title) }
            }
        } label: {
            Label("Colors", glyph: .layout)
        }
    }
}
