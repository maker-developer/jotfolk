import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign
import PhotosUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Jot's panel: a quiet page of paper with the conversation, cards for what Jot created and
/// a glass field at the bottom. A side panel on iPad and Mac; on iPhone, a full screen from the
/// Jot tab, or a sheet over a page.
struct AssistantPanel: View {
    enum Style {
        /// The iPad and Mac side panel, or the sheet over a page on iPhone.
        case panel
        /// A chat pushed from the Jot tab: a back button and its own menu.
        case screen
    }

    @Environment(AppModel.self) private var appModel
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    /// The page the person has open, if any ("this page").
    let pageID: UUID?
    var style: Style = .panel
    /// The chat is the assistant tab itself (iPhone), with its conversations in the drawer
    /// behind it, rather than pushed from somewhere else with a back button.
    var isRoot = false
    @State private var isConfirmingDelete = false

    @State private var draft = ""
    /// The unsent words, kept when Jot closes so they are there when it opens again.
    @AppStorage("jot.draft") private var savedDraft = ""
    @State private var isShowingDetails = false
    /// Voice typing into the field.
    @State private var dictation = Dictation()
    /// Whether Jot looks at a page with this message, and which one if not the open page.
    @State private var usesPage = true
    @State private var chosenPageID: UUID?
    /// The question being changed in the field, which sending replaces.
    @State private var editingID: UUID?
    /// PDFs and photos added in the field, read on the device before they are sent.
    @State private var attachments: [PendingAttachment] = []
    @State private var isImportingPDF = false
    /// The file picker is for audio or video to transcribe, rather than PDFs.
    @State private var importsAudio = false
    @State private var isPickingPhotos = false
    /// The OpenAI model that answers, or empty for Jotfolk's own.
    @AppStorage(AssistantModelChoice.choiceKey) private var modelChoice = ""
    /// The OpenAI models the owner's key can use, one per line.
    @AppStorage(AssistantModelChoice.modelsKey) private var openAIModels = ""
    @State private var isEnteringOpenAIKey = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var isPickingPage = false
    @State private var isShowingConversations = false
    /// A short mood after an answer: happy when Jot made something, sad when it stopped.
    @State private var afterglow: JotCat.Mood?
    @State private var afterglowTask: Task<Void, Never>?
    @FocusState private var isFieldFocused: Bool
    /// The field's parts glide between its resting capsule and its open card, and the jump
    /// button grows out of the field's glass.
    @Namespace private var composerSpace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Jot dozes off when nothing happens for a while, and stretches awake when something does
    /// (or when you open it after a long time away).
    @State private var isNapping = false
    @State private var isWaking = false
    @State private var lastActivity = Date.now
    @State private var wakeTask: Task<Void, Never>?
    @AppStorage("jot.lastOpened") private var lastOpened: Double = 0
    private static let napAfter: TimeInterval = 45

    @State private var scrollPosition = ScrollPosition()
    /// True while the conversation keeps its newest words in view. Scrolling up to read
    /// stops it; scrolling back down, sending or the jump button starts it again.
    @State private var isFollowing = true
    @State private var isPersonScrolling = false
    /// Whether the conversation is moving at all: dragged, flung or settling back.
    @State private var isScrollMoving = false
    /// Where the person's drag began while the keyboard was up, to close it on a swipe down.
    @State private var keyboardSwipeStart: CGFloat?
    /// The keyboard closed in this drag: the rest of it doesn't also pull the panel shut.
    @State private var didSwipeKeyboardAway = false
    /// How far the conversation is pulled up past its last line, toward a new chat.
    @State private var pullUp: CGFloat = 0
    /// Past the line: letting go starts a new chat.
    @State private var isNewChatArmed = false
    /// The new chat came from the pull: the old one leaves upward instead of dissolving.
    @State private var isNewChatFromPull = false
    @State private var newChatCount = 0
    @State private var isAtBottom = true
    @State private var sendCount = 0
    /// How far the conversation is pulled down past its top, in points. Far enough, and
    /// letting go closes Jot (on iPhone, where Jot is a sheet).
    @State private var pull: CGFloat = 0
    @State private var isPullArmed = false
    private static let pullToClose: CGFloat = 56

    private var assistant: AssistantModel { appModel.assistant }

    var body: some View {
        ScrollView {
            // Lazy: a long conversation only builds the messages near the screen.
            LazyVStack(alignment: .leading, spacing: Theme.Space.xl) {
                if assistant.messages.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.Space.xl) {
                        // The greeting and the suggestions, centred in the space above the
                        // field. No mark: the words and the choices are enough.
                        VStack(alignment: .leading, spacing: Theme.Space.xl) {
                            JotGreeting(mood: catMood)
                                .jfArrival(0)
                            suggestions
                            continueRow
                                .jfArrival(6)
                        }
                        .frame(maxWidth: .infinity)
                        .containerRelativeFrame(.vertical, alignment: .center) { length, _ in length * 0.82 }
                        // The sample shows what the assistant does until there are real
                        // conversations to come back to.
                        if assistant.conversations.isEmpty {
                            ExampleConversation()
                        } else if style == .panel {
                            // Full screen, the list of chats is one step back.
                            recentConversations
                        }
                    }
                    .transition(.opacity)
                    .onAppear {
                        assistant.refreshSuggestions(context: modelContext)
                        // Screenshots of the open field: -draft "words".
                        let arguments = ProcessInfo.processInfo.arguments
                        if let index = arguments.firstIndex(of: "-draft"), index + 1 < arguments.count, draft.isEmpty {
                            draft = arguments[index + 1]
                        }
                    }
                } else {
                    ForEach(assistant.messages) { message in
                        MessageView(
                            message: message,
                            canRetry: message.id == assistant.messages.last?.id && assistant.canRetry,
                            onOpen: open,
                            onUndo: undo,
                            onRetry: retry,
                            onEdit: edit,
                            canAnswerAgain: message.id == assistant.messages.last?.id && message.role == .jot
                                && !message.isError && assistant.revisableQuestionID != nil,
                            onAnswerAgain: answerAgain,
                            onSaveCards: { assistant.saveReviewCards(from: message.id, context: modelContext) },
                            onSaveAsPage: { saveAsPage(message) },
                            canPractice: assistant.canPractice,
                            onPractice: { onlyMissed in
                                assistant.practice(from: message.id, onlyMissed: onlyMissed)
                                followLatest()
                            },
                            undone: assistant.undone.intersection(message.changes.map(\.id))
                        )
                        // Only the answer that changed is drawn again while Jot writes, not every
                        // message above it: that kept long conversations from scrolling smoothly.
                        .equatable()
                        .id(message.id)
                        .transition((message.role == .person ? Self.personTransition : Self.jotTransition).jfMotion())
                    }
                    if !followUps.isEmpty {
                        FollowUpsList(items: followUps) { send($0) }
                            .frame(maxWidth: ChatInk.readingWidth, alignment: .leading)
                            .frame(maxWidth: .infinity)
                            .transition(AnyTransition.opacity.combined(with: .offset(y: 6)).jfMotion())
                    }
                }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(Theme.Motion.standard, value: assistant.messages.count)
            // Another conversation comes in softly, the old one dissolving out of focus; pulled up
            // into a new chat, the old one carries on upward and the new one rises after it.
            .id(assistant.conversationID)
            .transition(isNewChatFromPull ? Self.pullUpTransition : AnyTransition(.blurReplace).jfMotion())
        }
        .scrollPosition($scrollPosition)
        .animation(Theme.Motion.standard, value: assistant.conversationID)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        // A conversation opens on its newest words; the empty page opens on its greeting.
        .defaultScrollAnchor(assistant.messages.isEmpty ? .top : .bottom, for: .initialOffset)
        // While following, the conversation stays pinned to its newest line as the answer grows,
        // natively and frame by frame, instead of chasing it with an animated scroll per word.
        .defaultScrollAnchor(isFollowing && !assistant.messages.isEmpty ? .bottom : nil, for: .sizeChanges)
        .animation(Theme.Motion.standard, value: isFollowing)
        // Scrolled up: the system's own glass button floats on the conversation, a breath above
        // the field and apart from it, and goes the moment the newest line is back in view.
        // Pulled up past the last line: the new-chat capsule rises from the field.
        .overlay(alignment: .bottom) {
            if pullUp > 6 {
                NewChatPullHint(progress: min(1, pullUp / Self.pullForNewChat), isArmed: isNewChatArmed)
                    .padding(.bottom, Self.jumpGap)
                    .transition(.opacity)
            }
        }
        .accessibilityAction(named: Text("New Chat")) { startNewConversation() }
        .overlay(alignment: .bottom) {
            if showsJumpToLatest, pullUp <= 6 {
                jumpToLatestButton
                    .padding(.bottom, Self.jumpGap)
                    .transition(AnyTransition.scale(scale: 0.6).combined(with: .opacity).animation(Theme.Motion.quick))
            }
        }
        .animation(Theme.Motion.quick, value: showsJumpToLatest)
        .onChange(of: appModel.composerFocusRequest) {
            // After the drawer has slid shut.
            Task {
                try? await Task.sleep(for: .milliseconds(380))
                isFieldFocused = true
            }
        }
        // Both bars bring their own paper fade, so words melt away before they reach Jot or
        // the field, and nothing shows blurred behind them.
        // Full screen (iPhone) the system's bar holds the name and the menu; the side panel
        // keeps its own header.
        .modifier(PanelHeaderBar(isPanel: style == .panel) { header })
        .toolbar {
            if style == .screen {
                if isRoot {
                    ToolbarItem(placement: .navigation) { drawerButton }
                }
                // The name on glass, a capsule as tall as the drawer button beside it, so the
                // two sit level.
                ToolbarItem(placement: .principal) {
                    Button { isShowingDetails = true } label: {
                        nameContent
                            .modifier(BarTitleCapsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(Text("Details"))
                }
                .sharedBackgroundVisibility(.hidden)
                // As the tab, new conversations, pinning and deleting are in the drawer; pushed
                // from elsewhere, the chat keeps its own menu.
                if !isRoot {
                    ToolbarItem(placement: .primaryAction) { chatMenu }
                }
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) { inputBar }
        // Full screen the system's bar brings its own soft edge, like every other screen.
        .scrollEdgeEffectHidden(style == .panel, for: .top)
        .scrollEdgeEffectStyle(.soft, for: .top)
        // The words soften as they pass under the field's glass, the system's own way.
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
        } action: { _, distance in
            guard appModel.usesTabs, style == .panel else { return }
            pull = distance
            // Arming only happens under the finger, not while bouncing back, and not in the
            // drag that just put the keyboard away.
            if isPersonScrolling, !didSwipeKeyboardAway, distance >= Self.pullToClose { isPullArmed = true }
            if distance < Self.pullToClose * 0.6 { isPullArmed = false }
        }
        .onScrollPhaseChange { oldPhase, newPhase in
            // Let go past the line: close, the way a sheet closes when pulled down.
            if isPullArmed, oldPhase == .interacting, newPhase != .interacting {
                isPullArmed = false
                dismiss()
            }
            // Let go past the line at the bottom: a new chat.
            if isNewChatArmed, oldPhase == .interacting, newPhase != .interacting {
                isNewChatArmed = false
                startNewChatFromPull()
            }
            isPersonScrolling = Self.isPersonScrolling(newPhase)
            isScrollMoving = newPhase != .idle
            // At rest nothing is pulled, whatever the last reading said.
            if newPhase == .idle, pullUp != 0 { pullUp = 0 }
            if !isPersonScrolling {
                if keyboardSwipeStart != nil { keyboardSwipeStart = nil }
                if didSwipeKeyboardAway { didSwipeKeyboardAway = false }
            }
            // Whether to follow is settled by where the person's own scrolling leaves the
            // conversation, at every step of it, so a drag that starts a moment before its phase
            // is reported still counts.
            if Self.isPersonScrolling(oldPhase) || isPersonScrolling { isFollowing = isAtBottom }
        }
        // Pulled up past the last line (or, in a short conversation, up at all): how far, toward
        // a new chat. Zero the rest of the time, so this costs nothing while reading.
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            let bottom = geometry.contentSize.height + geometry.contentInsets.bottom - geometry.containerSize.height
            return max(0, geometry.contentOffset.y - max(bottom, -geometry.contentInsets.top))
        } action: { _, distance in
            guard canPullForNewChat else {
                if pullUp != 0 { pullUp = 0 }
                if isNewChatArmed { isNewChatArmed = false }
                return
            }
            // Only while the conversation is moving: layout passes (a conversation opening, a
            // picture arriving) can report a moment past the end that no finger made, and the
            // capsule must not stay up on one.
            pullUp = isScrollMoving ? distance : 0
            // Arming only under the finger, not while it settles back.
            if isPersonScrolling, distance >= Self.pullForNewChat { isNewChatArmed = true }
            if distance < Self.pullForNewChat * 0.7 { isNewChatArmed = false }
        }
        .jfFeedback(.jfSelect, trigger: isNewChatArmed) { _, armed in armed }
        .jfFeedback(.jfSend, trigger: newChatCount)
        // A swipe down on the conversation puts the keyboard away, wherever the finger is:
        // the system's interactive dismissal only starts once the finger reaches the keyboard
        // itself, below the field, so a swipe higher up used to leave it open.
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y
        } action: { old, offset in
            guard isFieldFocused, isPersonScrolling else {
                if keyboardSwipeStart != nil { keyboardSwipeStart = nil }
                return
            }
            let start = keyboardSwipeStart ?? old
            if keyboardSwipeStart == nil { keyboardSwipeStart = old }
            if start - offset > Self.keyboardSwipe {
                isFieldFocused = false
                keyboardSwipeStart = nil
                didSwipeKeyboardAway = true
            }
        }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            Self.distanceFromBottom(geometry) <= 24
        } action: { _, atBottom in
            isAtBottom = atBottom
            // Only the person's own scrolling stops following; new words arriving don't.
            if atBottom || isPersonScrolling { isFollowing = atBottom }
        }
        .onScrollGeometryChange(for: BottomEdge.self) { geometry in
            BottomEdge(container: geometry.containerSize.height, inset: geometry.contentInsets.bottom)
        } action: { _, _ in
            // The keyboard rose or the field got taller: keep the last line just above the field
            // instead of behind it. (A growing answer is kept in view by the scroll anchor.)
            guard isFollowing, !isPersonScrolling, !assistant.messages.isEmpty else { return }
            scrollToLatest()
        }
        .background(Theme.page)
        .jfFeedback(.jfSend, trigger: sendCount)
        .jfFeedback(.jfSelect, trigger: isPullArmed) { _, armed in armed }
        // Short conversations don't bounce in the panel, so a swipe down anywhere moves the sheet
        // itself. Full screen, and whenever the keyboard is up, the conversation always takes
        // the swipe, however short, so the keyboard can be swiped away.
        .scrollBounceBehavior(style == .screen || isFieldFocused ? .always : .basedOnSize, axes: .vertical)
        .jfFeedback(.jfSuccess, trigger: assistant.changeCount) { old, new in new > old }
        .sheet(isPresented: $isShowingDetails) {
            JotDetailsSheet()
        }
        // Screenshots of the details: -details. Of the jump button: -scrolledUp.
        .task {
            #if DEBUG
            // Screenshots of the new-chat capsule: -pullHint, or -pullHint armed.
            if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-pullHint") {
                let arguments = ProcessInfo.processInfo.arguments
                let armed = index + 1 < arguments.count && arguments[index + 1] == "armed"
                try? await Task.sleep(for: .milliseconds(900))
                pullUp = armed ? Self.pullForNewChat : Self.pullForNewChat * 0.55
                isNewChatArmed = armed
            }
            if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-recording") {
                let arguments = ProcessInfo.processInfo.arguments
                try? await Task.sleep(for: .milliseconds(700))
                dictation.debugShowRecording(transcribing: index + 1 < arguments.count && arguments[index + 1] == "transcribing")
            }
            // An OpenAI model in the chip without a key, for screenshots: `-model gpt-6-luna`.
            if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-model"), index + 1 < ProcessInfo.processInfo.arguments.count {
                let model = ProcessInfo.processInfo.arguments[index + 1]
                openAIModels = [model, "gpt-6", "gpt-5.2"].joined(separator: "\n")
                modelChoice = model
            }
            if ProcessInfo.processInfo.arguments.contains("-modelRules") {
                let day = 86_400.0
                let newest = 1_794_700_000.0
                let sample: [(String, Double)] = [
                    ("gpt-6-luna", 0), ("gpt-6", 20), ("gpt-6-mini", 20), ("gpt-6-nano", 25), ("gpt-6-pro", 20),
                    ("gpt-5.2", 340), ("gpt-5.2-mini", 340), ("gpt-5.1", 368), ("gpt-5", 465), ("gpt-5-mini", 465),
                    ("gpt-5-chat-latest", 465), ("gpt-5-2025-08-07", 465), ("gpt-4.1", 580), ("gpt-4o", 900),
                    ("gpt-4o-2024-08-06", 830), ("gpt-4-turbo", 960), ("gpt-4", 1300), ("gpt-3.5-turbo", 1400),
                    ("o3", 580), ("o4-mini", 580), ("gpt-live-1.1", 30), ("gpt-realtime", 400), ("gpt-image-1", 600),
                    ("gpt-4o-transcribe", 610), ("gpt-4o-mini-transcribe", 610), ("gpt-4o-transcribe-diarize", 400),
                    ("gpt-6-transcribe", 40), ("whisper-1", 1200), ("chatgpt-4o-latest", 800), ("gpt-audio", 420),
                    ("codex-mini-latest", 560), ("text-embedding-3-large", 1000), ("dall-e-3", 1100), ("tts-1", 1300),
                    ("ft:gpt-4o-mini:me::abc", 300), ("gpt-6-search-preview", 10),
                ]
                let listed = sample.map { AssistantModelChoice.Listed(id: $0.0, created: newest - $0.1 * day) }
                let kept = AssistantModelChoice.currentChatModels(listed)
                print("MODELRULES chat: " + kept.map { "\($0) → \(AssistantModelChoice.displayName($0))" }.joined(separator: " | "))
                print("MODELRULES transcriber: \(AssistantModelChoice.bestTranscriber(listed) ?? "-")")
            }
            if ProcessInfo.processInfo.arguments.contains("-scrolledUp"), !assistant.messages.isEmpty {
                try? await Task.sleep(for: .milliseconds(1200))
                isFollowing = false
                withAnimation { scrollPosition.scrollTo(edge: .top) }
            }
            #endif
            if style == .screen, ProcessInfo.processInfo.arguments.contains("-details") {
                try? await Task.sleep(for: .milliseconds(600))
                isShowingDetails = true
            }
        }
        // Presented from the panel itself, not from inside the bar, so they always open.
        .sheet(isPresented: $isEnteringOpenAIKey) {
            OpenAIKeySheet(models: $openAIModels, choice: $modelChoice)
        }
        .sheet(isPresented: $isPickingPage) {
            JotPagePicker(current: chosenPageID ?? pageID) { id in
                chosenPageID = id == pageID ? nil : id
                usesPage = true
            }
        }
        .fileImporter(isPresented: $isImportingPDF, allowedContentTypes: importsAudio ? [.audio, .movie] : [.pdf], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            if importsAudio {
                for url in urls.prefix(3) { transcribeFile(at: url) }
            } else {
                for url in urls.prefix(5) { attachPDF(at: url) }
            }
        }
        .photosPicker(isPresented: $isPickingPhotos, selection: $photoItems, maxSelectionCount: 10, matching: .images)
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            photoItems = []
            attachPhotos(items)
        }
        .alert("Dictation", isPresented: Binding(get: { dictation.problem != nil }, set: { if !$0 { dictation.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(dictation.problem ?? "")
        }
        .sheet(isPresented: $isShowingConversations) {
            ConversationsSheet()
                .onDisappear { followLatest() }
        }
        .onChange(of: assistant.isThinking) { wasThinking, isThinking in
            guard wasThinking, !isThinking, let last = assistant.messages.last, last.role == .jot else { return }
            if last.isError || last.wasStopped {
                showAfterglow(.sad)
            } else if !last.changes.isEmpty {
                showAfterglow(.happy)
            } else {
                Sounds.play(.reply)
            }
        }
        .onChange(of: assistant.changeCount) { old, new in
            if new > old { Sounds.play(.create) }
        }
        // Another conversation: nothing of this one is being edited any more.
        .onChange(of: assistant.conversationID) {
            editingID = nil
            // Another conversation opens on its newest words, like the first one did.
            isFollowing = true
            Task {
                await Task.yield()
                scrollToLatest()
            }
        }
        // A light tap in the hand when an answer is done.
        .jfFeedback(.jfSelect, trigger: assistant.isThinking) { wasThinking, isThinking in wasThinking && !isThinking }
        // A page Jot moved to the Trash can't stay open.
        .onChange(of: assistant.trashedPages) { _, ids in
            if !ids.isEmpty { appModel.leave(pageIDs: ids) }
        }
        // A question or permission appeared where the person types: keep it in view.
        .onChange(of: assistant.openRequest != nil) { _, isOpen in
            if isOpen {
                isFieldFocused = false
                followLatest()
            }
        }
        // Anything the person does, or Jot starting to work, keeps it awake.
        .onChange(of: draft) {
            savedDraft = draft
            noteActivity()
        }
        .onChange(of: isFieldFocused) { noteActivity() }
        .onChange(of: isPersonScrolling) { noteActivity() }
        .onChange(of: assistant.isThinking) { noteActivity() }
        .task {
            // OpenAI's models change: the list is brought up to date once a day.
            Task { await AssistantModelChoice.refreshIfStale() }
            if draft.isEmpty, !savedDraft.isEmpty { draft = savedDraft }
            // Opened after a long time away: Jot stretches and yawns.
            let away = Date.now.timeIntervalSince1970 - lastOpened
            if lastOpened > 0, away > 3600 { wake() }
            lastOpened = Date.now.timeIntervalSince1970
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !isNapping, !assistant.isThinking, !isFieldFocused,
                      Date.now.timeIntervalSince(lastActivity) > Self.napAfter else { continue }
                withAnimation(Theme.Motion.gentle) { isNapping = true }
            }
        }
        .onDisappear {
            lastOpened = Date.now.timeIntervalSince1970
            dictation.stop()
        }
    }

    private func noteActivity() {
        lastActivity = .now
        if isNapping {
            isNapping = false
            wake()
        }
    }

    /// Jot stretches, yawns and settles.
    private func wake() {
        wakeTask?.cancel()
        isWaking = true
        Sounds.play(.wake)
        wakeTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            isWaking = false
        }
    }

    /// What Jot's face shows: the real step it is on while it works, otherwise resting.
    private var catMood: JotCat.Mood {
        if let activity = assistant.activity {
            switch activity {
            case .thinking: return .thinking
            case .reading: return .reading
            case .creating, .writing: return .writing
            }
        }
        if isWaking { return .stretching }
        if isNapping { return .sleeping }
        return afterglow ?? .idle
    }

    // MARK: - Scrolling

    /// What decides where the bottom of the conversation is.
    private struct BottomEdge: Equatable {
        var container: CGFloat
        var inset: CGFloat
    }

    /// How far the last line is from resting just above the field.
    private static func distanceFromBottom(_ geometry: ScrollGeometry) -> CGFloat {
        let bottom = geometry.contentSize.height + geometry.contentInsets.bottom - geometry.containerSize.height
        return bottom - geometry.contentOffset.y
    }

    /// How far a swipe down travels before the keyboard goes: past a stray touch, well before a
    /// real scroll gets anywhere.
    static let keyboardSwipe: CGFloat = 28

    /// How far past the last line the conversation is pulled before letting go starts a new chat.
    static let pullForNewChat: CGFloat = 72

    /// The old conversation carries on upward, the way the finger sent it; the new one rises in.
    static var pullUpTransition: AnyTransition {
        .asymmetric(
            insertion: AnyTransition.opacity.combined(with: .offset(y: 48)),
            removal: AnyTransition.opacity.combined(with: .offset(y: -80)).combined(with: .scale(scale: 0.97, anchor: .top))
        )
        .animation(Theme.Motion.standard)
    }

    private static func isPersonScrolling(_ phase: ScrollPhase) -> Bool {
        phase == .tracking || phase == .interacting || phase == .decelerating
    }

    private func scrollToLatest() {
        if reduceMotion {
            scrollPosition.scrollTo(edge: .bottom)
        } else {
            withAnimation(Theme.Motion.quick) { scrollPosition.scrollTo(edge: .bottom) }
        }
    }

    private func followLatest() {
        isFollowing = true
        scrollToLatest()
    }

    /// The person's words rise from where the field is; Jot's answer settles in below them.
    private static let personTransition = AnyTransition.asymmetric(
        // Rises out of the field it was written in, settling as it goes.
        insertion: .opacity.combined(with: .scale(scale: 0.9, anchor: .bottomTrailing)).combined(with: .offset(y: 36)),
        removal: .opacity
    )
    private static let jotTransition = AnyTransition.asymmetric(
        insertion: .opacity.combined(with: .offset(y: 6)),
        removal: .opacity
    )

    private func showAfterglow(_ mood: JotCat.Mood) {
        afterglowTask?.cancel()
        afterglow = mood
        afterglowTask = Task {
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            afterglow = nil
        }
    }

    // MARK: - Header

    /// The conversation's name on a glass capsule in the middle, with what Jot is doing below
    /// it; tapping it opens the details. On the right, a new conversation. No bar and no fade
    /// behind it: the words scroll under the glass and stay readable.
    private var header: some View {
        HStack(spacing: Theme.Space.m) {
            if style == .screen {
                headerButton(glyph: .chevronLeft, label: "Back") { dismiss() }
            } else {
                // The conversations, in the drawer behind the chat.
                Button { appModel.isAssistantDrawerOpen.toggle() } label: {
                    Image(systemName: "text.alignleft")
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .tint(Theme.ink)
                .accessibilityLabel(Text("Conversations"))
            }
            Spacer(minLength: 0)
            Button { isShowingDetails = true } label: {
                nameCapsule
            }
            .buttonStyle(.pressable)
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text("Details"))
            Spacer(minLength: 0)
            ZStack {
                if style == .screen {
                    chatMenu
                } else if !assistant.messages.isEmpty {
                    headerButton(glyph: .plus, label: "New Conversation", action: startNewConversation)
                        .transition(AnyTransition.scale(scale: 0.6).combined(with: .opacity).jfMotion())
                }
            }
            .frame(width: Theme.Control.large, height: Theme.Control.large)
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.top, Theme.Space.m)
        .padding(.bottom, Theme.Space.s)
        // In the gap the pulled-down conversation leaves under the header.
        .overlay(alignment: .bottom) {
            pullHint.alignmentGuide(.bottom) { $0[.top] - Theme.Space.s }
        }
        .animation(Theme.Motion.standard, value: assistant.messages.isEmpty)
        .animation(Theme.Motion.quick, value: assistant.activity)
    }

    /// While the conversation is pulled down: a chevron that fills in as the pull nears the
    /// line, and turns into "Release to close" once letting go would close Jot.
    @ViewBuilder
    private var pullHint: some View {
        if appModel.usesTabs, style == .panel, pull > 8 {
            let progress = min(1, pull / Self.pullToClose)
            HStack(spacing: Theme.Space.xs) {
                ChatSymbol("chevron.down", size: Theme.Icon.s)
                if isPullArmed {
                    Text("Release to close")
                        .font(.jfLabel)
                        .transition(AnyTransition.opacity.combined(with: .scale(scale: 0.9)).jfMotion())
                }
            }
            .foregroundStyle(isPullArmed ? Theme.ink : Theme.graphite)
            .jfChipPadding()
            .glassEffect(.regular, in: .capsule)
            .opacity(progress)
            .scaleEffect(0.8 + 0.2 * progress)
            .animation(Theme.Motion.quick, value: isPullArmed)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// The conversation's name (or "Assistant"), and below it what the assistant is doing while it works, like
    /// "typing…" under a contact's name. The capsule grows to make room and shrinks back.
    private var nameCapsule: some View {
        nameContent
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.s)
            .frame(minHeight: 40)
            .glassEffect(.regular.interactive(), in: .capsule)
    }

    /// The conversation's name, and below it what the assistant is doing.
    private var nameContent: some View {
        VStack(spacing: 1) {
            // Only the name: a capsule on glass already says it opens something, and pinning
            // shows in the drawer.
            Text(assistant.conversationTitle ?? String(localized: "Assistant"))
                .font(.jfSecondary.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .contentTransition(.opacity)
                // As wide as the name, up to a limit where a long one ends in "…".
                .modifier(CappedWidth(max: 220))
            if let status = activityTitle {
                HStack(spacing: Theme.Space.xs) {
                    InkThinkingCube(size: 12)
                        .foregroundStyle(Theme.ink2)
                    Text(status)
                        .contentTransition(.opacity)
                        .modifier(Shimmer(isActive: !reduceMotion))
                }
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
                .transition(AnyTransition.opacity.combined(with: .offset(y: -4)).jfMotion())
            }
        }
        .lineLimit(1)
        .animation(Theme.Motion.standard, value: assistant.conversationTitle)
    }

    private var activityTitle: LocalizedStringResource? {
        switch assistant.activity {
        case .thinking: "Thinking"
        case .reading: "Reading"
        case .creating, .writing: "Writing"
        case nil: nil
        }
    }

    /// ☰: the conversations, in the drawer behind the chat. A bar button, at the system's size.
    private var drawerButton: some View {
        Button { appModel.isAssistantDrawerOpen.toggle() } label: {
            Label("Conversations", systemImage: "text.alignleft")
        }
        .accessibilityLabel(Text("Conversations"))
    }

    /// The chat's own menu, full screen: the same glass circle as the other header buttons.
    private var chatMenu: some View {
        Menu {
            Button(action: startNewConversation) { Label("New Conversation", systemImage: "plus") }
            if !assistant.messages.isEmpty {
                Button {
                    withAnimation(Theme.Motion.pop) { assistant.togglePin() }
                } label: {
                    Label(assistant.isPinned ? "Unpin" : "Pin", systemImage: "pin")
                }
            }
            Button { isShowingDetails = true } label: { Label("Details", systemImage: "info.circle") }
            if !assistant.messages.isEmpty {
                Divider()
                Button(role: .destructive) { isConfirmingDelete = true } label: {
                    Label("Delete Conversation", systemImage: "trash")
                }
            }
        } label: {
            // A bar button: the system gives it its size and glass.
            Label("More", systemImage: "ellipsis")
        }
        .disabled(assistant.isThinking)
        .accessibilityLabel(Text("More"))
        .confirmationDialog("Delete this conversation?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete Conversation", role: .destructive) {
                Sounds.delete()
                let id = assistant.conversationID
                dismiss()
                withAnimation { assistant.deleteConversation(id) }
            }
        }
    }

    private func headerButton(glyph: Glyph, label: LocalizedStringResource, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: Self.systemSymbol(for: glyph))
        }
        // The system's own glass button, at its own size, like the bars' buttons.
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .tint(Theme.ink)
        .accessibilityLabel(Text(label))
    }

    private static func systemSymbol(for glyph: Glyph) -> String {
        switch glyph {
        case .chevronLeft: "chevron.left"
        case .chevronDown: "chevron.down"
        case .close: "xmark"
        case .plus: "plus"
        default: "ellipsis"
        }
    }

    private func startNewConversation() {
        withAnimation(Theme.Motion.standard) { assistant.startNewConversation() }
        draft = ""
        editingID = nil
        chosenPageID = nil
        usesPage = true
    }

    /// Only a conversation with something in it, at rest, can be pulled into a new one.
    private var canPullForNewChat: Bool {
        !assistant.messages.isEmpty && !assistant.isThinking && assistant.openRequest == nil && editingID == nil
    }

    /// The pull let go past its line: the old conversation leaves upward, a new one rises in, and
    /// the field is ready to write in.
    private func startNewChatFromPull() {
        isNewChatFromPull = true
        newChatCount += 1
        Task {
            // The leaving transition is set before the conversation changes.
            await Task.yield()
            startNewConversation()
            try? await Task.sleep(for: .milliseconds(450))
            isNewChatFromPull = false
            isFieldFocused = true
        }
    }

    /// The next steps under the last answer, once it's done and nothing waits for the person.
    private var followUps: [String] {
        guard let last = assistant.messages.last, last.role == .jot, !last.isLive, !last.isError,
              !assistant.isThinking, assistant.openRequest == nil else { return [] }
        return FollowUps.split(last.text).followUps
    }

    // MARK: - Recent conversations

    /// The last few conversations, on the empty page, to pick one up again.
    private var recentConversations: some View {
        let recent = Array(assistant.conversations.prefix(3))
        return VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack {
                Text("Recent")
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                    .textCase(.uppercase)
                Spacer()
                if assistant.conversations.count > recent.count {
                    Button("See All") { isShowingConversations = true }
                        .font(.jfLabel)
                        .foregroundStyle(Theme.accent)
                        .buttonStyle(.pressable)
                }
            }
            VStack(spacing: 0) {
                ForEach(recent) { conversation in
                    Button {
                        withAnimation(Theme.Motion.standard) { assistant.openConversation(conversation.id) }
                        followLatest()
                    } label: {
                        ConversationRow(conversation: conversation)
                            .padding(.horizontal, Theme.Space.m)
                            .padding(.vertical, Theme.Space.s)
                    }
                    .buttonStyle(.pressableRow)
                    if conversation.id != recent.last?.id {
                        Divider().overlay(Theme.line).padding(.leading, Theme.Space.m)
                    }
                }
            }
            .jfCard(radius: Theme.Radius.card)
        }
    }

    // MARK: - Suggestions

    /// What to ask, as quiet rows like every other list in the app: with a document in the
    /// field, what to do with it; with a page, what to do with the page; otherwise the four
    /// made from what the person keeps (or the general ones for someone just starting).
    private var suggestions: some View {
        let rows: [SuggestionRows.Row]
        let heading: String
        if attachments.contains(where: \.isReady) {
            heading = String(localized: "Attached Document")
            rows = Self.documentActions.map {
                .init(title: String(localized: $0.label), symbol: $0.symbol, prompt: String(localized: $0.prompt))
            }
        } else if let page = contextPageID.flatMap({ _ in contextPage }) {
            heading = page.displayTitle
            rows = Self.quickActions.map {
                .init(title: String(localized: $0.label), symbol: $0.symbol, prompt: String(localized: $0.prompt))
            }
        } else {
            heading = String(localized: "Suggestions")
            rows = assistant.suggestions.map { .init(title: $0.title, symbol: $0.symbol, prompt: $0.prompt) }
        }
        return SuggestionRows(heading: heading, rows: rows) { send($0) }
            .frame(maxWidth: ChatInk.readingWidth)
            .animation(Theme.Motion.standard, value: rows)
    }

    /// The last conversation, one tap away from the empty page.
    @ViewBuilder
    private var continueRow: some View {
        if let last = assistant.conversations.first(where: { $0.id != assistant.conversationID }) {
            Button { assistant.openConversation(last.id) } label: {
                HStack(spacing: Theme.Space.m) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 15, weight: .regular))
                        .foregroundStyle(Theme.ink2)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Continue")
                            .font(.jfSecondary)
                            .foregroundStyle(Theme.graphite)
                        Text(verbatim: last.listedTitle)
                            .font(.jfBody)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                    }
                    Spacer(minLength: Theme.Space.s)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.graphite.opacity(0.7))
                }
                .padding(.vertical, Theme.Space.s)
                .contentShape(.rect)
            }
            .buttonStyle(.pressableRow)
            .disabled(assistant.isThinking)
            .frame(maxWidth: ChatInk.readingWidth)
        }
    }

    // MARK: - Quick actions

    /// What people most often ask about a page, one tap each: the button's name, and what it
    /// sends to Jot.
    private static let quickActions: [(label: LocalizedStringResource, symbol: String, prompt: LocalizedStringResource)] = [
        ("Review Page", "doc.text.magnifyingglass", "Review this page carefully and suggest corrections and improvements."),
        ("Summarize", "text.quote", "Summarize this page: the key ideas, short and clear."),
        ("Make a Plan", "calendar.badge.clock", "Make a plan for what this page is about: steps in order with dates, as to-dos. If you need a deadline, ask me first."),
        ("Quiz Me", "questionmark.circle", "Quiz me on this page."),
    ]

    /// For PDFs and photos in the field: what people most often want from a document.
    private static let documentActions: [(label: LocalizedStringResource, symbol: String, prompt: LocalizedStringResource)] = [
        ("Summarize", "text.quote", "Summarize the attached document: the key ideas, clear and well organized."),
        ("Study Guide", "book", "Make a study guide from the attached document in a new page: main topics, key ideas, definitions and review questions."),
        ("Quiz Me", "questionmark.circle", "Quiz me on the attached document."),
        ("Develop", "pencil.line", "Develop the topics of the attached document in writing, well structured and clear. If you need to know what it's for or how long, ask me first."),
    ]


    // MARK: - Input

    private var canSend: Bool {
        !assistant.isThinking && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isReadingAttachments
    }

    /// Something added is still being read: sending waits for it.
    private var isReadingAttachments: Bool {
        attachments.contains { !$0.isReady && !$0.failed }
    }

    /// The field, in Liquid Glass, floating over the conversation: the words scroll under it
    /// and soften. At rest it is one capsule (+, the words, the ink circle) lined up with the tab
    /// bar under it; writing in it opens it into a card with the tools. When the assistant waits
    /// on something (options, a form, a permission or a quiz) it grows upward and holds it.
    // The composer's pieces are type-erased on purpose. Their nested view types are deep enough
    // that resolving them at once overflowed the iPhone's 1 MB main-thread stack (the simulator's
    // is far larger, so it never showed there). AnyView cuts the chain into short links.
    private var inputBar: AnyView { AnyView(inputBarContent) }

    private var inputBarContent: some View {
        glassBar
        // Full screen its edges line up with the tab bar's, and it keeps a breath above it.
        .padding(.horizontal, style == .screen ? Self.screenInset : Theme.Space.m)
        .padding(.top, Theme.Space.s)
        .padding(.bottom, style == .screen ? Theme.Space.s : Theme.Space.m)
    }

    private var glassBar: some View {
        VStack(spacing: Theme.Space.s) {
            // What the assistant waits on, permissions included, as its own white card just
            // above the field, rising from it.
            if let request = assistant.openRequest {
                RequestPanel(request: request, quizAnswers: assistant.quizAnswers, onQuizAnswer: assistant.recordQuizAnswer, onReply: reply)
                    // A new question starts with its own empty state.
                    .id(request)
                    .transition(AnyTransition.opacity
                        .combined(with: .scale(scale: 0.94, anchor: .bottom))
                        .combined(with: .offset(y: 16)).jfMotion())
            }
            fieldGlass
        }
        .animation(Theme.Motion.standard, value: assistant.openRequest)
    }

    private var fieldGlass: some View {
        field
        // One piece of glass. Nothing inside it is glass: its buttons are bare symbols and one
        // ink circle.
        .glassEffect(.regular.tint(Theme.page.opacity(0.35)).interactive(),
                     in: .rect(cornerRadius: Self.barRadius, style: .continuous))
        .glassEffectID("field", in: composerSpace)
        // While the assistant works, the ring's watercolors go slowly round the edge.
        .overlay {
            if assistant.isThinking {
                ThinkingEdge(radius: Self.barRadius)
                    .transition(.asymmetric(
                        insertion: .opacity.animation(.easeOut(duration: 0.45)),
                        removal: .opacity.combined(with: .scale(scale: 1.04)).animation(.easeOut(duration: 0.7))
                    ))
            }
        }
        .animation(Theme.Motion.standard, value: assistant.openRequest)
        .animation(Theme.Motion.standard, value: isComposing)
    }

    /// Whether the field is open into its card: written in, holding something, or answering.
    private var isComposing: Bool {
        // While recording or transcribing, the capsule holds the voice instead of the words.
        if dictation.isRecordingKind { return false }
        return isFieldFocused || !draft.isEmpty || !attachments.isEmpty || editingID != nil
            || assistant.openRequest != nil || dictation.state == .listening
    }

    /// The field's words, which change while Jot waits on something.
    private var fieldPrompt: LocalizedStringKey {
        switch assistant.openRequest {
        case .question: return "Or write your answer"
        case .permission: return "Or ask for something else"
        case .quiz: return "Or write to end the quiz"
        case .review: return "Or ask for something else"
        case nil:
            // At rest, the page it will read is named right in the field.
            if !isComposing, usesPage, let page = contextPage { return "Ask about “\(page.displayTitle)”" }
            return "Ask anything"
        }
    }

    /// The page Jot looks at with the next message: one picked with +, else the open page,
    /// unless the person turned it off.
    private var contextPageID: UUID? {
        usesPage ? contextPage?.uuid : nil
    }

    private var contextPage: Page? {
        guard let id = chosenPageID ?? pageID,
              let page = PageRepository(context: modelContext).page(with: id), !page.isTrashed else { return nil }
        return page
    }

    /// At rest: +, the words and the ink circle on one line. Open: the words on top, and under
    /// them +, the model, quick actions and the page it will read, with the ink circle at the
    /// end. + and the circle glide between the two; the words never move out of their place,
    /// so typing is never interrupted.
    private var field: AnyView { AnyView(fieldContent) }

    private var fieldContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            if editingID != nil {
                editingLine
                    .transition(AnyTransition.opacity.combined(with: .move(edge: .bottom)).jfMotion())
            }
            if !attachments.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: Theme.Space.s) {
                        ForEach(attachments) { attachment in
                            PendingAttachmentChip(attachment: attachment) { removeAttachment(attachment.id) }
                                .transition(AnyTransition.scale(scale: 0.9).combined(with: .opacity).jfMotion())
                        }
                    }
                    .padding(.horizontal, Theme.Space.m)
                }
                .scrollIndicators(.hidden)
                .padding(.top, Theme.Space.m)
                .animation(Theme.Motion.standard, value: attachments)
            }
            HStack(alignment: .center, spacing: 0) {
                if dictation.isRecordingKind {
                    discardButton
                        .padding(.leading, Self.inset)
                        .transition(AnyTransition.scale(scale: 0.6).combined(with: .opacity).jfMotion())
                } else if !isComposing {
                    addMenu
                        .matchedGeometryEffect(id: "add", in: composerSpace)
                        .padding(.leading, Self.inset)
                }
                if dictation.isRecordingKind {
                    recordingStrip
                } else {
                    textField
                }
                if !isComposing {
                    primaryButton
                        .matchedGeometryEffect(id: "primary", in: composerSpace)
                        .padding(.trailing, Self.inset)
                }
            }
            if isComposing {
                HStack(spacing: Theme.Space.xxs) {
                    addMenu
                        .matchedGeometryEffect(id: "add", in: composerSpace)
                    modelMenu
                        .transition(AnyTransition.opacity.combined(with: .offset(y: 8))
                            .animation(Theme.Motion.standard.delay(0.05)))
                    if let page = contextPage, usesPage {
                        pageChip(page)
                            .padding(.leading, Theme.Space.xs)
                            .transition(AnyTransition.scale(scale: 0.85, anchor: .leading).combined(with: .opacity).jfMotion())
                    }
                    Spacer(minLength: 0)
                    primaryButton
                        .matchedGeometryEffect(id: "primary", in: composerSpace)
                }
                .padding(.horizontal, Self.inset)
                .padding(.bottom, Self.inset)
            }
        }
        .buttonStyle(.pressable)
        .animation(Theme.Motion.pop, value: contextPage?.uuid)
        .animation(Theme.Motion.quick, value: usesPage)
        .animation(Theme.Motion.standard, value: dictation.isRecordingKind)
    }

    /// The words. Kept as their own piece so the field's type stays shallow.
    private var textField: AnyView { AnyView(textFieldContent) }

    private var textFieldContent: some View {
                TextField(dictation.state == .listening ? "Listening…" : fieldPrompt, text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.jfBody)
                    .lineLimit(isComposing ? 1...6 : 1...1)
                    .focused($isFieldFocused)
                    .onSubmit { send(draft) }
                    .padding(.horizontal, isComposing ? Theme.Space.l : Theme.Space.xs)
                    .padding(.top, isComposing ? Theme.Space.l : 0)
                    .padding(.bottom, isComposing ? Theme.Space.s : 0)
                    .frame(minHeight: isComposing ? nil : Self.restHeight)
    }

    /// While recording: the voice as it comes, and the time; then the sweep while it is transcribed.
    private var recordingStrip: AnyView {
        AnyView(
            RecordingStrip(levels: dictation.levels, elapsed: dictation.elapsed,
                           isTranscribing: dictation.state == .transcribing, progress: dictation.progress)
                .padding(.horizontal, Theme.Space.xs)
                .frame(minHeight: Self.restHeight)
                .transition(AnyTransition.opacity.combined(with: .scale(scale: 0.96, anchor: .trailing)).jfMotion())
        )
    }

    /// ✕ while recording: throws the recording away. While transcribing, stops waiting for it.
    private var discardButton: AnyView {
        AnyView(
            Button { dictation.cancelRecording() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(Theme.ink2)
                    .frame(width: Self.buttonSize, height: Self.buttonSize)
                    .contentShape(.circle)
            }
            .jfFeedback(.jfSelect, trigger: dictation.state == .idle)
            .accessibilityLabel(dictation.state == .transcribing ? Text("Cancel") : Text("Discard Recording"))
        )
    }

    /// + : a page to look at, a PDF or photos.
    private var addMenu: AnyView { AnyView(addMenuContent) }

    private var addMenuContent: some View {
        Menu {
            if let page = contextPage, !usesPage {
                Button { usesPage = true } label: { Label { Text(verbatim: page.displayTitle) } icon: { ChatSymbol("doc.text") } }
            }
            Button { isPickingPage = true } label: { Label("Choose a Page", systemImage: "doc.text") }
            Button { importsAudio = false; isImportingPDF = true } label: { Label("Attach PDF", systemImage: "paperclip") }
            Button { isPickingPhotos = true } label: { Label("Attach Photos", systemImage: "photo") }
            Button {
                // Transcribing takes the owner's OpenAI key: without it, the key sheet first.
                if AITranscription.isAvailable {
                    importsAudio = true
                    isImportingPDF = true
                } else {
                    isEnteringOpenAIKey = true
                }
            } label: { Label("Transcribe Audio", systemImage: "waveform") }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(Theme.ink2)
                .frame(width: Self.buttonSize, height: Self.buttonSize)
                .contentShape(.circle)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .accessibilityLabel(Text("Add"))
    }

    /// Which model answers: Jotfolk's (the bulb), or one of OpenAI's current models with the
    /// owner's key (OpenAI's own mark), named the way OpenAI writes them.
    private var modelMenu: AnyView { AnyView(modelMenuContent) }

    /// The OpenAI models in the picker, cleaned of old and special ones even before the list
    /// is next refreshed.
    private var pickableModels: [String] {
        AssistantModelChoice.chatModels(openAIModels.split(separator: "\n").map(String.init))
    }

    private var modelMenuContent: some View {
        Menu {
            Picker(selection: $modelChoice) {
                Label { Text(verbatim: "Jotfolk") } icon: { Image(systemName: "lightbulb") }
                    .tag("")
                if !pickableModels.isEmpty {
                    Section("OpenAI") {
                        ForEach(pickableModels, id: \.self) { model in
                            Label { Text(verbatim: AssistantModelChoice.displayName(model)) } icon: { Image("OpenAIMark") }
                                .tag(model)
                        }
                    }
                }
            } label: { EmptyView() }
            .pickerStyle(.inline)
            Divider()
            Button { isEnteringOpenAIKey = true } label: {
                Label(openAIModels.isEmpty ? "Add OpenAI Key…" : "OpenAI Key…", systemImage: "key")
            }
        } label: {
            HStack(spacing: 6) {
                ModelMark(isOpenAI: !modelChoice.isEmpty)
                Text(verbatim: modelChoice.isEmpty ? "Jotfolk" : AssistantModelChoice.displayName(modelChoice))
                    .font(.jfLabel.weight(.medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.graphite)
            }
            .foregroundStyle(Theme.ink2)
            .padding(.horizontal, Theme.Space.s)
            .frame(minHeight: Self.buttonSize)
            // As wide as its name, so it sits right after +.
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(.rect)
            .animation(Theme.Motion.quick, value: modelChoice)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .accessibilityLabel(Text("Model"))
        .accessibilityValue(Text(verbatim: modelChoice.isEmpty ? "Jotfolk" : AssistantModelChoice.displayName(modelChoice)))
    }

    /// Over the words while the last question is being changed: sending replaces it and the
    /// answer under it.
    private var editingLine: AnyView { AnyView(editingLineContent) }

    private var editingLineContent: some View {
        HStack(spacing: Theme.Space.xs) {
            ChatSymbol("pencil", size: Theme.Icon.s, weight: .medium)
            Text("Editing your message")
            Spacer(minLength: Theme.Space.s)
            Button("Cancel", action: cancelEditing)
                .foregroundStyle(Theme.ink2)
                .buttonStyle(.pressable)
        }
        .font(.jfLabel)
        .foregroundStyle(Theme.graphite)
        .padding(.horizontal, Theme.Space.l)
        .padding(.top, Theme.Space.m)
    }

    /// The page the assistant will read with the message. A tap turns it off and on.
    private func pageChip(_ page: Page) -> some View {
        Button {
            usesPage = false
        } label: {
            HStack(spacing: Theme.Space.xs) {
                PageGlyph(page: page, size: Theme.Icon.s)
                Text(page.displayTitle)
                    .font(.jfLabel.weight(.medium))
                    .lineLimit(1)
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.accent.opacity(0.6))
            }
            .foregroundStyle(Theme.accent)
            .padding(.leading, Theme.Space.s + 2)
            .padding(.trailing, Theme.Space.s)
            .frame(height: 30)
            .frame(maxWidth: 150)
            .background(Theme.accent.opacity(0.08), in: .capsule)
            .contentShape(.capsule)
        }
        .jfFeedback(.jfSelect, trigger: usesPage)
        .accessibilityLabel(Text(page.displayTitle))
        .accessibilityValue(usesPage ? Text("Read by the assistant") : Text("Off"))
    }

    /// What the ink circle does now.
    private enum Primary: Equatable { case stop, listening, finish, transcribing, send, dictate }

    private var primary: Primary {
        if dictation.state == .transcribing { return .transcribing }
        if dictation.state == .recording { return .finish }
        if assistant.isThinking { return .stop }
        if dictation.state == .listening { return .listening }
        if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .send }
        return .dictate
    }

    /// One ink circle: the microphone while nothing is typed, send once there are words, the
    /// moving bars of your voice while listening, and stop while an answer comes.
    private var primaryButton: AnyView { AnyView(primaryButtonContent) }

    private var primaryButtonContent: some View {
        Button {
            switch primary {
            case .stop: assistant.stop()
            case .listening: dictation.stop()
            case .finish: dictation.finishRecording()
            case .transcribing: break
            case .send: send(draft)
            case .dictate:
                if AITranscription.isAvailable {
                    // With the owner's key: recorded, then transcribed with AI.
                    isFieldFocused = false
                    Task { await dictation.record(done: received) }
                } else {
                    let base = draft
                    Task { await dictation.start(after: base) { draft = $0 } }
                }
            }
        } label: {
            ZStack {
                if primary == .listening {
                    VoiceBars(level: dictation.level)
                        .foregroundStyle(Theme.onAccent)
                        .transition(AnyTransition.scale(scale: 0.5).combined(with: .opacity).jfMotion())
                } else if primary == .transcribing {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Theme.onAccent)
                        .transition(AnyTransition.scale(scale: 0.5).combined(with: .opacity).jfMotion())
                } else {
                    // One symbol that turns into the next: the microphone, the arrow, the stop.
                    Image(systemName: primarySymbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(primary == .dictate ? Theme.accent : Theme.onAccent)
                        .opacity(primary == .dictate && dictation.state == .starting ? 0.5 : 1)
                        .contentTransition(.symbolEffect(.replace.magic(fallback: .replace.downUp)))
                        .transition(AnyTransition.scale(scale: 0.5).combined(with: .opacity).jfMotion())
                }
            }
            .frame(width: Self.primarySize, height: Self.primarySize)
            // At rest, the microphone on the accent's light tint; once there are words to send,
            // listening or answering, the full accent with white on it.
            .background(primaryFill, in: .circle)
            .contentShape(.circle)
            .animation(Theme.Motion.pop, value: primary)
            .animation(Theme.Motion.quick, value: canSend)
        }
        .disabled((primary == .send && !canSend) || primary == .transcribing)
        .keyboardShortcut(primary == .stop ? KeyboardShortcut(.escape, modifiers: []) : KeyboardShortcut(.return, modifiers: .command))
        .jfFeedback(.jfSelect, trigger: dictation.state == .listening || dictation.state == .recording)
        .accessibilityLabel(primaryLabel)
    }

    private var primaryFill: Color {
        switch primary {
        case .dictate: Theme.accentTint
        case .send: Theme.accent.opacity(canSend ? 1 : 0.35)
        case .stop, .listening, .finish: Theme.accent
        case .transcribing: Theme.accent.opacity(0.55)
        }
    }

    private var primarySymbol: String {
        switch primary {
        case .stop: "stop.fill"
        case .send: "arrow.up"
        case .finish: "checkmark"
        case .transcribing: "ellipsis"
        case .listening, .dictate: "mic"
        }
    }

    private var primaryLabel: Text {
        switch primary {
        case .stop: Text("Stop")
        case .listening: Text("Stop Dictation")
        case .finish: Text("Finish and Transcribe")
        case .transcribing: Text("Transcribing")
        case .send: Text("Send")
        case .dictate: Text("Dictate")
        }
    }


    /// Only while the person has scrolled away from the newest line, never on an empty page.
    private var showsJumpToLatest: Bool {
        !isFollowing && !isAtBottom && !assistant.messages.isEmpty
    }

    /// The system's glass button at its own size, like the bars' buttons: nothing drawn by hand.
    private var jumpToLatestButton: some View {
        Button(action: followLatest) {
            Image(systemName: "arrow.down")
                .symbolEffect(.bounce.down, value: assistant.messages.count)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .tint(Theme.ink)
        .jfFeedback(.jfSelect, trigger: isFollowing) { _, following in following }
        .accessibilityLabel(Text("Jump to Latest"))
    }

    /// Every button in the field takes the same square as the ink circle, so + and the circle
    /// mirror each other at rest.
    private static let buttonSize: CGFloat = 40
    private static let primarySize: CGFloat = 40
    private static let inset: CGFloat = 6
    /// The field at rest: the circle with the same margin all round.
    private static let restHeight: CGFloat = primarySize + inset * 2
    /// Half the resting height: a capsule at rest that becomes a card with the same corners.
    private static let barRadius: CGFloat = restHeight / 2
    /// Full screen, the tab bar's own margin, so the field and the bar line up.
    private static let screenInset: CGFloat = 20
    /// Between the field and the jump button floating above it.
    private static let jumpGap: CGFloat = 14

    // MARK: - Actions

    private func send(_ text: String) {
        guard !assistant.isThinking, !isReadingAttachments, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        dictation.stop()
        let attached = attachments.compactMap(\.document)
        if let id = editingID, id == assistant.revisableQuestionID, attached.isEmpty {
            assistant.revise(id, to: text, openPageID: contextPageID, context: modelContext)
        } else {
            assistant.send(text, attaching: attached, openPageID: contextPageID, context: modelContext)
        }
        withAnimation(Theme.Motion.quick) { attachments = [] }
        editingID = nil
        draft = ""
        sendCount += 1
        Sounds.play(.send)
        followLatest()
    }

    // MARK: Attachments

    private func attachPDF(at url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), DocumentReader.isPDF(data) else { return }
        read(data, name: url.deletingPathExtension().lastPathComponent, kind: .pdf)
    }

    private func attachPhotos(_ items: [PhotosPickerItem]) {
        let base = String(localized: "Photo")
        Task {
            for (index, item) in items.enumerated() {
                guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
                read(data, name: items.count > 1 ? "\(base) \(index + 1)" : base, kind: .photo)
            }
        }
    }

    /// Adds a file to the field and reads it on the device; send waits until it is read.
    private func read(_ data: Data, name: String, kind: JotDocument.Kind) {
        let pending = PendingAttachment(name: name, kind: kind)
        let id = pending.id
        withAnimation(Theme.Motion.standard) { attachments.append(pending) }
        isFieldFocused = true
        Task {
            let document = await DocumentReader.read(data, name: name, kind: kind) { done, total in
                if let index = attachments.firstIndex(where: { $0.id == id }) { attachments[index].progress = (done, total) }
            }
            guard let index = attachments.firstIndex(where: { $0.id == id }) else { return }
            if document.isEmpty {
                attachments[index].failed = true
            } else {
                attachments[index].document = document
            }
        }
    }

    /// Longer than this, a transcript comes as an attachment rather than words in the field.
    private static let fieldTranscriptLimit = 1_500

    /// Words from a recording: a short one goes into the field to read and send; a long one,
    /// like a class, becomes a transcript attached to the next message.
    private func received(_ transcript: AITranscription.Transcript) {
        let text = transcript.text
        if text.count <= Self.fieldTranscriptLimit {
            let base = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            draft = base.isEmpty ? text : base + " " + text
        } else {
            let name = String(localized: "Recording · \(Date.now.formatted(date: .omitted, time: .shortened))")
            var pending = PendingAttachment(name: name, kind: .audio)
            pending.document = JotDocument.transcript(text, name: name, seconds: transcript.seconds, id: pending.id)
            withAnimation(Theme.Motion.standard) { attachments.append(pending) }
        }
        isFieldFocused = true
    }

    /// An audio or video file from Files: copied while it can be read, then transcribed into
    /// an attachment.
    private func transcribeFile(at url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent("import-\(UUID().uuidString)")
            .appendingPathExtension(url.pathExtension)
        let copied = (try? FileManager.default.copyItem(at: url, to: copy)) != nil
        if access { url.stopAccessingSecurityScopedResource() }
        guard copied else { return }
        let pending = PendingAttachment(name: url.deletingPathExtension().lastPathComponent, kind: .audio)
        let id = pending.id
        let name = pending.name
        withAnimation(Theme.Motion.standard) { attachments.append(pending) }
        Task {
            do {
                let transcript = try await AITranscription.transcribe(copy) { share in
                    Task { @MainActor in
                        if let index = attachments.firstIndex(where: { $0.id == id }) {
                            attachments[index].progress = (Int(share * 100), 100)
                        }
                    }
                }
                try? FileManager.default.removeItem(at: copy)
                guard let index = attachments.firstIndex(where: { $0.id == id }) else { return }
                attachments[index].document = JotDocument.transcript(transcript.text, name: name, seconds: transcript.seconds, id: id)
            } catch {
                try? FileManager.default.removeItem(at: copy)
                guard let index = attachments.firstIndex(where: { $0.id == id }) else { return }
                attachments[index].problem = (error as? LocalizedError)?.errorDescription
                attachments[index].failed = true
            }
        }
    }

    private func removeAttachment(_ id: UUID) {
        withAnimation(Theme.Motion.quick) { attachments.removeAll { $0.id == id } }
    }

    /// Puts a question back in the field. The last one is changed in place: sending it replaces
    /// it and Jot's answer. An older one is just copied, to send again as a new question.
    private func edit(_ message: AssistantModel.Message) {
        withAnimation(Theme.Motion.quick) {
            editingID = message.id == assistant.revisableQuestionID ? message.id : nil
        }
        draft = message.text
        isFieldFocused = true
    }

    private func cancelEditing() {
        withAnimation(Theme.Motion.quick) { editingID = nil }
        draft = ""
    }

    /// Another answer to the last question, in place of this one.
    private func answerAgain() {
        guard let id = assistant.revisableQuestionID else { return }
        assistant.revise(id, openPageID: contextPageID, context: modelContext)
        sendCount += 1
        followLatest()
    }

    private func retry() {
        assistant.retry(openPageID: contextPageID, context: modelContext)
        followLatest()
    }

    /// Answers what Jot waits on: an option, the form, or the permission.
    private func reply(_ reply: AssistantModel.RequestReply) {
        assistant.respond(reply, openPageID: contextPageID, context: modelContext)
        sendCount += 1
        Sounds.play(.send)
        followLatest()
    }

    /// The answer as a new page, its headings, lists, tables and code as blocks, then opens it.
    private func saveAsPage(_ message: AssistantModel.Message) {
        let text = FollowUps.split(message.text).text
        var blocks: [JSONValue] = []
        for block in AnswerBlock.parse(text) {
            switch block {
            case .paragraph(let words): blocks.append(["type": "paragraph", "text": .string(words)])
            case .heading(let words): blocks.append(["type": "heading2", "text": .string(words)])
            case .bullet(let words, _): blocks.append(["type": "bulleted", "text": .string(words)])
            case .numbered(_, let words): blocks.append(["type": "numbered", "text": .string(words)])
            case .quote(let words): blocks.append(["type": "quote", "text": .string(words)])
            case .table(let table): blocks.append(["type": "table", "text": .string(table.markdown)])
            case .code(let code, let language):
                var item: [String: JSONValue] = ["type": "code", "text": .string(code)]
                if let language { item["language"] = .string(language) }
                blocks.append(.object(item))
            case .rule: break
            }
        }
        guard !blocks.isEmpty else { return }
        let title = assistant.conversationTitle ?? String(localized: "From the Assistant")
        let tools = AssistantTools(repository: PageRepository(context: modelContext), edits: EditSession())
        let outcome = tools.run("create_page", ["title": .string(title), "blocks": .array(blocks)])
        try? modelContext.save()
        guard let id = outcome.response["created_page_id"]?.stringValue.flatMap(UUID.init(uuidString:)) else { return }
        Sounds.play(.create)
        open(id)
    }

    private func open(_ pageID: UUID) {
        guard let page = PageRepository(context: modelContext).page(with: pageID), !page.isTrashed else { return }
        if appModel.usesTabs, style == .panel { dismiss() }
        appModel.open(page)
    }

    private func undo(_ change: AssistantChange) {
        withAnimation {
            let removed = assistant.undo(change, context: modelContext)
            if !removed.isEmpty { appModel.leave(pageIDs: removed) }
        }
    }
}

// MARK: - Messages

private struct MessageView: View, Equatable {
    let message: AssistantModel.Message
    var canRetry = false
    let onOpen: (UUID) -> Void
    let onUndo: (AssistantChange) -> Void
    var onRetry: () -> Void = {}
    var onEdit: (AssistantModel.Message) -> Void = { _ in }
    /// The last answer, when it can be asked for again: it left nothing in the pages.
    var canAnswerAgain = false
    var onAnswerAgain: () -> Void = {}
    var onSaveCards: () -> Void = {}
    /// Keeps the answer as a new page.
    var onSaveAsPage: () -> Void = {}
    /// Whether a finished quiz can be run again now, and how.
    var canPractice = false
    var onPractice: (_ onlyMissed: Bool) -> Void = { _ in }
    /// Which of this message's cards were undone.
    var undone: Set<UUID> = []
    /// Whether the steps of a finished answer are open under its header.
    @State private var showsSteps = false
    /// Whether the pages it read are open under its header.
    /// Open from the start for screenshots (`-showSources`).
    @State private var showsSources = ProcessInfo.processInfo.arguments.contains("-showSources")

    /// What it shows; the actions never change what is drawn.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.message == rhs.message && lhs.canRetry == rhs.canRetry && lhs.undone == rhs.undone
            && lhs.canPractice == rhs.canPractice && lhs.canAnswerAgain == rhs.canAnswerAgain
    }

    var body: some View {
        Group {
            switch message.role {
            case .person: person
            case .jot: jot
            }
        }
        // One comfortable column on wide windows (iPad, Mac); the phone is narrower anyway.
        .frame(maxWidth: ChatInk.readingWidth, alignment: message.role == .person ? .trailing : .leading)
        .frame(maxWidth: .infinity)
    }

    private var person: some View {
        VStack(alignment: .trailing, spacing: Theme.Space.xs) {
            if !message.attachments.isEmpty {
                SentAttachments(attachments: message.attachments)
            }
            PersonBubble(text: message.text, onEdit: { onEdit(message) })
            LinkPreviews(text: message.text)
        }
    }

    private var jot: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            // Started, and nothing to show yet: the thinking cube, in paint, until the first step
            // or word.
            if isWaitingForFirstWord {
                JotThinking()
                    .transition(AnyTransition.opacity.combined(with: .offset(y: 4)).jfMotion())
            }
            // While Jot works its steps lead; once done they fold into the line under the answer.
            if !message.steps.isEmpty, message.isLive {
                StepsView(steps: message.steps, startedAt: message.startedAt)
                    .transition(AnyTransition.opacity.combined(with: .offset(y: -4)).jfMotion())
            }
            // Done: a quiet header, "Answer ▸ | Sources 3", that opens what it did and read.
            if showsHeader {
                answerHeader
                    .transition(.opacity)
            }
            if let plan = message.plan {
                PlanCard(plan: plan, isLive: message.isLive)
                    .transition(.opacity)
            }
            // What it made, one card each as it goes, close together. Its words come after
            // them, so what it says (above all its last words) is always at the end, by the
            // field, and never lost between the cards.
            if !message.changes.isEmpty || !message.projectReviews.isEmpty || !message.images.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ForEach(message.changes) { change in
                        ChangeCard(
                            change: change,
                            isUndone: undone.contains(change.id),
                            isFresh: message.isLive,
                            onOpen: { onOpen(change.pageID) },
                            onUndo: { onUndo(change) }
                        )
                        .transition(AnyTransition.opacity.combined(with: .scale(scale: 0.97, anchor: .top)).combined(with: .offset(y: 6)).jfMotion())
                    }
                    ForEach(message.projectReviews) { review in
                        ProjectReviewCard(review: review, messageID: message.id, isLive: message.isLive)
                    }
                    ForEach(message.images) { image in
                        GeneratedImageCard(image: image, onOpen: onOpen)
                    }
                }
            }
            if !message.text.isEmpty {
                JotText(text: FollowUps.visible(message.text), isError: message.isError, isLive: message.isLive)
                    // Something went wrong: the words sit on a pale wash of peach instead of
                    // loose on the page, so the answer reads as a note, not as an answer.
                    .padding(message.isError ? Theme.Space.m : 0)
                    .background {
                        if message.isError {
                            RoundedRectangle(cornerRadius: Theme.Radius.control + 2, style: .continuous)
                                .fill(InkPaint.peach.fill.opacity(0.16))
                        }
                    }
            }
            // Once it's done, the app's own count of what it made, under its words.
            if !message.isLive, message.changes.filter({ !undone.contains($0.id) }).count >= 2 {
                WorkRecordLine(changes: message.changes.filter { !undone.contains($0.id) })
                    .transition(.opacity)
            }
            if let request = message.request {
                RequestRecord(
                    request: request,
                    outcome: message.outcome,
                    reviewAccepted: message.reviewAccepted,
                    studyResult: message.studyResult,
                    studySaved: message.studySaved,
                    isPractice: message.isPractice,
                    canPractice: canPractice,
                    onSaveCards: onSaveCards,
                    onPractice: onPractice,
                    onOpen: onOpen
                )
                    .transition(.opacity)
            }
            if message.wasCut {
                Label {
                    Text("This answer was cut short because it started repeating itself.")
                } icon: {
                    ChatSymbol("scissors", size: Theme.Icon.s)
                }
                .font(.jfLabel)
                .foregroundStyle(Theme.graphite)
            }
            if message.wasStopped || canRetry {
                stopLine
            }
            if showsFooter {
                footer
                    .transition(AnyTransition.opacity.combined(with: .offset(y: 4)).jfMotion())
            }
        }
        .animation(Theme.Motion.standard, value: message.changes.count)
        .animation(Theme.Motion.standard, value: message.images.count)
        .animation(Theme.Motion.standard, value: message.isLive)
        .animation(Theme.Motion.quick, value: isWaitingForFirstWord)
        .animation(Theme.Motion.quick, value: canRetry)
    }

    /// Jot has started but has nothing to show yet: no step, plan, word or question.
    private var isWaitingForFirstWord: Bool {
        message.isLive && message.text.isEmpty && message.steps.isEmpty && message.plan == nil
            && message.request == nil && message.changes.isEmpty && message.images.isEmpty
    }

    /// The answer finished a moment ago (not one scrolled back into view): what arrives under it
    /// comes in one by one.
    private var isJustFinished: Bool {
        guard !message.isLive, let finished = message.finishedAt else { return false }
        return Date.now.timeIntervalSince(finished) < 3
    }

    /// One quiet line under a finished answer.
    private var showsFooter: Bool {
        !message.isLive && ((!message.isError && !message.text.isEmpty) || !message.steps.isEmpty)
    }

    /// "Stopped", and Try Again on the last answer when it can run again.
    private var stopLine: some View {
        HStack(spacing: Theme.Space.m) {
            if message.wasStopped {
                HStack(spacing: Theme.Space.xs + 2) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(Theme.graphite)
                        .frame(width: 9, height: 9)
                    Text("Stopped")
                }
                .foregroundStyle(Theme.graphite)
                .accessibilityElement(children: .combine)
            }
            if canRetry {
                Button(action: onRetry) {
                    HStack(spacing: Theme.Space.xs) {
                        ChatSymbol("arrow.clockwise", size: Theme.Icon.s, weight: .medium)
                        Text("Try Again")
                    }
                    .font(.jfLabel.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, Theme.Space.m)
                    .frame(height: 28)
                    .background(Theme.accent.opacity(0.1), in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(.pressable)
                .transition(AnyTransition.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)).jfMotion())
            }
        }
        .font(.jfLabel)
    }

    /// Under the answer: Jot's mark, Copy, Share and Answer Again as quiet icons, and on the
    /// right how much Jot did, which opens its steps below.
    private var footer: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.xxs) {
                if !message.isError, !message.text.isEmpty {
                    CopyButton(text: message.text)
                        .chatArrival(1, isOn: isJustFinished)
                    ShareLink(item: BackgroundAnswer.plainText(of: message.text)) {
                        AnswerIconLabel(symbol: "square.and.arrow.up")
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Share"))
                    .chatArrival(2, isOn: isJustFinished)
                    Button(action: onSaveAsPage) {
                        AnswerIconLabel(symbol: "doc.text")
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Save as Page"))
                    .help(Text("Save as Page"))
                    .chatArrival(3, isOn: isJustFinished)
                }
                if canAnswerAgain, !canRetry {
                    Button(action: onAnswerAgain) {
                        AnswerIconLabel(symbol: "arrow.clockwise")
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(Text("Answer Again"))
                    .accessibilityHint(Text("Replaces this answer with a new one"))
                    .chatArrival(3, isOn: isJustFinished)
                }
                Spacer(minLength: Theme.Space.s)
            }
            // The icons sit in 32-point squares: pulled back so the first glyph lines up with
            // the answer's left edge.
            .padding(.leading, -8)
        }
    }

    private var showsHeader: Bool {
        !message.isLive && (!message.steps.isEmpty || hasSources)
    }

    private var hasSources: Bool { !message.sources.isEmpty || !message.webSources.isEmpty }

    /// "Answer ▸" opens the steps it took (with how long and how much); "Sources 3" opens the
    /// pages it read. Closed, it's one quiet line over the words.
    private var answerHeader: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.m) {
                if !message.steps.isEmpty {
                    Button { showsSteps.toggle() } label: {
                        HStack(spacing: Theme.Space.xs) {
                            Text("Answer")
                                .font(.jfSecondary.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Theme.graphite)
                                .rotationEffect(.degrees(showsSteps ? 90 : 0))
                        }
                        .frame(minHeight: 28)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityValue(showsSteps ? Text("Expanded") : Text("Collapsed"))
                }
                if !message.steps.isEmpty, hasSources {
                    Rectangle().fill(Theme.line).frame(width: 1, height: 18)
                }
                if hasSources {
                    Button { showsSources.toggle() } label: {
                        HStack(spacing: Theme.Space.xs) {
                            Image(systemName: message.sources.isEmpty ? "globe" : "doc.text.magnifyingglass")
                                .font(.system(size: 13))
                            Text("Sources")
                                .font(.jfSecondary)
                            Text(verbatim: "\(message.sources.count + message.webSources.count)")
                                .font(.jfLabel.monospacedDigit())
                                .padding(.horizontal, 5)
                                .background(Theme.paper, in: .rect(cornerRadius: 4))
                        }
                        .foregroundStyle(showsSources ? Theme.ink : Theme.graphite)
                        .frame(minHeight: 28)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityValue(showsSources ? Text("Expanded") : Text("Collapsed"))
                }
                Spacer(minLength: Theme.Space.s)
                // When it answered: a conversation picked up later reads in order.
                if let finished = message.finishedAt {
                    Text(finished, format: Calendar.current.isDateInToday(finished)
                         ? .dateTime.hour().minute() : .dateTime.day().month(.abbreviated).hour().minute())
                        .font(.jfLabel.monospacedDigit())
                        .foregroundStyle(Theme.graphite.opacity(0.8))
                }
            }
            if showsSteps, !message.steps.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    Text(stepsLine)
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                    StepsView(steps: message.steps)
                }
                .padding(.bottom, Theme.Space.xs)
                .transition(AnyTransition.opacity.combined(with: .offset(y: -4)).jfMotion())
            }
            if showsSources {
                VStack(alignment: .leading, spacing: 0) {
                    SourceLinks(ids: message.sources, onOpen: onOpen, animatesIn: true)
                    if !message.webSources.isEmpty {
                        WebSourceLinks(sources: message.webSources, animatesIn: true)
                    }
                }
                .transition(AnyTransition.opacity.combined(with: .offset(y: -4)).jfMotion())
            }
        }
        .animation(Theme.Motion.quick, value: showsSteps)
        .animation(Theme.Motion.quick, value: showsSources)
        .jfFeedback(.jfSelect, trigger: showsSteps)
        .jfFeedback(.jfSelect, trigger: showsSources)
    }

    /// "3 steps · 4s · 1.2K tokens".
    private var stepsLine: String {
        var parts = [message.steps.count == 1 ? String(localized: "1 step") : String(localized: "\(message.steps.count) steps")]
        if let duration { parts.append(duration.formatted(.units(allowed: [.minutes, .seconds], width: .narrow))) }
        if let usage = message.usage, !usage.isEmpty { parts.append(usage.shortDescription) }
        return parts.joined(separator: " · ")
    }

    /// How long Jot took, once it is done.
    private var duration: Duration? {
        guard let start = message.startedAt, let end = message.finishedAt else { return nil }
        return .seconds(max(1, Int(end.timeIntervalSince(start).rounded())))
    }
}

/// "For you to continue": the next things to ask, as quiet rows with hairlines between them.
/// A tap sends one.
private struct FollowUpsList: View {
    let items: [String]
    let onSend: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s) {
                Image(systemName: "arrow.turn.down.right")
                    .font(.system(size: 13, weight: .medium))
                Text("For you to continue")
                    .font(.jfSecondary)
            }
            .foregroundStyle(Theme.graphite)
            .padding(.bottom, Theme.Space.s)
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 {
                    Rectangle().fill(Theme.line).frame(height: 1)
                }
                Button { onSend(item) } label: {
                    HStack(spacing: Theme.Space.s) {
                        Text(item)
                            .font(.jfBody)
                            .foregroundStyle(Theme.ink)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: Theme.Space.s)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.graphite.opacity(0.7))
                    }
                    .padding(.vertical, Theme.Space.m)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressableRow)
                .jfArrival(index + 1)
            }
        }
        .padding(.top, Theme.Space.m)
    }
}

/// Copies an answer as plain text: the icon turns into a check drawn in ink, and "Copied"
/// shows beside it for a moment.
private struct CopyButton: View {
    let text: String
    @State private var didCopy = false
    @State private var copies = 0
    @State private var resetTask: Task<Void, Never>?

    var body: some View {
        Button {
            Clipboard.copy(BackgroundAnswer.plainText(of: text))
            didCopy = true
            copies += 1
            resetTask?.cancel()
            resetTask = Task {
                try? await Task.sleep(for: .seconds(1.6))
                guard !Task.isCancelled else { return }
                didCopy = false
            }
        } label: {
            HStack(spacing: Theme.Space.xxs) {
                ZStack {
                    if didCopy {
                        ChatSymbol("checkmark", size: Theme.Icon.s, weight: .semibold, drawsOn: true)
                            .foregroundStyle(InkPaint.sage.rim)
                            .transition(.opacity)
                    } else {
                        ChatSymbol("doc.on.doc", size: Theme.Icon.s, weight: .medium)
                            .foregroundStyle(Theme.graphite)
                            .transition(.opacity)
                    }
                }
                .frame(width: 32, height: 32)
                if didCopy {
                    Text("Copied")
                        .font(.jfLabel)
                        .foregroundStyle(InkPaint.sage.rim)
                        .padding(.trailing, Theme.Space.s)
                        .transition(AnyTransition.opacity.combined(with: .offset(x: -4)).jfMotion())
                }
            }
            .chatHover(Capsule())
            .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
        .animation(Theme.Motion.quick, value: didCopy)
        .jfFeedback(.jfSuccess, trigger: didCopy) { _, copied in copied }
        .accessibilityLabel(didCopy ? Text("Copied") : Text("Copy"))
    }
}

enum Clipboard {
    static func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

/// Jot's real steps: thinking (with the headline of its thinking), the tools it calls, writing.
/// A thin line ties them together, like a thread down the margin. Shown while Jot works, and
/// again under a finished answer when its summary is opened.
private struct StepsView: View {
    let steps: [AssistantModel.Step]
    /// While Jot works: when it started, so the step it's on can show how long it's been.
    var startedAt: Date?

    var body: some View {
        let current = steps.last { !$0.isDone }?.id
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            ForEach(steps) { step in
                StepRow(step: step, elapsedSince: step.id == current ? startedAt : nil)
                    .transition(AnyTransition.opacity.combined(with: .offset(y: -4)).jfMotion())
            }
        }
        .background(alignment: .topLeading) {
            if steps.count > 1 {
                Rectangle()
                    .fill(Theme.line)
                    .frame(width: 1)
                    .padding(.top, 17)
                    .padding(.bottom, 9)
                    .padding(.leading, 7.5)
                    .transition(.opacity)
            }
        }
        .animation(Theme.Motion.quick, value: steps)
    }
}

/// "2 steps · 4s · 1.2K tokens" on a soft capsule: how much Jot did, how long it took and what
/// it used. A tap opens the steps under the answer.
private struct StepsSummary: View {
    let steps: [AssistantModel.Step]
    var duration: Duration?
    /// Tokens the answer used, when the service said.
    var usage: TokenUsage?
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: Theme.Space.xs) {
                Text(summary)
                    .lineLimit(1)
                ChatSymbol("chevron.down", size: Theme.Icon.xs, weight: .medium)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .font(.jfLabel)
            .foregroundStyle(Theme.graphite)
            .padding(.horizontal, Theme.Space.s + 2)
            .frame(height: 24)
            .background(ChatInk.bubble, in: .capsule)
            .chatHover(Capsule(), onTop: true)
            .contentShape(.capsule)
        }
        .buttonStyle(.pressable)
        .jfFeedback(.jfSelect, trigger: isExpanded)
        .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
    }

    private var summary: String {
        var parts = [steps.count == 1 ? String(localized: "1 step") : String(localized: "\(steps.count) steps")]
        if let duration { parts.append(duration.formatted(.units(allowed: [.minutes, .seconds], width: .narrow))) }
        if let usage, !usage.isEmpty { parts.append(usage.shortDescription) }
        return parts.joined(separator: " · ")
    }
}

private struct StepRow: View {
    let step: AssistantModel.Step
    /// On the step Jot is on, while it works: when the answer started.
    var elapsedSince: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s + 2) {
            ZStack {
                if step.isDone {
                    ChatSymbol("checkmark", size: Theme.Icon.s, weight: .medium, drawsOn: true)
                        .foregroundStyle(InkPaint.sage.rim)
                        .transition(.opacity)
                } else {
                    InkThinkingCube(size: 14)
                        .transition(.opacity)
                }
            }
            .frame(width: 16, height: 18)
            // Covers the thread behind it, so the line runs between the marks, not through them.
            .background(Theme.page)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Text(step.title)
                        .font(.jfSecondary)
                        .foregroundStyle(step.isDone ? Theme.graphite : Theme.ink2)
                        .lineLimit(1)
                        .modifier(Shimmer(isActive: !step.isDone && !reduceMotion))
                        .animatedStrikethrough(step.isDone, color: Theme.graphite.opacity(0.5))
                    if let elapsedSince, !step.isDone {
                        ElapsedTime(since: elapsedSince)
                            .transition(.opacity)
                    }
                }
                if let detail = step.detail, !detail.isEmpty, !step.isDone {
                    Text(detail)
                        .font(.jfLabel)
                        .foregroundStyle(Theme.graphite)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                }
            }
        }
        .foregroundStyle(Theme.graphite)
        .animation(Theme.Motion.quick, value: step.isDone)
        .animation(Theme.Motion.quick, value: step.detail)
    }
}

/// A soft band of light that sweeps across the step Jot is on, so it reads as alive
/// without anything moving.
private struct Shimmer: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        if isActive {
            content.mask {
                TimelineView(.animation) { context in
                    let period = 1.8
                    let time = context.date.timeIntervalSinceReferenceDate
                    // From before the left edge to past the right one, so the band enters and leaves.
                    let center = time.truncatingRemainder(dividingBy: period) / period * 1.6 - 0.3
                    let dim = Color.black.opacity(0.45)
                    LinearGradient(
                        stops: [
                            .init(color: dim, location: 0),
                            .init(color: dim, location: min(max(center - 0.25, 0), 1)),
                            .init(color: .black, location: min(max(center, 0), 1)),
                            .init(color: dim, location: min(max(center + 0.25, 0), 1)),
                            .init(color: dim, location: 1),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                }
            }
        } else {
            content
        }
    }
}

/// The last characters Jot wrote, still wet: they start faint and darken over the next few
/// dozen, so a streaming answer reads as ink drying behind the pen.
private struct FreshInk: TextRenderer {
    let isOn: Bool
    /// How many characters from the end are still drying.
    private let tail = 36

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        guard isOn else {
            for line in layout { context.draw(line) }
            return
        }
        let total = layout.reduce(0) { sum, line in sum + line.reduce(0) { $0 + $1.count } }
        var index = 0
        for line in layout {
            for run in line {
                for slice in run {
                    let fromEnd = total - 1 - index
                    index += 1
                    if fromEnd >= tail {
                        context.draw(slice)
                    } else {
                        var wet = context
                        let dry = Double(fromEnd) / Double(tail)
                        wet.opacity = 0.18 + 0.82 * dry * dry
                        wet.draw(slice)
                    }
                }
            }
        }
    }
}

/// Three bars that rise and fall with the voice while dictating, each a little out of step.
private struct VoiceBars: View {
    let level: Double

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { index in
                    let wobble = 0.5 + 0.5 * sin(t * 9 + Double(index) * 2.1)
                    let height = 4 + 12 * (index == 1 ? 1 : 0.7) * (0.25 + 0.75 * level) * (0.6 + 0.4 * wobble)
                    Capsule()
                        .frame(width: 2.5, height: height)
                }
            }
            .frame(height: 18)
        }
        .animation(Theme.Motion.follow, value: level)
    }
}

/// The person's words: a light blue bubble on the right, its corner nearest the field a little
/// tighter.
private struct PersonBubble: View {
    let text: String
    /// Puts the words back in the field to change and send again. `nil` for the sample.
    var onEdit: (() -> Void)?
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack {
            Spacer(minLength: Theme.Space.xxl)
            Text(text)
                .font(.jfBody)
                .foregroundStyle(Theme.ink)
                .lineSpacing(2)
                .padding(.horizontal, Theme.Space.m + 2)
                .padding(.vertical, Theme.Space.s + Theme.Space.xxs)
                .background(ChatInk.personBubble, in: ChatBubbleShape())
                // With Increase Contrast the bubble gets an edge, so it doesn't melt into the page.
                .overlay {
                    if contrast == .increased {
                        ChatBubbleShape().stroke(Theme.graphite.opacity(0.5), lineWidth: 1)
                    }
                }
                #if os(iOS)
                .contentShape(.contextMenuPreview, ChatBubbleShape())
                #endif
                .contextMenu {
                    if let onEdit {
                        Button {
                            Clipboard.copy(text)
                        } label: {
                            Label("Copy", systemImage: "doc.on.doc")
                        }
                        Button(action: onEdit) {
                            Label("Edit", systemImage: "pencil")
                        }
                    }
                }
        }
    }
}

/// Jot's words: plain text on the paper, with light Markdown. Bold and italics inline; lists
/// with real bullets and hanging indents, numbers that line up, and short headings, so a list
/// reads as a list instead of lines that start with a dash.
private struct JotText: View {
    let text: String
    var isError = false
    /// While Jot is still writing, its last words look like fresh ink that dries as more come.
    var isLive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let blocks = AnswerBlock.parse(text)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                row(block, isFresh: isLive && !reduceMotion && index == blocks.count - 1)
                    .padding(.top, index == 0 ? 0 : AnswerBlock.gap(between: blocks[index - 1], and: block))
                    .transition(AnyTransition.opacity.combined(with: .offset(y: 4)).jfMotion())
            }
        }
        .animation(Theme.Motion.standard, value: blocks.count)
        .font(.jfBody)
        .foregroundStyle(isError ? Theme.graphite : Theme.ink)
        .lineSpacing(3)
        .textSelection(.enabled)
        .tint(Theme.accent)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func row(_ block: AnswerBlock, isFresh: Bool) -> some View {
        switch block {
        case .paragraph(let line):
            Text(Self.inline(line))
                .textRenderer(FreshInk(isOn: isFresh))
        case .heading(let line):
            VStack(alignment: .leading, spacing: 5) {
                Text(Self.inline(line)).fontWeight(.semibold)
                    .textRenderer(FreshInk(isOn: isFresh))
                    .accessibilityAddTraits(.isHeader)
                HeadingStroke()
            }
            .padding(.bottom, 2)
        case .bullet(let line, let level):
            // "- [ ] Call Ana" is a to-do: a small box instead of the dot, ticked ones faded and
            // crossed out. Only drawn; nothing is added to the pages.
            let task = AnswerTaskItem(line)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s + 2) {
                // A round dot of ink, set on the line's baseline by the bullet it stands in for.
                Text(verbatim: "•")
                    .hidden()
                    .frame(width: task == nil ? nil : 13)
                    .overlay {
                        if let task {
                            AnswerTaskMark(isDone: task.isDone)
                        } else {
                            BulletDot(isHollow: level > 0)
                        }
                    }
                    .accessibilityHidden(true)
                Text(Self.inline(task?.text ?? line))
                    .strikethrough(task?.isDone == true, color: Theme.graphite.opacity(0.6))
                    .textRenderer(FreshInk(isOn: isFresh))
                    .opacity(task?.isDone == true ? 0.6 : 1)
            }
            .padding(.leading, CGFloat(level) * Theme.Space.l)
        case .numbered(let number, let line):
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text(verbatim: "\(number).")
                    .monospacedDigit()
                    .foregroundStyle(Theme.graphite)
                    .frame(minWidth: 18, alignment: .trailing)
                Text(Self.inline(line))
                    .textRenderer(FreshInk(isOn: isFresh))
            }
        case .table(let table):
            AnswerTable(table: table)
        case .code(let code, let language):
            CodeBlock(code: code, language: language)
        case .rule:
            InkRule()
        case .quote(let line):
            HStack(alignment: .top, spacing: Theme.Space.m) {
                // A stroke of Jot's peach down the margin.
                Capsule()
                    .fill(InkPaint.peach.fill.opacity(0.85))
                    .frame(width: 3)
                Text(Self.inline(line))
                    .foregroundStyle(Theme.ink2)
                    .textRenderer(FreshInk(isOn: isFresh))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    fileprivate static func inline(_ line: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        var text = (try? AttributedString(markdown: line, options: options)) ?? AttributedString(line)
        // `code` sits on a soft gray, like a word written on a slip of paper; links are the
        // accent with a light underline, so they read as links before anyone taps.
        for run in text.runs {
            if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                text[run.range].backgroundColor = ChatInk.inlineCode
                text[run.range].foregroundColor = Theme.ink2
            }
            if run.link != nil {
                text[run.range].foregroundColor = Theme.accent
                text[run.range].underlineStyle = Text.LineStyle(pattern: .solid, color: Theme.accent.opacity(0.35))
            }
        }
        return text
    }
}

/// A table in Jot's answer: a header row on paper, thin lines between cells, and sideways
/// scrolling when it's wider than the chat.
private struct AnswerTable: View {
    let table: TableContent
    @State private var isExpanded = false
    @State private var didCopy = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            ScrollView(.horizontal) {
                AnswerTableGrid(table: table, numbers: numericColumns, maxColumnWidth: 240)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            // Under the table, quietly: copy it for a spreadsheet, or see it whole.
            HStack(spacing: Theme.Space.xxs) {
                Button {
                    Clipboard.copy(table.tabSeparated)
                    didCopy = true
                    Task { try? await Task.sleep(for: .seconds(1.6)); didCopy = false }
                } label: {
                    Label(didCopy ? "Copied" : "Copy Table", systemImage: didCopy ? "checkmark" : "doc.on.doc")
                }
                .jfFeedback(.jfSuccess, trigger: didCopy) { _, copied in copied }
                Button { isExpanded = true } label: {
                    Label("Full Table", systemImage: "arrow.up.left.and.arrow.down.right")
                }
            }
            .labelStyle(TableActionLabelStyle())
            .buttonStyle(.pressable)
            // The first icon lines up with the table's edge.
            .padding(.leading, -Theme.Space.s)
            .animation(Theme.Motion.quick, value: didCopy)
        }
        .sheet(isPresented: $isExpanded) {
            AnswerTableSheet(table: table, numbers: numericColumns)
        }
    }

    /// The columns whose every filled cell below the header is a number, an amount or a percent.
    private var numericColumns: Set<Int> {
        let first = table.hasHeaderRow ? 1 : 0
        guard table.rowCount > first else { return [] }
        var columns: Set<Int> = []
        for column in 0..<table.columnCount {
            let cells = (first..<table.rowCount)
                .map { table[$0, column].trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if !cells.isEmpty, cells.allSatisfy(Self.looksLikeNumber) { columns.insert(column) }
        }
        return columns
    }

    private static func looksLikeNumber(_ cell: String) -> Bool {
        cell.contains(where: \.isNumber) && cell.allSatisfy { $0.isNumber || " .,%+-−$€£¥".contains($0) }
    }
}

/// A small icon and its words, in gray, under a table.
private struct TableActionLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Theme.Space.xs) {
            configuration.icon.font(.system(size: 12, weight: .medium))
            configuration.title.font(.jfLabel)
        }
        .foregroundStyle(Theme.graphite)
        .padding(.horizontal, Theme.Space.s)
        .frame(minHeight: 30)
        .contentShape(.rect)
    }
}

/// The table's cells. Each column is as wide as its longest cell needs, up to a limit, and
/// each row as tall as its tallest cell: words wrap and are never cut off.
private struct AnswerTableGrid: View {
    let table: TableContent
    let numbers: Set<Int>
    var maxColumnWidth: CGFloat

    var body: some View {
        let firstBodyRow = table.hasHeaderRow ? 1 : 0
        AnswerTableLayout(columns: table.columnCount, maxColumnWidth: maxColumnWidth) {
            ForEach(0..<table.rowCount, id: \.self) { row in
                ForEach(0..<table.columnCount, id: \.self) { column in
                    let isHeader = table.hasHeaderRow && row == 0
                    let isNumber = numbers.contains(column)
                    let isShaded = !isHeader && (row - firstBodyRow) % 2 == 1
                    Text(JotText.inline(table[row, column]))
                        .font(isHeader ? .jfSecondary.weight(.semibold) : .jfSecondary)
                        .monospacedDigit()
                        .multilineTextAlignment(isNumber ? .trailing : .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Theme.Space.s + 2)
                        .padding(.vertical, Theme.Space.s)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isNumber ? .topTrailing : .topLeading)
                        .background(isHeader ? ChatInk.bubble : isShaded ? Theme.paper.opacity(0.5) : Color.clear)
                        .overlay(alignment: .trailing) {
                            if column < table.columnCount - 1 { Rectangle().fill(Theme.line).frame(width: 1) }
                        }
                        .overlay(alignment: .bottom) {
                            if row < table.rowCount - 1 { Rectangle().fill(Theme.line).frame(height: 1) }
                        }
                }
            }
        }
        .clipShape(.rect(cornerRadius: Theme.Radius.control + 2, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.control + 2, style: .continuous).strokeBorder(Theme.line, lineWidth: 0.75)
        }
    }
}

/// Lays cells out row by row: a column takes the width its longest cell wants on one line
/// (between a minimum and `maxColumnWidth`, past which the words wrap), and a row the height
/// of its tallest cell at those widths.
private struct AnswerTableLayout: Layout {
    let columns: Int
    var minColumnWidth: CGFloat = 64
    var maxColumnWidth: CGFloat

    struct Metrics { var widths: [CGFloat]; var heights: [CGFloat] }

    func makeCache(subviews: Subviews) -> Metrics? { nil }

    private func metrics(_ subviews: Subviews, _ cache: inout Metrics?) -> Metrics {
        if let cache { return cache }
        guard columns > 0 else { return Metrics(widths: [], heights: []) }
        var widths = Array(repeating: minColumnWidth, count: columns)
        for (index, cell) in subviews.enumerated() {
            let ideal = cell.sizeThatFits(.unspecified).width
            widths[index % columns] = max(widths[index % columns], min(ceil(ideal), maxColumnWidth))
        }
        let rows = (subviews.count + columns - 1) / columns
        var heights = Array(repeating: CGFloat(0), count: rows)
        for (index, cell) in subviews.enumerated() {
            let height = cell.sizeThatFits(ProposedViewSize(width: widths[index % columns], height: nil)).height
            heights[index / columns] = max(heights[index / columns], ceil(height))
        }
        let result = Metrics(widths: widths, heights: heights)
        cache = result
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Metrics?) -> CGSize {
        let m = metrics(subviews, &cache)
        return CGSize(width: m.widths.reduce(0, +), height: m.heights.reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Metrics?) {
        let m = metrics(subviews, &cache)
        var y = bounds.minY
        for row in 0..<m.heights.count {
            var x = bounds.minX
            for column in 0..<columns {
                let index = row * columns + column
                guard index < subviews.count else { break }
                subviews[index].place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                                      proposal: ProposedViewSize(width: m.widths[column], height: m.heights[row]))
                x += m.widths[column]
            }
            y += m.heights[row]
        }
    }

    func updateCache(_ cache: inout Metrics?, subviews: Subviews) { cache = nil }
}

/// The whole table on its own sheet: wider columns, and it scrolls both ways.
private struct AnswerTableSheet: View {
    let table: TableContent
    let numbers: Set<Int>
    @Environment(\.dismiss) private var dismiss
    @State private var didCopy = false

    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                AnswerTableGrid(table: table, numbers: numbers, maxColumnWidth: 360)
                    .padding(Theme.Space.l)
            }
            .background(Theme.page)
            .navigationTitle(Text("Table"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Clipboard.copy(table.tabSeparated)
                        didCopy = true
                    } label: {
                        Label(didCopy ? "Copied" : "Copy Table", systemImage: didCopy ? "checkmark" : "doc.on.doc")
                    }
                    .jfFeedback(.jfSuccess, trigger: didCopy) { _, copied in copied }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}

extension TableContent {
    /// Rows as lines and cells split by tabs, without Markdown marks: pastes as a table into
    /// Numbers, Sheets or a Jotfolk table.
    var tabSeparated: String {
        rows.map { row in
            row.map { cell in
                cell.replacingOccurrences(of: "**", with: "")
                    .replacingOccurrences(of: "`", with: "")
                    .replacingOccurrences(of: "\t", with: " ")
            }.joined(separator: "\t")
        }.joined(separator: "\n")
    }

    /// The same table as Markdown, a header line first, as a page's table block takes it.
    var markdown: String {
        guard let first = rows.first else { return "" }
        var lines = ["| " + first.joined(separator: " | ") + " |",
                     "|" + Array(repeating: "---|", count: first.count).joined()]
        for row in rows.dropFirst() { lines.append("| " + row.joined(separator: " | ") + " |") }
        return lines.joined(separator: "\n")
    }
}

/// One block of an answer, read from its Markdown line by line (so it works while streaming).
enum AnswerBlock: Equatable {
    case paragraph(String)
    case heading(String)
    case bullet(String, level: Int)
    case numbered(Int, String)
    case table(TableContent)
    /// A fenced block of code, as written, with the language named after the fence if any.
    case code(String, language: String?)
    /// Lines that start with `>`.
    case quote(String)
    /// A line of `---`, `***` or `___` between two parts of an answer.
    case rule

    static func parse(_ text: String) -> [AnswerBlock] {
        var blocks: [AnswerBlock] = []
        var paragraph: [String] = []
        var tableLines: [String] = []
        var quoteLines: [String] = []
        // Inside a fence: its language and the lines so far, kept exactly (indentation matters).
        var code: (language: String?, lines: [String])?
        func endQuote() {
            if !quoteLines.isEmpty { blocks.append(.quote(quoteLines.joined(separator: "\n"))) }
            quoteLines = []
        }
        func endParagraph() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
        }
        func endTable() {
            guard !tableLines.isEmpty else { return }
            if let table = TableContent(markdown: tableLines.joined(separator: "\n")) {
                blocks.append(.table(table))
            }
            tableLines = []
        }
        for raw in text.components(separatedBy: "\n") {
            let indent = raw.prefix { $0 == " " || $0 == "\t" }.count
            let line = raw.trimmingCharacters(in: .whitespaces)
            // A fence opens or closes a code block; everything between stays as written.
            if let open = code {
                // The closing fence, alone or at the end of the last line of code.
                if line.hasSuffix("```") {
                    let last = raw.range(of: "```", options: .backwards).map { String(raw[..<$0.lowerBound]) } ?? ""
                    var lines = open.lines
                    if !last.trimmingCharacters(in: .whitespaces).isEmpty { lines.append(last) }
                    blocks.append(.code(lines.joined(separator: "\n"), language: open.language))
                    code = nil
                } else {
                    code?.lines.append(raw)
                }
                continue
            }
            if line.hasPrefix("```") {
                endParagraph()
                endTable()
                endQuote()
                let fence = Fence(line)
                if fence.closes {
                    blocks.append(.code(fence.firstLine ?? "", language: fence.language))
                } else {
                    code = (fence.language, fence.firstLine.map { [$0] } ?? [])
                }
                continue
            }
            if line == ">" || line.hasPrefix("> ") {
                endParagraph()
                endTable()
                quoteLines.append(line.dropPrefix(anyOf: ["> "]) ?? "")
                continue
            }
            endQuote()
            // Consecutive `| a | b |` lines make one table.
            if line.hasPrefix("|") {
                endParagraph()
                tableLines.append(line)
                continue
            }
            endTable()
            if line.isEmpty {
                endParagraph()
            } else if line.count >= 3, line.allSatisfy({ $0 == "-" || $0 == "*" || $0 == "_" }) {
                endParagraph()
                // Never at the very start, and never two in a row.
                if let last = blocks.last, last != .rule { blocks.append(.rule) }
            } else if let rest = line.dropPrefix(anyOf: ["- ", "* ", "• ", "+ "]) {
                endParagraph()
                blocks.append(.bullet(rest, level: min(indent / 2, 2)))
            } else if let (number, rest) = numbered(line) {
                endParagraph()
                blocks.append(.numbered(number, rest))
            } else if line.hasPrefix("#") {
                let rest = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                endParagraph()
                if !rest.isEmpty { blocks.append(.heading(rest)) }
            } else {
                paragraph.append(line)
            }
        }
        endParagraph()
        endTable()
        endQuote()
        // An answer still streaming, or one that forgot to close its fence, shows what it has.
        if let open = code { blocks.append(.code(open.lines.joined(separator: "\n"), language: open.language)) }
        return blocks
    }

    /// An opening fence, as models write it: "```swift" on its own, or with the first line of
    /// code after the language, or a whole one-line block "```html <b>hi</b>```".
    private struct Fence {
        var language: String?
        var firstLine: String?
        var closes = false

        init(_ line: String) {
            var rest = Substring(line.dropFirst(3))
            if rest.count >= 3, rest.hasSuffix("```") {
                rest = rest.dropLast(3)
                closes = true
            }
            let words = rest.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            let first = words.first.map(String.init) ?? ""
            let looksLikeLanguage = !first.isEmpty && first.count <= 15
                && first.allSatisfy { $0.isLetter || $0.isNumber || "+#._-".contains($0) }
            if looksLikeLanguage, words.count == 2 || !closes {
                language = first
                if words.count == 2 { firstLine = String(words[1]) }
            } else {
                let code = rest.trimmingCharacters(in: .whitespaces)
                firstLine = code.isEmpty ? nil : code
            }
        }
    }

    /// Items of one list sit close together; everything else breathes.
    static func gap(between previous: AnswerBlock, and next: AnswerBlock) -> CGFloat {
        switch (previous, next) {
        case (.bullet, .bullet), (.numbered, .numbered): Theme.Space.xs
        case (.heading, _): Theme.Space.xs
        default: Theme.Space.m
        }
    }

    private static func numbered(_ line: String) -> (Int, String)? {
        let digits = line.prefix { $0.isNumber }
        guard !digits.isEmpty, digits.count <= 3, let number = Int(digits) else { return nil }
        let rest = line.dropFirst(digits.count)
        guard let marker = rest.first, marker == "." || marker == ")",
              rest.dropFirst().first == " " else { return nil }
        return (number, rest.dropFirst(2).trimmingCharacters(in: .whitespaces))
    }
}

private extension String {
    func dropPrefix(anyOf prefixes: [String]) -> String? {
        for prefix in prefixes where hasPrefix(prefix) {
            return String(dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }
}

/// Code in an answer: monospaced on a soft well, scrolling sideways instead of wrapping, with
/// its language and a Copy button on top.
private struct CodeBlock: View {
    let code: String
    let language: String?
    @State private var didCopy = false

    /// How many lines the code has, not counting an empty one at the very end.
    private var lineCount: Int {
        var lines = code.split(separator: "\n", omittingEmptySubsequences: false)
        if lines.count > 1, lines.last?.isEmpty == true { lines.removeLast() }
        return max(1, lines.count)
    }

    /// The language the fence named, or a guess from the code.
    private var resolved: CodeLanguage {
        language.flatMap(CodeLanguage.init(fence:)) ?? CodeLanguage.detect(code)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: language.flatMap(CodeLanguage.init(fence:))?.displayTitle ?? language ?? "")
                    .font(.jfLabel)
                    .foregroundStyle(Theme.graphite)
                Spacer()
                Button {
                    Clipboard.copy(code)
                    didCopy = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.6))
                        didCopy = false
                    }
                } label: {
                    HStack(spacing: Theme.Space.xxs) {
                        GlyphIcon(didCopy ? .check : .copy, size: Theme.Icon.xs, weight: 2)
                            .contentTransition(.opacity)
                        Text(didCopy ? "Copied" : "Copy")
                            .contentTransition(.opacity)
                    }
                    .font(.jfLabel)
                    .foregroundStyle(didCopy ? InkPaint.sage.rim : Theme.graphite)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressable)
                .jfFeedback(.jfSuccess, trigger: didCopy) { _, copied in copied }
            }
            .padding(.horizontal, Theme.Space.m)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.xs)
            HStack(alignment: .top, spacing: 0) {
                // From four lines on, faint numbers down the margin; they stay put while the
                // code scrolls sideways, and Copy leaves them out.
                if lineCount >= 4 {
                    Text(verbatim: (1...lineCount).map(String.init).joined(separator: "\n"))
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(Theme.graphite.opacity(0.5))
                        .lineSpacing(2)
                        .multilineTextAlignment(.trailing)
                        .fixedSize()
                        .padding(.leading, Theme.Space.m)
                        .padding(.bottom, Theme.Space.m)
                        .accessibilityHidden(true)
                }
                ScrollView(.horizontal) {
                    Text(CodeColors.attributed(code, language: resolved))
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(Theme.ink)
                        .lineSpacing(2)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.leading, lineCount >= 4 ? Theme.Space.s + 2 : Theme.Space.m)
                        .padding(.trailing, Theme.Space.m)
                        .padding(.bottom, Theme.Space.m)
                }
                .scrollIndicators(.hidden)
            }
        }
        .background(ChatInk.bubble.opacity(0.8), in: .rect(cornerRadius: Theme.Radius.control + 2, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.control + 2, style: .continuous)
                .strokeBorder(Theme.line, lineWidth: 0.75)
        }
        .animation(Theme.Motion.quick, value: didCopy)
    }
}

/// What Jot created, with Open and Undo: its icon on a patch of paint in the color of what it
/// touched. Arriving while Jot answers, the paint blooms in; undone, it drains to gray.
private struct ChangeCard: View {
    let change: AssistantChange
    var isUndone = false
    /// The sample card in the example conversation: drawn the same, but does nothing.
    var isSample = false
    /// Just made, while Jot is still answering.
    var isFresh = false
    var onOpen: () -> Void = {}
    var onUndo: () -> Void = {}
    @State private var isShowingEdit = false

    @Environment(\.modelContext) private var modelContext
    @State private var opens = 0

    /// A page in the Trash has nothing to open; Undo brings it back.
    private var canOpen: Bool { change.kind != .trashedPage && !isUndone && !isSample }

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            // What it is (the page's icon, the file's symbol, the table, the task) with the sign
            // of what happened on its corner.
            ElementIcon(
                mark: ElementMark.of(change, context: modelContext),
                badge: change.kind.badgeSymbol,
                size: 22,
                ground: ChatInk.bubble,
                isFaded: isUndone,
                isFresh: isFresh
            )
            VStack(alignment: .leading, spacing: 1) {
                name
                    .font(.jfBody.weight(.medium))
                    .lineLimit(1)
                    .animatedStrikethrough(isUndone)
                Text(isUndone ? String(localized: "Undone") : subtitleLine)
                    .font(.jfSecondary)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                if change.kind == .editedPage, change.edit != nil, !isUndone {
                    Button { isShowingEdit = true } label: {
                        Text("See Changes")
                            .font(.jfSecondary.weight(.medium))
                            .foregroundStyle(Theme.accent)
                            .padding(.vertical, 2)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.pressable)
                    .disabled(isSample)
                }
            }
            Spacer(minLength: Theme.Space.s)
            if !isUndone {
                Button(action: onUndo) {
                    ChatSymbol("arrow.uturn.backward", size: 20, weight: .regular)
                        .foregroundStyle(Theme.graphite)
                        .frame(width: 34, height: 34)
                        .contentShape(.circle)
                }
                .buttonStyle(.pressable)
                .disabled(isSample)
                .accessibilityLabel(Text("Undo"))
                .transition(.opacity)
            }
            if canOpen {
                ChatSymbol("chevron.right", size: Theme.Icon.xs, weight: .medium)
                    .foregroundStyle(Theme.graphite.opacity(0.7))
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, Theme.Space.m + 2)
        .padding(.trailing, Theme.Space.m)
        .padding(.vertical, Theme.Space.s + 2)
        // A soft well like the person's words: no edge, no shadow, nothing floating.
        .background(ChatInk.bubble, in: .rect(cornerRadius: Self.radius, style: .continuous))
        .contentShape(.rect(cornerRadius: Self.radius, style: .continuous))
        // The whole card opens what it made; Undo and See Changes keep their own taps.
        .onTapGesture {
            guard canOpen else { return }
            opens += 1
            onOpen()
        }
        .chatHover(RoundedRectangle(cornerRadius: Self.radius, style: .continuous), onTop: true)
        .opacity(isUndone ? 0.85 : 1)
        .animation(Theme.Motion.standard, value: isUndone)
        .jfFeedback(.jfSelect, trigger: opens)
        .jfFeedback(.jfDone, trigger: isUndone) { old, new in new && !old }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(headline))
        .accessibilityAction(named: Text("Open")) { if canOpen { onOpen() } }
        .sheet(isPresented: $isShowingEdit) {
            if let edit = change.edit {
                PageEditSheet(title: change.pageTitle, edit: edit)
            }
        }
    }

    private static let radius: CGFloat = 16

    /// The thing's own name: a file's with its extension set back in gray, a task's words.
    @ViewBuilder
    private var name: some View {
        switch change.kind {
        case .addedTask, .updatedTask:
            Text(verbatim: change.detail).foregroundStyle(isUndone ? Theme.graphite : Theme.ink)
        default:
            let title = change.pageTitle.isEmpty ? String(localized: "Untitled") : change.pageTitle
            if !isUndone, let type = FileType(fileName: title) {
                FileNameText(name: title, type: type)
            } else {
                Text(verbatim: title).foregroundStyle(isUndone ? Theme.graphite : Theme.ink)
            }
        }
    }

    /// What happened first, then its details: "Created · 38 blocks".
    private var subtitleLine: String {
        [change.kind.actionTitle, subtitle].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var headline: String {
        switch change.kind {
        case .createdPage: String(localized: "Created “\(change.pageTitle)”")
        case .addedBlocks: String(localized: "Added to “\(change.pageTitle)”")
        case .addedTask, .updatedTask: change.detail
        case .trashedPage: String(localized: "Moved “\(change.pageTitle)” to the Trash")
        case .renamedPage: String(localized: "Renamed “\(change.pageTitle)”")
        case .movedPage: String(localized: "Moved “\(change.pageTitle)”")
        case .editedPage: String(localized: "Edited “\(change.pageTitle)”")
        case .editedDatabase: String(localized: "Updated “\(change.pageTitle)”")
        }
    }

    private var subtitle: String {
        switch change.kind {
        case .createdPage:
            let count = Int(change.detail) ?? 0
            if change.database != nil { return String(localized: "Database · \(count) rows") }
            return String(localized: "\(count) blocks")
        case .editedDatabase:
            guard let edit = change.database else { return "" }
            var parts: [String] = []
            if !edit.addedRows.isEmpty { parts.append(String(localized: "\(edit.addedRows.count) rows added")) }
            if edit.changedRows > 0 { parts.append(String(localized: "\(edit.changedRows) rows changed")) }
            if !edit.addedProperties.isEmpty { parts.append(String(localized: "\(edit.addedProperties.count) new properties")) }
            return parts.joined(separator: " · ")
        case .addedBlocks:
            let count = Int(change.detail) ?? 0
            return String(localized: "\(count) blocks")
        case .trashedPage:
            return String(localized: "change.trashedDetail", defaultValue: "Can be restored for 30 days")
        case .renamedPage:
            return String(localized: "It was “\(change.detail)”")
        case .movedPage:
            return change.detail.isEmpty ? String(localized: "To the top level") : String(localized: "Into “\(change.detail)”")
        case .editedPage:
            guard let edit = change.edit else { return "" }
            var parts: [String] = []
            if case let count = edit.count(.changed), count > 0 { parts.append(String(localized: "\(count) changed")) }
            if case let count = edit.count(.added), count > 0 { parts.append(String(localized: "\(count) added")) }
            if case let count = edit.count(.removed), count > 0 { parts.append(String(localized: "\(count) removed")) }
            if case let count = edit.count(.moved), count > 0 { parts.append(String(localized: "\(count) moved")) }
            return parts.joined(separator: " · ")
        case .addedTask, .updatedTask:
            var parts: [String] = []
            if let due = change.due {
                var text = due.date().formatted(.dateTime.weekday(.wide).day().month(.wide))
                if let time = change.reminder {
                    text += " · " + time.date(on: due).formatted(date: .omitted, time: .shortened)
                }
                parts.append(text)
            }
            parts.append(String(localized: "in “\(change.pageTitle)”"))
            return parts.joined(separator: " · ")
        }
    }
}

/// The pages the assistant read to answer, every one of them: a quiet row each with what it is
/// (its icon, or a file's symbol), its name and a chevron, that opens it.
private struct SourceLinks: View {
    let ids: [UUID]
    let onOpen: (UUID) -> Void
    /// On an answer that just finished, the pages come in one after another.
    var animatesIn = false
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        let repository = PageRepository(context: modelContext)
        let found = ids.compactMap { repository.page(with: $0) }.filter { !$0.isTrashed }
        if !found.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(found.enumerated()), id: \.element.id) { index, page in
                    Button {
                        onOpen(page.uuid)
                    } label: {
                        HStack(spacing: Theme.Space.s + 2) {
                            ElementIcon(mark: ElementMark.of(page, repository: repository), size: 17)
                            sourceName(page, repository: repository)
                                .font(.jfSecondary)
                                .lineLimit(1)
                            Spacer(minLength: Theme.Space.s)
                            ChatSymbol("chevron.right", size: Theme.Icon.xs, weight: .medium)
                                .foregroundStyle(Theme.graphite.opacity(0.7))
                        }
                        .frame(minHeight: 34)
                        .contentShape(.rect)
                        .chatHover(RoundedRectangle(cornerRadius: 8, style: .continuous), onTop: true)
                    }
                    .buttonStyle(.pressableRow)
                    .chatArrival(index, isOn: animatesIn)
                }
            }
        }
    }

    @ViewBuilder
    private func sourceName(_ page: Page, repository: PageRepository) -> some View {
        let title = page.title.isEmpty ? String(localized: "Untitled") : page.title
        if let type = repository.fileType(of: page) {
            FileNameText(name: title, type: type)
        } else {
            Text(verbatim: title).foregroundStyle(Theme.ink2)
        }
    }
}

// MARK: - Samples

/// The empty page's hello: Jot's face, its name and what it can do, centered.
/// While the assistant works: the ring's watercolors going slowly round the field's edge, a
/// fine line with a soft glow under it. Still, with Reduce Motion.
private struct ThinkingEdge: View {
    let radius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let angle = Angle.degrees(context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6) * 60)
            let paint = AngularGradient(colors: AssistantRing.paintColors, center: .center, angle: angle)
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            ZStack {
                shape.strokeBorder(paint, lineWidth: 5)
                    .blur(radius: 7)
                    .opacity(0.45)
                shape.strokeBorder(paint, lineWidth: 1.4)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Things to ask, as rows: a small heading, then each one with its symbol, its words and an
/// arrow, over hairlines, the same as "For you to continue" under an answer.
private struct SuggestionRows: View {
    struct Row: Hashable {
        let title: String
        let symbol: String
        let prompt: String
    }

    let heading: String
    let rows: [Row]
    let onSend: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(heading)
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
                .lineLimit(1)
                .padding(.bottom, Theme.Space.xs)
                .contentTransition(.opacity)
            ForEach(Array(rows.enumerated()), id: \.element) { index, row in
                if index > 0 {
                    Rectangle().fill(Theme.line).frame(height: 1)
                        .padding(.leading, 24 + Theme.Space.m)
                }
                Button { onSend(row.prompt) } label: {
                    HStack(spacing: Theme.Space.m) {
                        Image(systemName: row.symbol)
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(Theme.ink2)
                            .frame(width: 24)
                        Text(row.title)
                            .font(.jfBody)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: Theme.Space.s)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.graphite.opacity(0.7))
                    }
                    .padding(.vertical, Theme.Space.m)
                    .contentShape(.rect)
                }
                .buttonStyle(.pressableRow)
                .accessibilityHint(Text(row.prompt))
                // One after another, under the greeting.
                .jfArrival(index + 1)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The side panel keeps its own header on top; full screen the system's bar does that, and
/// no empty bar is added under it (an empty one drew a hard line across the top).
private struct PanelHeaderBar<Header: View>: ViewModifier {
    let isPanel: Bool
    @ViewBuilder var header: Header

    func body(content: Content) -> some View {
        if isPanel {
            content.safeAreaBar(edge: .top, spacing: 0) { header }
        } else {
            content
        }
    }
}

private struct JotGreeting: View {
    let mood: JotCat.Mood

    private var detail: LocalizedStringKey {
        mood == .sleeping ? "Write something to wake it up." : "I find things in your notes, make pages and set to-dos."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            // As large as the titles of Home, Today and Pages, with the same gray line under it.
            Text(mood == .sleeping ? LocalizedStringKey("Resting") : LocalizedStringKey("How can I help?"))
                .font(.jfPageTitle)
                .foregroundStyle(Theme.ink)
                .contentTransition(.opacity)
            Text(detail)
                .font(.jfBody)
                .foregroundStyle(Theme.graphite)
                .contentTransition(.opacity)
        }
        // Left, in the same column as the rows under it.
        .multilineTextAlignment(.leading)
        .frame(maxWidth: ChatInk.readingWidth, alignment: .leading)
        .animation(Theme.Motion.standard, value: mood)
    }
}

/// What a conversation with Jot looks like, shown until the first message. Written in Spanish,
/// like the sample pages.
private struct ExampleConversation: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            // A plain gray heading, as every other section in the app writes its own.
            Text("Example")
                .font(.jfSecondary)
                .foregroundStyle(Theme.graphite)
            PersonBubble(text: "Ponme repasar Krebs el jueves a las 9")
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                ChangeCard(change: Self.sampleTask, isSample: true)
                JotText(text: "Listo. Lo puse en **Mi semana** con aviso a las 9:00.")
            }
            VStack(alignment: .trailing, spacing: Theme.Space.xs) {
                SentAttachments(attachments: [AssistantModel.Attachment(id: UUID(), name: "Tema 5 · Fisiología renal", kind: .pdf, pages: 42)])
                PersonBubble(text: "Hazme una guía de estudio")
            }
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                ChangeCard(change: Self.sampleGuide, isSample: true)
                JotText(text: "Leí las 42 páginas. La guía tiene **6 apartados**, los términos clave en negrita y **12 preguntas** para repasar, con la página del PDF en cada idea.")
            }
            PersonBubble(text: "Anota el examen de Anatomía el 3 de febrero")
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                ChangeCard(change: Self.sampleRow, isSample: true)
                JotText(text: "Añadido a **Exámenes** con estado *Pendiente*.")
            }
        }
        .opacity(0.85)
        .accessibilityElement(children: .combine)
    }

    private static let sampleRow: AssistantChange = {
        var edit = DatabaseEdit()
        edit.addedRows = [UUID()]
        return AssistantChange(kind: .editedDatabase, pageID: UUID(), pageTitle: "Exámenes", database: edit)
    }()

    private static let sampleGuide = AssistantChange(
        kind: .createdPage,
        pageID: UUID(),
        pageTitle: "Guía · Fisiología renal",
        detail: "38"
    )

    private static var sampleTask: AssistantChange {
        let today = DueDay.today()
        // The coming Thursday (weekday 5), or a week from today if today is Thursday.
        let thursday = RepeatRule.weekly(weekday: 5).first(onOrAfter: today.adding(days: 1))
        return AssistantChange(
            kind: .addedTask,
            pageID: UUID(),
            pageTitle: "Mi semana",
            detail: "Repasar Krebs",
            due: thursday,
            reminder: ReminderTime(hour: 9)
        )
    }
}

/// A name on the bar's glass: a capsule as tall as the system's bar buttons, so it sits level
/// with ☰ or ✕ beside it, the same height on both sides of the bar.
struct BarTitleCapsule: ViewModifier {
    /// The system's bar buttons, measured: their glass circles are 44 points.
    static let height: CGFloat = 44

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, Theme.Space.l)
            .frame(height: Self.height)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// Lets its content be as wide as it needs, up to `max`; past that the content gets `max`
/// (so a long line ends in "…"). Unlike `frame(maxWidth:)`, it never stretches a short one.
struct CappedWidth: ViewModifier {
    let max: CGFloat

    func body(content: Content) -> some View {
        CappedWidthLayout(max: max) { content }
    }
}

struct CappedWidthLayout: Layout {
    let max: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let width = min(proposal.width ?? max, max)
        let size = content.sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
        return CGSize(width: min(size.width, width), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Pulling the conversation up past its last line: a glass capsule rises from the field with a
/// pencil whose ring fills as the pull nears the line. Past it the capsule takes the accent and
/// says to let go; letting go there starts a new chat.
private struct NewChatPullHint: View {
    /// How near the line, from 0 to 1.
    let progress: CGFloat
    let isArmed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            ZStack {
                Circle()
                    .stroke(isArmed ? Theme.onAccent.opacity(0.35) : Theme.graphite.opacity(0.22), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: isArmed ? 1 : progress)
                    .stroke(isArmed ? Theme.onAccent : Theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isArmed ? Theme.onAccent : Theme.ink2)
                    .symbolEffect(.bounce, value: isArmed)
            }
            .frame(width: 28, height: 28)
            Text(isArmed ? "Release for a new chat" : "Pull for a new chat")
                .font(.jfSecondary.weight(.medium))
                .foregroundStyle(isArmed ? Theme.onAccent : Theme.ink)
                .contentTransition(.opacity)
        }
        .padding(.leading, Theme.Space.s)
        .padding(.trailing, Theme.Space.l)
        .frame(height: 44)
        .glassEffect(isArmed ? .regular.tint(Theme.accent) : .regular, in: .capsule)
        // It rises out of the field as the pull grows, and settles full size at the line.
        .opacity(min(1, progress * 1.8))
        .scaleEffect(reduceMotion ? 1 : 0.88 + 0.12 * progress)
        .offset(y: reduceMotion ? 0 : (1 - progress) * 16)
        .animation(Theme.Motion.pop, value: isArmed)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
