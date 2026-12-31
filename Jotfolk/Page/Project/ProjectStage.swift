#if os(iOS)
import SwiftUI
import SwiftData
import JotfolkCore
import JotfolkData
import JotfolkDesign

/// What a project does, and so what's on top of it.
enum ProjectStage: Hashable { case web, script, app, none }

/// The project's page, running in a card: what the person is making, not a picture of it. A tap
/// opens it whole.
struct WebStage: View {
    let root: Page
    /// Changes with the files.
    let signature: Int
    let open: () -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var runtime: WebRuntime?
    @State private var shown = 0
    /// Seen from a little further away, so more of it fits.
    private static let scale: CGFloat = 0.82

    var body: some View {
        let problems = runtime?.problems.count ?? 0
        Button(action: open) {
            GeometryReader { proxy in
                if let runtime {
                    WebViewHost(webView: runtime.webView)
                        .frame(width: proxy.size.width / Self.scale, height: proxy.size.height / Self.scale)
                        .scaleEffect(Self.scale, anchor: .topLeading)
                        .opacity(runtime.loads == 0 ? 0 : 1)
                        .animation(Theme.Motion.gentle, value: runtime.loads == 0)
                }
            }
            .allowsHitTesting(false)
            .frame(height: 280)
            .background(Theme.paper)
            .clipShape(.rect(cornerRadius: Theme.Radius.panel, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous).strokeBorder(Theme.line, lineWidth: 0.5) }
            .overlay(alignment: .bottomLeading) {
                if problems > 0 {
                    Text("\(problems) errors").font(.subheadline.weight(.semibold)).foregroundStyle(DiffInk.removed)
                        .padding(.horizontal, 14).frame(height: 36).glassEffect(.regular, in: .capsule).padding(Theme.Space.m).transition(.opacity)
                }
            }
            .animation(Theme.Motion.standard, value: problems)
            .contentShape(.rect)
        }
        .buttonStyle(.pressableCard)
        .accessibilityLabel(Text("Preview"))
        .accessibilityValue(problems > 0 ? Text("\(problems) errors") : Text(verbatim: runtime?.title ?? ""))
        .task(id: signature) {
            let repository = PageRepository(context: modelContext)
            guard let runtime else {
                let made = WebRuntime(root: root.uuid, path: repository.webEntry(of: root) ?? "index.html", files: repository.projectWebFiles(root))
                self.runtime = made
                shown = signature
                made.load()
                return
            }
            // Jot writes a file after another: it's loaded again once they rest.
            guard signature != shown, (try? await Task.sleep(for: .milliseconds(700))) != nil else { return }
            shown = signature
            runtime.load(files: repository.projectWebFiles(root))
        }
    }
}

/// What the project's script says, on a sheet of paper.
struct ScriptStage: View {
    let runner: CodeRunner

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.s) {
                Text(verbatim: runner.editor.page.displayTitle).font(.system(.subheadline, design: .monospaced).weight(.medium)).foregroundStyle(Theme.graphite)
                Spacer(minLength: 0)
                if runner.isRunning { ProgressView().controlSize(.small) }
            }
            if runner.state.result == nil {
                Text("Run it and what it says will be here.").font(.jfSecondary).foregroundStyle(Theme.graphite).padding(.vertical, Theme.Space.l)
            } else {
                CodeAnswers(runner: runner, isPlain: true)
            }
        }
        .padding(Theme.Space.l)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
        .jfFeedback(.jfSuccess, trigger: runner.finished)
    }
}

/// An app can't run inside another one: where it does, and the way there.
struct AppStage: View {
    let export: () -> Void

    var body: some View {
        Button(action: export) {
            HStack(spacing: Theme.Space.l) {
                if let type = FileType(fileName: "App.swift") { FileFace(type: type, size: 48) }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Try it in Swift Playgrounds").font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("Apple's free app opens it and runs it.").font(.subheadline).foregroundStyle(Theme.graphite)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(Theme.Space.l)
            .background(Theme.paper, in: .rect(cornerRadius: Theme.Radius.panel, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.pressableCard)
    }
}

/// On iPad, what it does has a side of its own.
struct ProjectSide: View {
    let stage: ProjectStage
    let root: Page
    let script: CodeRunner?
    let export: () -> Void

    var body: some View {
        Group {
            switch stage {
            case .web: WebPreviewSheet(root: root, isBeside: true)
            case .script: if let script { ScrollView { ScriptStage(runner: script).padding(Theme.Space.l) } }
            case .app: AppStage(export: export).frame(maxWidth: 460).padding(Theme.Space.xl)
            case .none: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A screen with a bar at its foot: an agent's drop stands over it instead of on it.
struct HoldsFoot: ViewModifier {
    let height: CGFloat
    @Environment(AppModel.self) private var appModel
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { appModel.stage.feet[id] = height }
            .onDisappear { appModel.stage.feet[id] = nil }
    }
}
#endif
