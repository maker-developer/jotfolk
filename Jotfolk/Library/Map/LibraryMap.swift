import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftData
import SwiftUI
import UIKit

/// Every page at once, and what they have to do with each other. A touch on one lights what it's
/// tied to; held, it opens its menu as on the shelf; carried to another, they're tied.
struct LibraryMap: View {
    let roots: [Page]
    let index: LibraryIndex
    let desk: LibraryDesk

    @Environment(\.modelContext) private var modelContext
    @Environment(AppModel.self) private var appModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("pages.look") private var look: LibraryLook = .folders

    @State private var camera = MapCamera()
    @State private var scene = MapScene.empty
    @State private var chosen: UUID?
    /// The last one chosen, while its light goes out.
    @State private var lit: UUID?
    @State private var light = 0.0
    @State private var arrival = 0.0
    @State private var pressed: (id: UUID, at: CGPoint)?
    @State private var thread: MapThread?
    @State private var edge = CGVector.zero
    @State private var covered: CGFloat = 0

    private var repository: PageRepository { PageRepository(context: modelContext) }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                MapCanvas(scene: scene, camera: camera, lit: lit, thread: thread, light: light, arrival: arrival)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(Text("Map"))
                    .accessibilityChildren {
                        ForEach(scene.order.reversed(), id: \.id) { node in
                            Button { choose(node.id) } label: { Text("\(node.title). Related pages: \(scene.around[node.id]?.count ?? 0)") }
                        }
                    }
                // What goes by under the bar and the search doesn't get in the way of reading them.
                LinearGradient(stops: [.init(color: Theme.page, location: 0), .init(color: Theme.page.opacity(0.94), location: 0.8), .init(color: Theme.page.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: proxy.safeAreaInsets.top + 26)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                MapSurface(camera: camera, size: scene.size, insets: proxy.safeAreaInsets, covered: covered, onTap: tapped, onDoubleTap: tappedTwice, onHold: held)
            }
            .ignoresSafeArea()
        }
        .overlay(alignment: .bottom) { bottom }
        .animation(Theme.Motion.standard, value: chosen)
        .jfFeedback(.jfSelect, trigger: chosen) { (old: UUID?, new: UUID?) in new != nil && old != new }
        .jfFeedback(.jfSelect, trigger: thread?.target) { (old: UUID?, new: UUID?) in new != nil && old != new }
        // Several are chosen on the shelf.
        .onChange(of: desk.isChoosing) { if desk.isChoosing { look = .folders } }
        .task(id: index.stamp) { await read() }
        .task(id: edge) {
            while edge != .zero, !Task.isCancelled {
                camera.nudge(edge)
                try? await Task.sleep(for: .milliseconds(12))
                if let to = thread?.to { aim(to) }
            }
        }
        .onDisappear {
            pressed = nil
            thread = nil
            edge = .zero
        }
    }

    private func read() async {
        let draft = MapScene.draft(roots: roots, index: index, repository: repository)
        let placed = await Task.detached(priority: .userInitiated) { MapScene.place(draft) }.value
        guard !Task.isCancelled else { return }
        let isFirst = scene.nodes.isEmpty
        scene = MapScene.make(placed, index: index)
        if let chosen, scene.nodes[chosen] == nil { choose(nil) } else if let chosen { look(at: chosen) }
        guard isFirst else { return }
        // Once it's where it will be seen.
        try? await Task.sleep(for: .milliseconds(60))
        withAnimation(reduceMotion ? nil : Theme.Motion.lively) { arrival = 1 }
        Task { await teach() }
        #if DEBUG
        // Screenshots: `-mapChoose <title>` lights a page; `-mapZoom <scale>` looks from nearer.
        let arguments = ProcessInfo.processInfo.arguments
        try? await Task.sleep(for: .seconds(1))
        if let at = arguments.firstIndex(of: "-mapZoom"), at + 1 < arguments.count, let scale = Double(arguments[at + 1]) {
            let room = camera.room
            camera.fly(to: CGRect(x: scene.size.width / 2 - room.width / scale / 2, y: scene.size.height / 2 - room.height / scale / 2, width: room.width / scale, height: room.height / scale), atMost: scale)
        }
        if let at = arguments.firstIndex(of: "-mapChoose"), at + 1 < arguments.count { choose(scene.order.first { $0.title.hasPrefix(arguments[at + 1]) }?.id) }
        #endif
    }

    /// Shows, once, that a page can be carried to another: a thread goes from one to the next and back.
    private func teach() async {
        let key = "lesson.hold.\(HoldLesson.Screen.map.rawValue)"
        guard !reduceMotion, !UserDefaults.standard.bool(forKey: key) else { return }
        try? await Task.sleep(for: .seconds(1.3))
        let seen = scene.order.filter { $0.depth == nil && camera.room.insetBy(dx: 40, dy: 60).contains(camera.screen($0.point)) }
        guard !Task.isCancelled, chosen == nil, thread == nil, pressed == nil, let from = seen.first,
              let to = seen.dropFirst().min(by: { hypot($0.place.x - from.place.x, $0.place.y - from.place.y) < hypot($1.place.x - from.place.x, $1.place.y - from.place.y) }) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let steps = 48
        for step in 1..<steps {
            guard chosen == nil, pressed == nil, step == 1 || thread?.from == from.id, !Task.isCancelled else { return }
            let a = camera.screen(from.point), b = camera.screen(to.point), way = sin(Double(step) / Double(steps) * .pi)
            thread = MapThread(from: from.id, to: CGPoint(x: a.x + (b.x - a.x) * way, y: a.y + (b.y - a.y) * way))
            try? await Task.sleep(for: .milliseconds(20))
        }
        if thread?.from == from.id, pressed == nil { thread = nil }
    }

    // MARK: What's under it

    @ViewBuilder
    private var bottom: some View {
        VStack(spacing: 0) {
            UndoPill(offer: appModel.undo)
            Group {
                if let chosen, let page = index.facts[chosen]?.page {
                    MapCard(page: page, ties: (scene.around[chosen] ?? []).compactMap { tie in index.facts[tie.other(than: chosen)].map { (tie, $0.page) } }) {
                        index[page].isFolder ? appModel.openFolder(page) : appModel.open(page)
                    } go: { choose($0.uuid) }
                    .id(chosen)
                    .transition(.opacity.combined(with: .offset(y: 14)))
                }
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, Theme.Space.m)
            .padding(.bottom, Theme.Space.m)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { covered = $0 }
        }
    }

    // MARK: Hands

    private func node(at point: CGPoint) -> UUID? {
        let at = camera.map(point)
        // As easy to touch from far away as from near.
        return scene.map.page(atX: at.x, y: at.y, slack: max(0, 22 / camera.scale - 50))
    }

    private func tapped(_ point: CGPoint) {
        guard !appModel.handsFull else { return }
        choose(node(at: point).flatMap { $0 == chosen ? nil : $0 })
    }

    private func tappedTwice(_ point: CGPoint) {
        guard node(at: point) == nil else { return }
        if camera.scale > camera.whole * 1.5 { return camera.flyWhole() }
        let at = camera.map(point), room = camera.room
        camera.fly(to: CGRect(x: at.x - room.width / 2, y: at.y - room.height / 2, width: room.width, height: room.height), atMost: 1)
    }

    private func choose(_ id: UUID?) {
        guard id != chosen else { return }
        chosen = id
        camera.isResting = false
        guard let id else {
            withAnimation(Theme.Motion.standard) { light = 0 }
            return
        }
        // From one to another the light goes with it.
        lit = id
        withAnimation(Theme.Motion.standard) { light = 1 }
        // Once the card is there, to know what it covers.
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            if chosen == id { look(at: id) }
        }
    }

    /// Brings it into sight with all it's tied to, only if it isn't.
    private func look(at id: UUID) {
        guard let node = scene.nodes[id] else { return }
        func box(_ node: MapScene.Node) -> CGRect { CGRect(x: node.place.x, y: node.place.y, width: 0, height: 0).insetBy(dx: -70, dy: -70) }
        let all = (scene.around[id] ?? []).compactMap { scene.nodes[$0.other(than: id)] }.reduce(box(node)) { $0.union(box($1)) }
        let corner = camera.screen(all.origin), seen = CGRect(x: corner.x, y: corner.y, width: all.width * camera.scale, height: all.height * camera.scale)
        guard camera.scale < 0.5 || !camera.room.insetBy(dx: -8, dy: -8).contains(seen) else { return }
        camera.fly(to: all, atMost: max(camera.scale, 0.9))
    }

    private func held(_ phase: MapSurface.Phase, _ point: CGPoint) {
        switch phase {
        case .began:
            guard !appModel.handsFull, let id = node(at: point), let node = scene.nodes[id], let page = index.facts[id]?.page else { return }
            pressed = (id, point)
            let at = camera.screen(node.point), side = node.face * camera.scale
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            desk.lift(page, from: camera.global(CGRect(x: at.x - side / 2, y: at.y - side / 2, width: side, height: side)), index: index, context: modelContext, appModel: appModel)
        case .moved:
            if let pressed {
                guard hypot(point.x - pressed.at.x, point.y - pressed.at.y) > 12 else { return }
                appModel.floating.drop()
                choose(nil)
                thread = MapThread(from: pressed.id, to: point)
                self.pressed = nil
            }
            guard thread != nil else { return }
            let room = camera.room
            edge = CGVector(dx: point.x < room.minX + 36 ? -7 : point.x > room.maxX - 36 ? 7 : 0, dy: point.y < room.minY + 40 ? -7 : point.y > room.maxY - 40 ? 7 : 0)
            aim(point)
        case .ended, .cancelled:
            pressed = nil
            edge = .zero
            let done = thread
            thread = nil
            if phase == .ended, let done, let target = done.target { tie(done.from, target) }
        }
    }

    private func aim(_ point: CGPoint) {
        guard let from = thread?.from else { return }
        let target = node(at: point).flatMap { $0 == from ? nil : $0 }
        let new = MapThread(from: from, to: point, target: target)
        if thread != new { thread = new }
    }

    /// A link in one of them to the other, which can be taken back.
    private func tie(_ one: UUID, _ other: UUID) {
        guard let a = index.facts[one]?.page, let b = index.facts[other]?.page else { return }
        guard PageRights(a).canEdit, PageRights(b).canEdit else { return appModel.undo.offer("You can only look at this page", button: "OK") {} }
        guard a.kind == .document || b.kind == .document else { return appModel.undo.offer("Two databases are tied with a relation column in one of them", button: "OK") {} }
        guard let block = repository.connect(a, b) else { return appModel.undo.offer("They're already linked", button: "OK") {} }
        Sounds.play(.drop)
        let repository = repository
        appModel.undo.offer("\(a.displayTitle) and \(b.displayTitle) are linked") { repository.deleteBlock(block) }
        choose(one)
    }
}

/// The page chosen on the map, and what it has to do with.
private struct MapCard: View {
    let page: Page
    let ties: [(tie: MapScene.Tie, page: Page)]
    let open: () -> Void
    let go: (Page) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Button(action: open) {
                HStack(spacing: Theme.Space.m) {
                    PageGlyph(page: page, size: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(page.displayTitle).font(.headline).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                        if ties.isEmpty { Text("Not tied to any other page").font(.subheadline).foregroundStyle(Theme.graphite) } else if let folder = page.parent { Text(folder.displayTitle).font(.subheadline).foregroundStyle(Theme.graphite).lineLimit(1) }
                    }
                    Spacer(minLength: Theme.Space.s)
                    Text("Open").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.onAccent).padding(.horizontal, 16).frame(minHeight: 36).background(Theme.accent, in: .capsule)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.pressable)
            .padding(.horizontal, Theme.Space.l)
            if !ties.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: Theme.Space.s) {
                        ForEach(ties, id: \.tie.id) { tie, page in
                            Button { go(page) } label: {
                                HStack(spacing: Theme.Space.s) {
                                    PageGlyph(page: page, size: 26)
                                    VStack(alignment: .leading, spacing: 0) {
                                        Text(page.displayTitle).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1)
                                        why(tie).font(.caption).foregroundStyle(Theme.graphite).lineLimit(1)
                                    }
                                    .frame(maxWidth: 190, alignment: .leading)
                                    .fixedSize(horizontal: true, vertical: false)
                                }
                                .padding(.leading, 8)
                                .padding(.trailing, 14)
                                .padding(.vertical, 7)
                                .background(Theme.ink.opacity(0.06), in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                    .padding(.horizontal, Theme.Space.l)
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.vertical, Theme.Space.m)
        .clipShape(.rect(cornerRadius: Theme.Radius.panel, style: .continuous))
        .glassEffect(.regular, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
    }

    /// Why they're tied, in a word or two.
    private func why(_ tie: MapScene.Tie) -> Text {
        let words = tie.kinds.map { kind -> String in
            switch kind {
            case .link: String(localized: "Link")
            case .task: String(localized: "Task")
            case .table: String(localized: "Table")
            case .relation(let name): name.isEmpty ? String(localized: "Relation") : name
            case .mention: String(localized: "Named in the text")
            }
        }
        return Text(verbatim: words.joined(separator: ", "))
    }
}
