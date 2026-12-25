import PhotosUI
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// Every widget there is, each seen with the person's own data before it's added.
struct WidgetGallery: View {
    let data: HomeData
    let add: (HomeWidget) -> Void
    /// Puts a board made for a life of one sort in place of this one.
    let start: (HomeBoard.Ready) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var path: [HomeWidget.Kind] = []
    @Namespace private var zoom

    private static let side: CGFloat = 164

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    Text("Ready-made").font(.subheadline.weight(.medium)).foregroundStyle(Theme.graphite)
                    HStack(spacing: Theme.Space.m) {
                        ForEach(HomeBoard.Ready.allCases, id: \.self) { ready in
                            Button {
                                start(ready)
                                dismiss()
                            } label: {
                                VStack(spacing: Theme.Space.s) {
                                    BoardMiniature(board: .ready(ready)).frame(maxWidth: .infinity)
                                    Text(ready.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                }
                                .padding(.vertical, Theme.Space.m)
                                .jfCard(radius: Theme.Radius.panel)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.pressableCard)
                        }
                    }
                }
                .padding([.horizontal, .top], Theme.Space.l)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 158, maximum: 220), spacing: Theme.Space.l, alignment: .top)], spacing: Theme.Space.xl) {
                    ForEach(Array(HomeWidget.Kind.allCases.enumerated()), id: \.element) { index, kind in
                        NavigationLink(value: kind) {
                            VStack(spacing: Theme.Space.s) {
                                WidgetPreview(widget: HomeWidget(kind: kind, size: .small, paint: kind.showcase), data: data, side: Self.side)
                                    .matchedTransitionSource(id: kind, in: zoom) { $0.clipShape(.rect(cornerRadius: WidgetMetrics.radius, style: .continuous)) }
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
            .sheetClose()
            .navigationDestination(for: HomeWidget.Kind.self) { kind in
                WidgetChoice(kind: kind, data: data) { widget in
                    add(widget)
                    dismiss()
                }
                .navigationTransition(.zoom(sourceID: kind, in: zoom))
            }
        }
        .environment(\.isWidgetSample, true)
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
        case .data, .habit: Gouache.leaf.rawValue
        case .focus: Gouache.brick.rawValue
        default: nil
        }
    }
}

extension HomeBoard.Ready {
    var title: LocalizedStringResource {
        switch self {
        case .study: "Study"
        case .work: "Work"
        case .personal: "Personal"
        }
    }
}

/// A board in small: its widgets as pieces of painted paper, each with its sign.
private struct BoardMiniature: View {
    let board: HomeBoard

    var body: some View {
        let side: CGFloat = 36, gap: CGFloat = 5
        let cells = HomeLayout.place(board.widgets.map(\.size), columns: 2)
        ZStack(alignment: .topLeading) {
            ForEach(Array(zip(board.widgets, cells)), id: \.0.id) { widget, cell in
                let paint = widget.gouache
                RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                    .fill(paint?.paint ?? widget.kind.accent.paint.opacity(0.16))
                    .overlay { GlyphIcon(widget.kind.sign, size: 16, weight: 2).foregroundStyle(paint == nil ? widget.kind.accent.paint : PageFormat.cream) }
                    .frame(width: CGFloat(cell.columns) * side + CGFloat(cell.columns - 1) * gap, height: CGFloat(cell.rows) * side + CGFloat(cell.rows - 1) * gap)
                    .offset(x: CGFloat(cell.column) * (side + gap), y: CGFloat(cell.row) * (side + gap))
            }
        }
        // As much of it as says what it's like.
        .frame(width: 2 * side + gap, height: 4 * side + 3 * gap, alignment: .topLeading)
        .clipped()
        .accessibilityHidden(true)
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
                        .background { if option == size { Capsule().fill(Theme.card).jfShadow(.resting).matchedGeometryEffect(id: "size", in: chosen) } }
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
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(maximum: 54), spacing: 0), count: hasPaper ? 7 : 6), spacing: 0) {
            if hasPaper { blob(nil) }
            ForEach(Gouache.allCases) { blob($0) }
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

/// The same jars in a row, for where there's only room for one.
struct PaintRow: View {
    @Binding var paint: String?
    var hasPaper = true

    var body: some View {
        HStack(spacing: 0) {
            ForEach((hasPaper ? [Gouache?.none] : []) + Gouache.allCases.map(Optional.some), id: \.self) { option in
                let isChosen = paint == option?.rawValue
                let variant = option.flatMap { Gouache.allCases.firstIndex(of: $0) } ?? 1
                Button { paint = option?.rawValue } label: {
                    ZStack {
                        InkBlob(variant: variant).fill(option?.paint ?? Theme.card)
                        if option == nil { InkBlob(variant: 1).stroke(Theme.graphite.opacity(0.4), lineWidth: 1) }
                        if isChosen { GlyphIcon(.check, size: 16, weight: 3).foregroundStyle(option == nil ? Theme.ink : PageFormat.cream) }
                    }
                    .frame(width: 27, height: 27)
                    .scaleEffect(isChosen ? 1.14 : 1)
                    .frame(width: 38, height: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(option.map { Text($0.title) } ?? Text("Paper"))
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .jfFeedback(.jfSelect, trigger: paint)
    }
}

// MARK: - A widget's settings

/// What a widget shows and how it looks, with the widget itself, live, on top.
struct WidgetSettings: View {
    let data: HomeData
    let actions: HomeActions
    let save: (HomeWidget) -> Void
    /// One of several sharing a place, whose size is the place's.
    let isPiled: Bool
    @State private var widget: HomeWidget
    @State private var photo: PhotosPickerItem?
    @State private var goal = ""
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    init(widget: HomeWidget, isPiled: Bool, data: HomeData, actions: HomeActions, save: @escaping (HomeWidget) -> Void) {
        _widget = State(initialValue: widget)
        _goal = State(initialValue: widget.goal.map { $0.formatted(.number.grouping(.never)) } ?? "")
        self.isPiled = isPiled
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
            VStack(spacing: 0) {
                // As it changes, always in sight.
                let shown = widget.size == .extraLarge ? 0.56 : widget.size == .large ? 0.62 : 0.84
                let frame = WidgetMetrics.size(widget.size, side: 170, columns: widget.size == .extraLarge ? 4 : 2)
                WidgetPreview(widget: widget, data: data, side: 170)
                    .scaleEffect(shown)
                    .frame(width: frame.width * shown, height: frame.height * shown)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Space.l)
                    .animation(Theme.Motion.lively, value: widget)
                Form {
                    options.listRowBackground(Theme.paper)
                    Section {
                        VStack(spacing: Theme.Space.m) {
                            if !isPiled, sizes.count > 1 { SizeChips(sizes: sizes, size: $widget.size) }
                            PaintJars(paint: Binding(get: { widget.photo == nil ? widget.paint : "photo" }, set: { widget.paint = $0; widget.photo = nil }))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    } header: { Text("Look") }
                    .listRowBackground(Theme.paper)
                    Section {
                        PhotosPicker(selection: $photo, matching: .images) {
                            HStack {
                                Label(widget.photo == nil ? "Your Photo Behind" : "Change Photo", glyph: .image)
                                Spacer()
                            }
                            .contentShape(.rect)
                        }
                        if widget.photo != nil {
                            Button(role: .destructive) { widget.photo = nil } label: { Label("Remove Photo", glyph: .trash) }
                        }
                        Picker(selection: $widget.lettering) {
                            Text("Standard").tag(HomeWidget.Lettering?.none)
                            Text("Rounded").fontDesign(.rounded).tag(HomeWidget.Lettering?.some(.rounded))
                            Text("Serif").fontDesign(.serif).tag(HomeWidget.Lettering?.some(.serif))
                            Text("Typewriter").fontDesign(.monospaced).tag(HomeWidget.Lettering?.some(.mono))
                        } label: { Label("Lettering", glyph: .type) }
                        if widget.kind.isTitled {
                            Toggle(isOn: Binding(get: { widget.hidesTitle != true }, set: { widget.hidesTitle = $0 ? nil : true })) { Label("Show Title", glyph: .heading1) }
                                .tint(Theme.accent)
                        }
                    }
                    .listRowBackground(Theme.paper)
                    .foregroundStyle(Theme.ink)
                }
                .jfGroupedBackground()
                .scrollDismissesKeyboard(.interactively)
            }
            .background(Theme.page)
            .navigationTitle(Text(widget.kind.title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        // Every change is kept as it's made.
        .onChange(of: widget) { save(widget) }
        .onChange(of: photo) {
            guard let photo else { return }
            Task {
                if let data = try? await photo.loadTransferable(type: Data.self), let name = HomePhotos.keep(data) { widget.photo = name }
                self.photo = nil
            }
        }
    }

    @ViewBuilder
    private var options: some View {
        switch widget.kind {
        case .today, .calendar:
            Section { chooser(title: "Tasks From", none: "All Pages", pages: data.pages.filter { $0.parent == nil }) }
        case .recent:
            Section { chooser(title: "Pages From", none: "All Pages", pages: data.pages.filter { !$0.visibleChildren.isEmpty }) }
        case .jot:
            Section {
                Picker("Keep As", selection: Binding(get: { widget.keepsTasks == true }, set: { widget.keepsTasks = $0 ? true : nil })) {
                    Text("Note").tag(false)
                    Text("Task for Today").tag(true)
                }
                chooser(title: "Keep In", none: widget.keepsTasks == true ? "With the Other Tasks" : "A New Page", pages: data.pages.filter { $0.kind == .document })
            }
        case .habit:
            Section {
                TextField("What do you want to do every day?", text: Binding(get: { widget.title ?? "" }, set: { widget.title = $0.isEmpty ? nil : $0 }))
            } footer: {
                Text("Its days are kept on this device.")
            }
        case .focus:
            Section {
                Stepper(value: Binding(get: { widget.minutes ?? 25 }, set: { widget.minutes = $0 }), in: 5...180, step: 5) {
                    LabeledContent("Duration") { Text("\(widget.minutes ?? 25) minutes") }
                }
            }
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
        case .data:
            DataOptions(widget: $widget)
            Section {
                TextField("Goal", text: $goal)
                    .keyboardType(.decimalPad)
                    .onChange(of: goal) { widget.goal = SheetNumber.parse(goal)?.value }
            } footer: {
                Text("With a goal, it shows how far along you are.")
            }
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

extension HomeWidget.Kind {
    /// Whether it has a heading that can go.
    var isTitled: Bool { [.today, .calendar, .recent, .jot, .assistant, .data, .result, .progress, .countdown, .habit, .focus].contains(self) }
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
    @State private var chosen: String?
    @State private var columns: [String] = []

    var body: some View {
        Section {
            Picker("Data", selection: Binding(get: { chosen }, set: choose)) {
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
        .task(id: widget) {
            if names.isEmpty { names = WidgetTable.sources(modelContext).map(\.name) }
            let found = WidgetTable.read(widget, modelContext)
            chosen = widget.source == nil && widget.target == nil ? nil : found?.name
            columns = found.map { HomeFigure.columns($0.table) } ?? []
        }
    }

    private func choose(_ name: String?) {
        chosen = name
        widget.source = name
        widget.target = name.flatMap { name in WidgetTable.sources(modelContext).first { $0.name == name }?.page }
        widget.column = nil
    }
}
