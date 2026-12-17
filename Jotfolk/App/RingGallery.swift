#if DEBUG
import SwiftUI
import JotfolkDesign

/// Design review only (`-ringGallery`): each state of the assistant's ring at the sizes it
/// is used at, on the page's white.
struct RingGallery: View {
    private let names: [AssistantRing.State: String] = [
        .idle: "En reposo", .thinking: "Pensando", .reading: "Leyendo", .writing: "Escribiendo",
        .done: "Listo", .resting: "Dormido", .stopped: "Detenido", .celebrating: "Celebrando",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Text(verbatim: "Aro · estados")
                    .font(.system(.largeTitle, weight: .bold))
                    .padding(.bottom, 4)
                ForEach(AssistantRing.State.allCases, id: \.self) { state in
                    HStack(spacing: 22) {
                        AssistantRing(state, size: 88)
                        AssistantRing(state, size: 40)
                        AssistantRing(state, size: 18)
                        Text(verbatim: names[state] ?? state.rawValue)
                            .font(.system(.subheadline))
                            .foregroundStyle(Theme.graphite)
                        Spacer()
                    }
                    .foregroundStyle(Theme.ink)
                }
            }
            .padding(24)
            .padding(.top, 40)
        }
        .background(Theme.page)
        .ignoresSafeArea()
    }
}
#endif
