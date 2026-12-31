import SwiftUI
import JotfolkCore
import JotfolkDesign

/// Who an agent is, the same for all of them, Jot too: its shape, its name, its color and its voice;
/// what it has used this week; and, at the end, how to empty its thread or do without it. A new one is
/// made on it too. It's there from the first moment: it comes to the finger, looks at what's being
/// chosen and changes under the hand.
struct AgentSheet: View {
    enum Who { case new, jot, agent(Agent) }

    private let who: Who
    private let made: (UUID) -> Void
    /// As it was when this opened.
    private let before: (name: String, look: CursorLook, voice: CallVoice, limit: Int?)
    @State private var name: String
    @State private var look: CursorLook
    @State private var voice: CallVoice
    @State private var samples = VoiceSamples.shared
    @State private var limit: Int?
    @State private var spent: [DueDay: Int]?
    @State private var motion = CursorMotion()
    @State private var pad = CGSize.zero
    @GestureState private var finger: CGPoint?
    /// Still: looked at now and then, only to see whether it has to set off.
    @State private var rests = false
    /// Where it looks: at the part of the sheet in use.
    @State private var gaze = CGPoint(x: 0, y: 0.7)
    @State private var mood = CursorMood.calm
    @State private var isSaving = false
    @State private var isEmptying = false
    @State private var deleting: UUID?
    @State private var failure: String?
    @FocusState private var isNaming: Bool
    @Namespace private var space
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let size: CGFloat = 132
    private var store: AgentsStore { .shared }
    private var crew: Crew { .shared }
    private var account: CloudAccount { .shared }

    init(_ who: Who, made: @escaping (UUID) -> Void = { _ in }) {
        self.who = who
        self.made = made
        let inSpanish = CallVoice.isSpanish, agents = AgentsStore.shared.agents, crew = Crew.shared
        let jotVoice = AgentsStore.shared.jotVoice ?? .jot(inSpanish: inSpanish)
        switch who {
        case .jot: before = (crew.jotName, crew.jotLook, jotVoice, crew.jotLimit)
        case .agent(let agent): before = (agent.name, agent.look, agent.voice ?? .of(agent.id, inSpanish: inSpanish), agent.dailyTokens)
        case .new:
            // A color and a voice nobody has yet, when there are.
            let taken = Set(agents.map(\.look.color) + (crew.hasJot ? [crew.jotLook.color] : []))
            let heard = Set(agents.map { $0.voice ?? .of($0.id, inSpanish: inSpanish) } + (crew.hasJot ? [jotVoice] : []))
            let voices = CallVoice.offered(inSpanish: inSpanish).filter { ($0.accent != .english) == inSpanish }
            before = ("", CursorLook(.drop, CursorColor.allCases.first { !taken.contains($0) } ?? .violet), voices.first { !heard.contains($0) } ?? .of(UUID(), inSpanish: inSpanish), nil)
        }
        _name = State(initialValue: before.name)
        _look = State(initialValue: before.look)
        _voice = State(initialValue: before.voice)
        _limit = State(initialValue: before.limit)
    }

    private var isNew: Bool { if case .new = who { true } else { false } }
    private var id: UUID? {
        switch who {
        case .new: nil
        case .jot: AgentStage.jot
        case .agent(let agent): agent.id
        }
    }
    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasChanged: Bool { isNew || cleanName != before.name || look != before.look || voice != before.voice || limit != before.limit }
    private var isReady: Bool { !cleanName.isEmpty && hasChanged && !isSaving }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                stage
                nameField.padding(.top, Theme.Space.xs)
                shapes.padding(.top, Theme.Space.xl)
                colors.padding(.top, Theme.Space.m)
                VoiceDial(voice: $voice, color: look.color).padding(.top, Theme.Space.l)
                VStack(spacing: Theme.Space.l) {
                    if isNew {
                        if !crew.hasJot { bringBack }
                    } else {
                        WatchCard(agent: id == AgentStage.jot ? nil : id)
                        AgentUsageCard(spent: spent, color: look.color, limit: takesLimit ? $limit : nil)
                        allowance
                        endings
                    }
                }
                .padding(.horizontal, Theme.Space.l)
                .padding(.top, Theme.Space.xxl)
            }
            .padding(.bottom, Theme.Space.l)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(alignment: .top) { glow }
        // Only while there's something to save: at rest it lay over what's below for nothing.
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if hasChanged || isSaving { saveButton.transition(AnyTransition.move(edge: .bottom).combined(with: .opacity).jfMotion()) }
        }
        .animation(Theme.Motion.standard, value: hasChanged)
        .animation(Theme.Motion.lively, value: look)
        .jfFeedback(.jfSelect, trigger: look)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.page)
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 640)
        #endif
        .onChange(of: isNaming) { gaze = isNaming ? CGPoint(x: 0, y: 0.95) : .zero }
        // It's the one talking, while a voice is heard.
        .onChange(of: samples.playing) { _, playing in
            gaze = playing == nil ? CGPoint(x: 0, y: 0.7) : .zero
            mood = playing == nil ? .calm : .happy
        }
        .task { await readUsage() }
        .modifier(DeletingAgent(id: $deleting, onDeleted: { dismiss() }) { failure = $0 })
        .alert("Agents", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(verbatim: failure ?? "") }
    }

    // MARK: Who it is

    /// Its own light, over the sheet.
    private var glow: some View {
        RadialGradient(colors: [look.color.body.opacity(look.color == .night ? 0.34 : 0.26), look.color.light.opacity(0.1), .clear], center: .init(x: 0.5, y: 0.22), startRadius: 0, endRadius: 330)
            .frame(height: 440)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Where it lives on the sheet. It goes to the finger as it will go to its work.
    private var stage: some View {
        let tip = look.shape.tip
        let home = CGPoint(x: pad.width / 2 - Self.size * (0.5 - tip.x / 100), y: pad.height / 2 - Self.size * (0.5 - tip.y / 100))
        return TimelineView(.animation(minimumInterval: rests && finger == nil ? 1 / 15 : nil)) { context in
            let pose = motion.step(to: context.date), looks = pose.gaze.map { CGPoint(x: ($0.x * 40).rounded() / 40, y: ($0.y * 40).rounded() / 40) }
            ZStack(alignment: .topLeading) {
                Color.clear
                if pad != .zero {
                    AgentFace(look, mood: mood, size: Self.size, gaze: looks ?? gaze)
                        .id(look.shape)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                        .scaleEffect(samples.playing == nil || reduceMotion ? 1 : 1 + samples.level * 0.09)
                        .animation(Theme.Motion.lively, value: samples.level)
                        .posed(reduceMotion ? CursorMotion.Pose(point: home) : pose, size: Self.size, tip: tip)
                }
            }
            .onChange(of: pose.isResting) { rests = $1 }
        }
        .frame(height: 212)
        .contentShape(.rect)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { pad = $0 }
        // Beside the scroll: when that takes the finger, this one lets go.
        .simultaneousGesture(DragGesture(minimumDistance: 0).updating($finger) { value, finger, _ in finger = value.location })
        .onChange(of: finger, initial: true) { aim(home) }
        .onChange(of: pad) { aim(home) }
        .onChange(of: look.shape) { aim(home) }
        .accessibilityHidden(true)
    }

    private func aim(_ home: CGPoint) {
        let goal = finger ?? home
        motion.aim = { goal }
    }

    private var nameField: some View {
        TextField("Name", text: $name)
            .font(.system(.title, weight: .bold))
            .multilineTextAlignment(.center)
            .submitLabel(.done)
            .focused($isNaming)
            .onSubmit { if isReady, isNew { save() } }
            .onChange(of: name) { if name.count > 40 { name = String(name.prefix(40)) } }
            .padding(.horizontal, Theme.Space.l)
    }

    private var shapes: some View {
        row(spacing: 2, from: before.look.shape.id) {
            ForEach(CursorShape.allCases) { shape in
                let isOn = shape == look.shape
                Button { pick(CursorLook(shape, look.color)) } label: {
                    AgentCursor(CursorLook(shape, look.color), size: 44, hasShadow: false)
                        .saturation(isOn ? 1 : 0.55).opacity(isOn ? 1 : 0.6)
                        .scaleEffect(isOn ? 1.08 : 0.9)
                        .frame(width: 64, height: 64)
                        .background {
                            if isOn { Color.clear.glassEffect(.regular.interactive(), in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous)).matchedGeometryEffect(id: "shape", in: space) }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text(shape.title))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    /// Beads of glass, each lit by its own color; a ring goes to the one that's touched.
    private var colors: some View {
        row(spacing: 4, from: before.look.color.id) {
            ForEach(CursorColor.allCases) { color in
                let isOn = color == look.color
                Button { pick(CursorLook(look.shape, color)) } label: {
                    Circle().fill(RadialGradient(colors: [color.light.opacity(0.9), color.light.opacity(0)], center: .center, startRadius: 0, endRadius: 15))
                        .frame(width: 34, height: 34)
                        .glassEffect(.regular.tint(color.body).interactive(), in: .circle)
                        .scaleEffect(isOn ? 1 : 0.94)
                        .frame(width: 48, height: 48)
                        .background {
                            if isOn { Circle().strokeBorder(color.mark, lineWidth: 2.5).padding(2).matchedGeometryEffect(id: "color", in: space) }
                        }
                        .contentShape(.circle)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(Text(color.title))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    /// Things to pick from side by side, with the one it has in sight.
    private func row(spacing: CGFloat, from first: some Hashable, @ViewBuilder _ things: () -> some View) -> some View {
        let things = things()
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: spacing) { things }.padding(.horizontal, Theme.Space.l)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .onAppear { proxy.scrollTo(first, anchor: .center) }
        }
    }

    private func pick(_ new: CursorLook) {
        guard new != look else { return }
        // It looks at what was touched, and likes it.
        gaze = CGPoint(x: 0, y: new.shape == look.shape ? 0.95 : 0.8)
        withAnimation(Theme.Motion.lively) { look = new }
        mood = .happy
        Task {
            try? await Task.sleep(for: .milliseconds(620))
            if look == new { mood = .calm }
        }
    }

    // MARK: What it has used

    /// Jot always; the others, when the server knows of limits.
    private var takesLimit: Bool { if case .agent(let agent) = who { agent.takesLimit } else { true } }

    private func readUsage() async {
        guard let id else { return }
        if id == AgentStage.jot, !AgentsStore.isSample {
            let ledger = appModel.assistant.usageLedger
            spent = (0..<7).reduce(into: [:]) { days, back in
                let day = DueDay.today().adding(days: -back)
                days[day] = ledger.total(on: day).total
            }
        } else {
            spent = await store.spent(by: id)
        }
        await account.refreshAllowance()
    }

    /// What's left today for all of them, when there's a limit.
    @ViewBuilder
    private var allowance: some View {
        if let allowance = account.allowance, !allowance.isUnlimited {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                HStack {
                    Text("Left Today").foregroundStyle(Theme.ink)
                    Spacer()
                    if let resets = allowance.resetsAt {
                        Text("Renews at \(resets.formatted(date: .omitted, time: .shortened))").foregroundStyle(allowance.fractionUsed >= 1 ? Theme.overdue : Theme.graphite)
                    }
                }
                .font(.jfBody)
                InkAllowanceStroke(remaining: max(0, min(1, 1 - allowance.fractionUsed)), isLow: allowance.fractionUsed > 0.9)
            }
            .padding(Theme.Space.l)
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityValue(Text((1 - allowance.fractionUsed).formatted(.percent.precision(.fractionLength(0)))))
        }
    }

    // MARK: Endings

    private var isWorking: Bool { id.map { appModel.partner($0).isWorking } ?? false }
    private var hasThread: Bool { id == AgentStage.jot ? !appModel.assistant.messages.isEmpty : id.map(store.hasThread) ?? false }

    private var endings: some View {
        VStack(spacing: 0) {
            ending("Start Afresh", .eraser, isEnabled: hasThread && !isWorking) { isEmptying = true }
                .confirmationDialog("Start afresh?", isPresented: $isEmptying, titleVisibility: .visible) {
                    Button("Forget What We've Said", role: .destructive, action: empty)
                } message: { Text("This thread goes from all your devices. What it made stays in your pages.") }
            Rectangle().fill(Theme.line).frame(height: 0.5).padding(.leading, 52)
            ending("Delete Agent", .trash, isRed: true, isEnabled: !isWorking) { deleting = id }
        }
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
    }

    private func ending(_ title: LocalizedStringKey, _ glyph: Glyph, isRed: Bool = false, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.m) {
                GlyphIcon(glyph, size: 20, weight: GlyphStroke.control).frame(width: 24)
                Text(title).font(.jfBody)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isRed ? Theme.overdue : Theme.ink)
            .padding(.horizontal, Theme.Space.l)
            .frame(minHeight: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.pressableRow)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
    }

    private func empty() {
        guard let id else { return }
        Sounds.delete()
        dismiss()
        if id == AgentStage.jot { withAnimation { appModel.assistant.clearThread() } } else { Task { await store.clearThread(of: id) } }
    }

    /// Deleted, Jot can come back from where the others are made.
    private var bringBack: some View {
        Button {
            crew.bringJotBack()
            Sounds.play(.create)
            dismiss()
            appModel.openJot()
        } label: {
            HStack(spacing: Theme.Space.m) {
                AgentCursor(.jot, size: 30, hasShadow: false)
                Text("Bring Jot Back").font(.jfBody).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.l)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.pressableRow)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
    }

    // MARK: Saving

    /// Clear glass until it can be: a name is needed.
    private var saveButton: some View {
        Button(action: save) {
            Text(isNew ? "Create" : "Save").font(.body.weight(.semibold)).foregroundStyle(isReady ? Theme.onAccent : Theme.graphite)
                .frame(maxWidth: .infinity, minHeight: 54)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(isReady ? .regular.tint(Theme.accent).interactive() : .regular, in: .capsule)
        .disabled(!isReady)
        .animation(Theme.Motion.standard, value: isReady)
        .frame(maxWidth: 528)
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.s)
    }

    private func save() {
        guard isReady else { return }
        isSaving = true
        isNaming = false
        Task {
            do {
                switch who {
                case .jot:
                    crew.dress(name: cleanName, look: look)
                    if limit != before.limit { crew.limitJot(to: limit) }
                    if voice != before.voice { try await store.setJotVoice(voice) }
                case .agent(let agent):
                    // As it is now: it may have changed its own task since this opened.
                    var changed = store.agents.first { $0.id == agent.id } ?? agent
                    changed.name = cleanName
                    changed.icon = look.mark
                    if cleanName != before.name || look != before.look {
                        try await store.save(changed, isNew: false)
                    }
                    if voice != before.voice { try await store.setVoice(voice, of: agent.id) }
                    if limit != before.limit { try await store.setLimit(limit, of: agent.id) }
                case .new:
                    let new = try await store.make(name: cleanName, look: look, voice: voice)
                    Sounds.play(.create)
                    mood = .happy
                    try? await Task.sleep(for: .milliseconds(320))
                    dismiss()
                    return made(new.id)
                }
                // On stage it's seen as it is now.
                if let id, look != before.look || cleanName != before.name, !isWorking { store.stage?.forget(id) }
                dismiss()
            } catch {
                mood = .sorry
                failure = AgentsStore.message(error)
                isSaving = false
            }
        }
    }
}

/// Asks before an agent goes, and lets it go: Jot like any other.
struct DeletingAgent: ViewModifier {
    @Binding var id: UUID?
    var onDeleted: () -> Void = {}
    let onFailure: (String) -> Void
    @Environment(AppModel.self) private var appModel

    func body(content: Content) -> some View {
        content.alert("Delete this agent?", isPresented: Binding(get: { id != nil }, set: { if !$0 { id = nil } })) {
            Button("Delete", role: .destructive) { if let id { delete(id) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("What you've said to each other goes too. What it wrote stays in your pages.") }
    }

    private func delete(_ id: UUID) {
        let store = AgentsStore.shared
        Task {
            do {
                if JotCall.shared.isOn(with: id) { JotCall.shared.hangUp() }
                if id == AgentStage.jot {
                    appModel.assistant.stop()
                    appModel.assistant.clearThread()
                    Crew.shared.removeJot()
                    store.stage?.forget(id)
                } else if let agent = store.agents.first(where: { $0.id == id }) {
                    try await store.delete(agent)
                }
                Sounds.delete()
                if appModel.openAgentID == id { appModel.openAgentID = nil }
                appModel.settleThread()
                onDeleted()
            } catch { onFailure(AgentsStore.message(error)) }
        }
    }
}

/// The thread's place with no agent left: to make one, or to have Jot again.
struct NobodyYet: View {
    @Environment(AppModel.self) private var appModel
    @State private var isMaking = false
    /// The agents have been looked for: until then there may be one.
    @State private var hasLooked = false

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            AgentFace(CursorLook(.drop, .violet), size: 92, gaze: CGPoint(x: 0, y: 0.8)).padding(.bottom, Theme.Space.s)
            Text("Nobody's here").font(.jfPageTitle).foregroundStyle(Theme.ink)
            Text("Make an agent and tell it what to do.").font(.jfBody).foregroundStyle(Theme.graphite)
            VStack(spacing: Theme.Space.m) {
                Button { isMaking = true } label: { Text("New Agent").font(.jfBody.weight(.semibold)).frame(minWidth: 180) }
                    .buttonStyle(.glassProminent).tint(Theme.accent)
                Button { Crew.shared.bringJotBack() } label: { Text("Bring Jot Back").font(.jfBody.weight(.semibold)).foregroundStyle(Theme.ink).frame(minWidth: 180) }
                    .buttonStyle(.glass)
            }
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .padding(.top, Theme.Space.l)
        }
        .multilineTextAlignment(.center)
        .opacity(hasLooked ? 1 : 0)
        .animation(Theme.Motion.standard, value: hasLooked)
        .padding(Theme.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page)
        .sheet(isPresented: $isMaking) { AgentSheet(.new) { appModel.openAgentID = $0 } }
        .task {
            await AgentsStore.shared.refresh()
            appModel.settleThread()
            hasLooked = true
        }
    }
}
