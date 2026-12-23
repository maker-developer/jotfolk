import JotfolkCore
import JotfolkDesign
import MapKit
import SwiftUI

/// Places in the thread: where they are on a map, and a line each with how far it is. A tap gives
/// the way there; held, the rest: call, its web, its address.
struct PlacesCard: View {
    let group: PlaceGroup
    @State private var showsAll = false
    @Environment(\.openURL) private var openURL

    private static let few = 3
    private var shown: [FoundPlace] { showsAll ? group.places : Array(group.places.prefix(Self.few)) }

    var body: some View {
        MadeWell {
            Map(initialPosition: .automatic, interactionModes: []) {
                ForEach(shown) { place in
                    Marker(place.name, monogram: Text(verbatim: String(number(place))), coordinate: place.coordinate).tint(Theme.accent)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .frame(height: 176)
            .padding(.top, -5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            // A new map when there's more to fit in it.
            .id(shown.count)
            ForEach(shown) { place in
                Button { directions(place) } label: { row(place) }
                    .buttonStyle(.pressableRow)
                    .accessibilityHint(Text("Directions"))
                    .contextMenu { actions(place) }
            }
            if group.places.count > Self.few, !showsAll {
                Button { withAnimation(Theme.Motion.standard) { showsAll = true } } label: {
                    Text("\(group.places.count - Self.few) more").font(.jfSecondary).foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.leading, 53).contentShape(.rect)
                }
                .buttonStyle(.pressableRow)
            }
        }
    }

    private func number(_ place: FoundPlace) -> Int { (group.places.firstIndex(of: place) ?? 0) + 1 }

    private func row(_ place: FoundPlace) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: String(number(place))).font(.footnote.weight(.semibold)).foregroundStyle(Theme.onAccent)
                .frame(width: 26, height: 26).background(Theme.accent, in: .circle)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: place.name).font(.jfSecondary.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(verbatim: place.address).font(.footnote).foregroundStyle(Theme.graphite).lineLimit(2).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            if let meters = place.meters {
                Text(verbatim: Whereabouts.distance(meters)).font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(Theme.ink2)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 8)
        .frame(minHeight: 54)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func actions(_ place: FoundPlace) -> some View {
        Button { directions(place) } label: { Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond") }
        if let call = place.call { Button { openURL(call) } label: { Label("Call", systemImage: "phone") } }
        if let web = place.page { Button { openURL(web) } label: { Label("Website", glyph: .globe) } }
        Button { Clipboard.copy(place.address) } label: { Label("Copy Address", glyph: .copy) }
    }

    private func directions(_ place: FoundPlace) {
        let item = MKMapItem(location: CLLocation(latitude: place.latitude, longitude: place.longitude), address: nil)
        item.name = place.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
    }
}

private extension FoundPlace {
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    var call: URL? {
        let digits = phone.filter { $0.isNumber || $0 == "+" }
        return digits.count < 5 ? nil : URL(string: "tel:\(digits)")
    }
    var page: URL? { URL(string: web).flatMap { ["https", "http"].contains($0.scheme) ? $0 : nil } }
}
