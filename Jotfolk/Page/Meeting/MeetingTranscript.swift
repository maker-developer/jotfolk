import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// Everything that was said, with its times: touch a paragraph to hear it.
struct MeetingTranscript: View {
    let block: Block
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    private var player: MeetingPlayer { .shared }

    var body: some View {
        let meeting = block.meeting, found = lines(of: meeting)
        // Only while it's being heard: stopped, no line is the one.
        let current = player.blockID == block.uuid && player.time > 0 ? meeting.line(at: player.time)?.id : nil
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(found) { line in
                            row(line, isCurrent: line.id == current).id(line.id)
                        }
                    }
                    .padding(.horizontal, Theme.Space.m)
                    .padding(.vertical, Theme.Space.s)
                    .frame(maxWidth: Theme.readingWidth)
                    .frame(maxWidth: .infinity)
                    if found.isEmpty { Text("No results").font(.jfSecondary).foregroundStyle(Theme.graphite).padding(.top, Theme.Space.xxl) }
                }
                .onChange(of: current) { _, line in
                    guard let line, player.isPlaying, search.isEmpty else { return }
                    withAnimation(Theme.Motion.standard) { proxy.scrollTo(line, anchor: .center) }
                }
            }
            .background(Theme.page)
            .navigationTitle(Text("What Was Said"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .searchable(text: $search, prompt: Text("Search what was said"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } }
                ToolbarItem(placement: .primaryAction) { ShareLink(item: meeting.timedText) }
            }
            .safeAreaInset(edge: .bottom) {
                if block.asset != nil {
                    MeetingPlayerRow(block: block, paint: PageFormat.meeting.paint)
                        .padding(.horizontal, Theme.Space.m)
                        .padding(.vertical, Theme.Space.s)
                        .glassEffect(.regular, in: .rect(cornerRadius: Theme.Radius.panel))
                        .padding(.horizontal, Theme.Space.l)
                        .padding(.bottom, Theme.Space.xs)
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func lines(of meeting: Meeting) -> [Meeting.Line] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? meeting.lines : meeting.lines.filter { $0.text.localizedStandardContains(query) }
    }

    private func row(_ line: Meeting.Line, isCurrent: Bool) -> some View {
        Button { player.play(block, at: line.at) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verbatim: Meeting.clock(line.at))
                    .font(.jfLabel.monospacedDigit())
                    .foregroundStyle(isCurrent ? PageFormat.meeting.paint : Theme.graphite)
                    .frame(width: 50, alignment: .trailing)
                Text(verbatim: line.text)
                    .font(.jfBody)
                    .lineSpacing(3)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 10)
            .padding(.trailing, 10)
            .background(isCurrent ? Theme.paper : .clear, in: .rect(cornerRadius: Theme.Radius.card, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(block.asset == nil)
        .animation(Theme.Motion.quick, value: isCurrent)
        .contextMenu { Button { copy(line.text) } label: { Label("Copy", glyph: .copy) } }
    }

    private func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #endif
    }
}
