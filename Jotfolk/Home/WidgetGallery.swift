import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Every widget there is, each seen with the person's own data before it's added.
struct WidgetGallery: View {
    let data: HomeData
    let add: (HomeWidget) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var path: [HomeWidget.Kind] = []

    private static let side: CGFloat = 164

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 158, maximum: 220), spacing: Theme.Space.l, alignment: .top)], spacing: Theme.Space.xl) {
                    ForEach(Array(HomeWidget.Kind.allCases.enumerated()), id: \.element) { index, kind in
                        NavigationLink(value: kind) {
                            VStack(spacing: Theme.Space.s) {
                                WidgetPreview(widget: HomeWidget(kind: kind, size: .small, paint: kind.showcase), data: data, side: Self.side)
                                VStack(spacing: 1) {
                                    Text(kind.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                    Text(kind.detail).font(.caption).foregroundStyle(Theme.graphite).multilineTextAlignment(.center).lineLimit(3)
                                }
                                .padding(.horizontal, 4)
                            }
                            // The preview takes no touches, so the whole tile does.
                            .contentShape(.rect)
                        }
                        .buttonStyle(.pressableCard)
                        .jfArrival(index, rise: 12)
                    }
                }
                .padding(Theme.Space.l)
                .padding(.bottom, Theme.Space.xl)
            }
            .background(Theme.page)
            .navigationTitle("Widgets")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.tint(Theme.ink).accessibilityLabel(Text("Close"))
                }
            }
            .navigationDestination(for: HomeWidget.Kind.self) { kind in
                WidgetChoice(kind: kind, data: data) { widget in
                    add(widget)
                    dismiss()
                }
            }
        }
        #if DEBUG
        .onAppear {
            let arguments = ProcessInfo.processInfo.arguments
            if let index = arguments.firstIndex(of: "-galleryKind"), index + 1 < arguments.count, let kind = HomeWidget.Kind(rawValue: arguments[index + 1]) { path = [kind] }
        }
        #endif
    }
}

extension HomeWidget.Kind {
    /// The paint it's shown with in the gallery: some look their best painted.
    var showcase: String? {
        switch self {
        case .calendar: Gouache.coral.rawValue
        case .jot: Gouache.honey.rawValue
        case .assistant: Gouache.plum.rawValue
        case .countdown: Gouache.sea.rawValue
        case .data: Gouache.leaf.rawValue
        default: nil
        }
    }
}

/// A widget to look at, not to use.
struct WidgetPreview: View {
    let widget: HomeWidget
    let data: HomeData
    let side: CGFloat

    var body: some View {
        WidgetView(widget: widget, space: WidgetSpace(size: widget.size, frame: WidgetMetrics.size(widget.size, side: side, columns: widget.size == .extraLarge ? 4 : 2)), data: data)
            .environment(\.isWidgetStill, true)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(Text(widget.kind.title))
    }
}

/// One kind in all its sizes, a swipe apart, and its paint.
private struct WidgetChoice: View {
    let kind: HomeWidget.Kind
    let data: HomeData
    let add: (HomeWidget) -> Void

    @State private var size: HomeWidget.Size?
    @State private var paint: String?

    init(kind: HomeWidget.Kind, data: HomeData, add: @escaping (HomeWidget) -> Void) {
        self.kind = kind
        self.data = data
        self.add = add
        _size = State(initialValue: kind.sizes.contains(.small) ? .small : kind.sizes[0])
        _paint = State(initialValue: kind.showcase)
    }

    var body: some View {
        GeometryReader { proxy in
            // A very wide widget is seen whole, smaller.
            let sizes = HomeWidget.Size.allCases.filter { kind.sizes.contains($0) && ($0 != .extraLarge || proxy.size.width > 560) }
            // All of it fits above the button, in a short sheet too.
            let side = min(174, (proxy.size.width - 2 * Theme.Space.xl - WidgetMetrics.gap) / 2)
            let full = WidgetMetrics.size(2, 2, side: side).height
            let shrink = min(1, max(0.6, (proxy.size.height - 310) / full))
            ScrollView {
            VStack(spacing: Theme.Space.l) {
                VStack(spacing: 4) {
                    Text(kind.title).font(.title2.weight(.bold))
                    Text(kind.detail).font(.jfSecondary).foregroundStyle(Theme.graphite).multilineTextAlignment(.center)
                }
                .padding(.horizontal, Theme.Space.xl)
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(sizes, id: \.self) { option in
                            let wide: CGFloat = option == .extraLarge ? min(1, (proxy.size.width - 40) / WidgetMetrics.size(option, side: side, columns: 4).width) : 1
                            WidgetPreview(widget: HomeWidget(kind: kind, size: option, paint: paint), data: data, side: side)
                                .scaleEffect(wide * shrink)
                                .frame(width: proxy.size.width, height: full * shrink + 20)
                                .id(option)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $size)
                SizeChips(sizes: sizes, size: Binding(get: { size ?? sizes[0] }, set: { new in withAnimation(Theme.Motion.standard) { size = new } }))
                PaintJars(paint: $paint).padding(.horizontal, Theme.Space.m)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, Theme.Space.l)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom) {
                Button { add(HomeWidget(kind: kind, size: size ?? sizes[0], paint: paint)) } label: {
                    Label("Add Widget", glyph: .plus)
                        .font(.jfBody.weight(.semibold))
                        .frame(maxWidth: 340)
                        .frame(height: 34)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
                .padding(.horizontal, Theme.Space.l)
                .padding(.bottom, Theme.Space.l)
            }
            .frame(maxWidth: .infinity)
        }
        .background(Theme.page)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - Choosers

struct SizeChips: View {
    let sizes: [HomeWidget.Size]
    @Binding var size: HomeWidget.Size
    @Namespace private var chosen

    var body: some View {
        HStack(spacing: 2) {
            ForEach(sizes, id: \.self) { option in
                Button { size = option } label: {
                    Text(option.title)
                        .font(.subheadline.weight(option == size ? .semibold : .regular))
                        .foregroundStyle(option == size ? Theme.ink : Theme.graphite)
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                        .background { if option == size { Capsule().fill(Theme.card).shadow(color: .black.opacity(0.1), radius: 4, y: 1).matchedGeometryEffect(id: "size", in: chosen) } }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option == size ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.well.opacity(0.7), in: .capsule)
        .animation(Theme.Motion.quick, value: size)
        .jfFeedback(.jfSelect, trigger: size)
    }
}

/// Paper and the jars of gouache.
struct PaintJars: View {
    @Binding var paint: String?
    /// Whether going without paint is a choice.
    var hasPaper = true
    var jar: CGFloat = 30

    var body: some View {
        HStack(spacing: 0) {
            if hasPaper {
                blob(nil).frame(maxWidth: 46)
            }
            ForEach(Gouache.allCases) { blob($0).frame(maxWidth: 46) }
        }
        .jfFeedback(.jfSelect, trigger: paint)
    }

    private func blob(_ option: Gouache?) -> some View {
        let isChosen = paint == option?.rawValue
        return Button { withAnimation(Theme.Motion.standard) { paint = option?.rawValue } } label: {
            ZStack {
                if let option {
                    InkBlob(variant: Gouache.allCases.firstIndex(of: option) ?? 0).fill(option.under)
                    InkBlob(variant: Gouache.allCases.firstIndex(of: option) ?? 0).fill(option.paint).offset(y: -1.4)
                } else {
                    InkBlob(variant: 1).fill(Theme.card)
                    InkBlob(variant: 1).stroke(Theme.graphite.opacity(0.35), lineWidth: 1)
                }
                if isChosen {
                    GlyphIcon(.check, size: jar * 0.56, weight: 3).foregroundStyle(option == nil ? Theme.ink : PageFormat.cream).transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: jar, height: jar)
            .scaleEffect(isChosen ? 1.12 : 1)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(option.map { Text($0.title) } ?? Text("Paper"))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

// MARK: - A widget's settings

/// What a widget shows and how it looks, with the widget itself, live, on top.
struct WidgetSettings: View {
    let data: HomeData
    let actions: HomeActions
    let save: (HomeWidget) -> Void
    @State private var widget: HomeWidget
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    init(widget: HomeWidget, data: HomeData, actions: HomeActions, save: @escaping (HomeWidget) -> Void) {
        _widget = State(initialValue: widget)
        self.data = data
        self.actions = actions
        self.save = save
    }

    private var isWide: Bool {
        #if os(iOS)
        sizeClass == .regular
        #else
        true
        #endif
    }

    var body: some View {
        let sizes = HomeWidget.Size.allCases.filter { widget.kind.sizes.contains($0) && ($0 != .extraLarge || isWide) }
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: Theme.Space.l) {
                        let shown = widget.size == .extraLarge ? 0.6 : 0.86
                        let frame = WidgetMetrics.size(widget.size, side: 170, columns: widget.size == .extraLarge ? 4 : 2)
                        WidgetPreview(widget: widget, data: data, side: 170)
                            .scaleEffect(shown)
                            .frame(width: frame.width * shown, height: frame.height * shown)
                        SizeChips(sizes: sizes, size: $widget.size)
                        PaintJars(paint: $widget.paint)
                    }
                    .frame(maxWidth: .infinity)
                    .animation(Theme.Motion.lively, value: widget.size)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 4, trailing: 0))
                options.listRowBackground(Theme.paper)
            }
            .jfGroupedBackground()
            .navigationTitle(Text(widget.kind.title))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        // Every change is kept as it's made.
        .onChange(of: widget) { save(widget) }
    }

    @ViewBuilder
    private var options: some View {
        switch widget.kind {
        case .page:
            Section { chooser(title: "Page", none: "Last Edited", pages: data.pages.filter { !$0.isFolder }) }
        case .folder:
            Section { chooser(title: "Folder", none: "The Fullest", pages: data.pages.filter(\.isFolder)) }
        case .agent:
            Section {
                Picker("Agent", selection: $widget.target) {
                    Text("The Latest News").tag(UUID?.none)
                    ForEach(AgentsStore.shared.agents, id: \.id) { Text(verbatim: $0.name).tag(UUID?.some($0.id)) }
                }
            }
        case .countdown:
            Section {
                TextField("What for?", text: Binding(get: { widget.title ?? "" }, set: { widget.title = $0.isEmpty ? nil : $0 }))
                DatePicker("Day", selection: Binding(get: { (widget.day ?? data.today).date() }, set: { widget.day = DueDay($0) }), displayedComponents: .date)
            }
            .onAppear { if widget.day == nil { widget.day = data.today.adding(days: 7) } }
        case .data: DataOptions(widget: $widget)
        case .result:
            Section {
                Picker("Function", selection: $widget.target) {
                    Text("The Last One Run").tag(UUID?.none)
                    ForEach(ResultWidget.blocks(modelContext), id: \.uuid) { block in
                        ResultWidget.name(block).tag(UUID?.some(block.uuid))
                    }
                }
            } footer: {
                Text("Functions you've run in your notes appear here.")
            }
        default: EmptyView()
        }
    }

    private func chooser(title: LocalizedStringKey, none: LocalizedStringKey, pages: [Page]) -> some View {
        NavigationLink {
            PageChooser(pages: pages, none: none, chosen: $widget.target).navigationTitle(title)
        } label: {
            LabeledContent(title) {
                if let page = data.page(widget.target) { Text(page.displayTitle) } else { Text(none) }
            }
        }
    }
}

/// One of the person's pages, found by its name.
private struct PageChooser: View {
    let pages: [Page]
    let none: LocalizedStringKey
    @Binding var chosen: UUID?
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if query.isEmpty { row(nil) }
            ForEach(pages.filter { query.isEmpty || $0.displayTitle.localizedStandardContains(query) }, id: \.uuid) { row($0) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.page)
        .searchable(text: $query)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func row(_ page: Page?) -> some View {
        Button {
            chosen = page?.uuid
            dismiss()
        } label: {
            HStack(spacing: Theme.Space.m) {
                if let page { PageGlyph(page: page, size: 30) } else { GlyphIcon(.sparkle, size: 22).frame(width: 30) }
                if let page { Text(page.displayTitle).lineLimit(1) } else { Text(none) }
                Spacer()
                if chosen == page?.uuid { GlyphIcon(.check, size: 18, weight: 2.4).foregroundStyle(Theme.accent) }
            }
            .foregroundStyle(Theme.ink)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

/// Which data, which of its columns, and what's done with it.
private struct DataOptions: View {
    @Binding var widget: HomeWidget
    @Environment(\.modelContext) private var modelContext
    @State private var names: [String] = []
    @State private var columns: [String] = []

    var body: some View {
        Section {
            Picker("Data", selection: Binding(get: { widget.source }, set: { widget.source = $0; widget.column = nil })) {
                Text("Automatic").tag(String?.none)
                ForEach(names, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
            }
            if !columns.isEmpty {
                Picker("Column", selection: $widget.column) {
                    Text("Automatic").tag(String?.none)
                    ForEach(columns, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
                }
            }
            Picker("Show", selection: Binding(get: { widget.measure ?? .sum }, set: { widget.measure = $0 })) {
                ForEach(HomeWidget.Measure.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        }
        .task(id: widget.source) {
            if names.isEmpty { names = WidgetTable.sources(modelContext).map(\.name) }
            let table = widget.source.map { WidgetTable.read($0, modelContext) } ?? WidgetTable.first(modelContext)?.table
            columns = table.map(HomeFigure.columns) ?? []
        }
    }
}
