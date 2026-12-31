import JotfolkCore
import JotfolkData
import JotfolkDesign
import SwiftUI

/// The field a cell is written in, over the keyboard: big, always in the same place, while the
/// cell shows the words as they come.
struct CellWritingBar: View {
    @Bindable var model: DatabaseModel
    let rows: [Page]
    let columns: [UUID]
    @FocusState private var isFocused: Bool

    var body: some View {
        let property = model.spot.flatMap { model.database.property($0.property) }
        VStack(spacing: Theme.Space.s) {
            HStack(spacing: 6) {
                GlyphIcon(property?.type.glyph ?? .type, size: 14, weight: GlyphStroke.control)
                Text(verbatim: property?.name ?? String(localized: "Name")).lineLimit(1)
                Spacer(minLength: 0)
                Button("Cancel") { model.stopWriting(saving: false) }.foregroundStyle(Theme.graphite)
                Button("Done") { model.stopWriting() }.fontWeight(.semibold).foregroundStyle(Theme.accent).padding(.leading, Theme.Space.m)
            }
            .font(.system(size: Theme.Size.label))
            .foregroundStyle(Theme.graphite)
            HStack(spacing: Theme.Space.s) {
                TextField("Empty", text: $model.draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: Theme.Size.title))
                    .focused($isFocused)
                    .submitLabel(.next)
                    #if os(iOS)
                    .keyboardType(property?.type == .number ? .numbersAndPunctuation : property?.type == .url ? .URL : .default)
                    .textInputAutocapitalization(property?.type == .url ? .never : .sentences)
                    #endif
                    .autocorrectionDisabled(property?.type == .url || property?.type == .number)
                    .onSubmit { next(down: true) }
                    .padding(.horizontal, Theme.Space.m)
                    .frame(height: 44)
                    .background(Theme.inGlass, in: .rect(cornerRadius: Theme.Radius.inside(Theme.Radius.panel, by: Theme.Space.m)))
                arrow(.arrowRight, "Next Column") { next(down: false) }
                arrow(.arrowDown, "Next Row") { next(down: true) }
            }
        }
        .buttonStyle(.pressable)
        .padding(Theme.Space.m)
        .footPanel()
        .onAppear { isFocused = true }
        .onChange(of: model.spot) { if model.spot != nil { isFocused = true } }
    }

    private func next(down: Bool) {
        model.writeNext(down: down, rows: rows, columns: columns)
        if model.spot != nil { isFocused = true }
    }

    private func arrow(_ glyph: Glyph, _ name: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            GlyphIcon(glyph, size: 18, weight: GlyphStroke.control).foregroundStyle(Theme.onAccent).frame(width: 42, height: 44).background(Theme.accent, in: .rect(cornerRadius: Theme.Radius.inside(Theme.Radius.panel, by: Theme.Space.m)))
        }
        .accessibilityLabel(Text(name))
    }
}

/// Rows written one line each, as fast as they come to mind. What's understood shows above;
/// a tap on it leaves those words in the name.
struct CaptureBar: View {
    @Bindable var model: DatabaseModel
    let onOpen: (Page) -> Void
    @State private var line = ""
    @State private var keeping: Set<String> = []
    @State private var added = 0
    @FocusState private var isFocused: Bool

    var body: some View {
        let row = model.read(line, keeping: keeping)
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.s) {
                if row.found.isEmpty, model.captureValues.isEmpty {
                    if added > 0 {
                        Label("\(added) added", glyph: .check).foregroundStyle(OptionColor.green.ink).contentTransition(.numericText())
                    } else {
                        Text(verbatim: hint).lineLimit(1).minimumScaleFactor(0.8)
                    }
                } else {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(Array(model.captureValues.keys), id: \.self) { id in chip(id, model.captureValues[id] ?? CellValue(), new: nil, action: nil) }
                            ForEach(row.found) { found in
                                chip(found.property, found.value, new: found.newOption) { withAnimation(Theme.Motion.quick) { _ = keeping.insert(found.words) } }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                Spacer(minLength: 0)
                Button("Done") { close() }.fontWeight(.semibold).foregroundStyle(Theme.accent)
            }
            .font(.system(size: Theme.Size.label))
            .foregroundStyle(Theme.graphite)
            .frame(height: 30)
            HStack(spacing: Theme.Space.s) {
                TextField("New row", text: $line)
                    .textFieldStyle(.plain)
                    .font(.system(size: Theme.Size.title))
                    .focused($isFocused)
                    .submitLabel(.next)
                    .onSubmit { add(); isFocused = true }
                    .padding(.horizontal, Theme.Space.m)
                    .frame(height: 46)
                    .background(Theme.inGlass, in: .rect(cornerRadius: Theme.Radius.inside(Theme.Radius.panel, by: Theme.Space.m)))
                if line.isEmpty {
                    // A list copied elsewhere becomes a row per line.
                    PasteButton(payloadType: String.self) { texts in paste(texts.joined(separator: "\n")) }
                        .labelStyle(.iconOnly)
                        .buttonBorderShape(.roundedRectangle(radius: Theme.Radius.inside(Theme.Radius.panel, by: Theme.Space.m)))
                        .tint(Theme.graphite)
                } else {
                    Button(action: add) {
                        GlyphIcon(.arrowUp, size: 19, weight: 2.2).foregroundStyle(Theme.onAccent).frame(width: 46, height: 46).background(Theme.accent, in: .rect(cornerRadius: Theme.Radius.inside(Theme.Radius.panel, by: Theme.Space.m)))
                    }
                    .accessibilityLabel(Text("Add"))
                }
            }
        }
        .buttonStyle(.pressable)
        .padding(Theme.Space.m)
        .footPanel()
        .animation(Theme.Motion.quick, value: row.found)
        .jfFeedback(.jfSelect, trigger: added)
        .onAppear { isFocused = true }
        .onChange(of: isFocused) { if !isFocused, line.isEmpty { close() } }
        #if DEBUG
        .onAppear {
            // `-dbState capture`: a line half written.
            if ProcessInfo.processInfo.arguments.contains("capture") { line = String(localized: "Dinner friday 26€") }
        }
        #endif
    }

    /// An example made of this database's own properties.
    private var hint: String {
        var words = [String(localized: "Write a name")]
        for property in model.database.orderedProperties {
            switch property.type {
            case .date where !words.contains(String(localized: "tomorrow")): words.append(String(localized: "tomorrow"))
            case .select, .status, .multiSelect:
                if let option = property.settings.options.first, !words.contains(where: { $0.hasPrefix("#") }) { words.append("#" + option.name) }
            case .number where property.settings.number?.style == .currency: words.append("20€")
            default: break
            }
        }
        return words.prefix(4).joined(separator: " · ")
    }

    private func chip(_ id: UUID, _ value: CellValue, new: String?, action: (() -> Void)?) -> some View {
        let property = model.database.property(id)
        let option = value.optionIDs.first.flatMap { property?.settings.option($0) }
        let text: String = if let new { "+ " + new } else if let option { option.name } else if let date = value.date {
            CellFace.day(date)
        } else if let number = value.number { property?.settings.text(number) ?? "" } else { value.url.isEmpty ? value.text : value.url }
        return Button { action?() } label: {
            HStack(spacing: 5) {
                GlyphIcon(property?.type.glyph ?? .tag, size: 13, weight: GlyphStroke.control)
                Text(verbatim: text).lineLimit(1)
                if action != nil { GlyphIcon(.close, size: 10, weight: 2.2).opacity(0.6) }
            }
            .font(.system(size: Theme.Size.label, weight: .medium))
            .foregroundStyle(option?.color.text ?? Theme.accent)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(option?.color.fill ?? Theme.accentWash, in: .capsule)
        }
        .disabled(action == nil)
        .transition(.scale(scale: 0.7).combined(with: .opacity))
    }

    private func add() {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        model.add(lines: [text], keeping: keeping)
        withAnimation(Theme.Motion.quick) { added += 1 }
        Sounds.play(.create)
        line = ""
        keeping = []
    }

    private func paste(_ text: String) {
        let rows = SheetText.rows(text).filter { $0.contains { !$0.isEmpty } }
        // Cells copied from a table bring their columns.
        if rows.count > 1, rows.allSatisfy({ $0.count > 1 }), text.contains("\t"),
           let plan = TablePlan(rows: rows, monthFirst: DatabaseModel.monthFirst, columnName: { String(localized: "Column \($0 + 1)") }) {
            model.bring(plan, named: "")
            withAnimation(Theme.Motion.quick) { added += plan.rows.count }
            return
        }
        let marks = CharacterSet(charactersIn: "-•*·–").union(.whitespaces)
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: marks) }.filter { !$0.isEmpty }
        guard !lines.isEmpty else { return }
        if lines.count == 1 { line = lines[0]; return }
        model.add(lines: Array(lines.prefix(TablePlan.maxRows)))
        withAnimation(Theme.Motion.quick) { added += lines.count }
        Sounds.play(.create)
    }

    private func close() {
        isFocused = false
        withAnimation(Theme.Motion.quick) { model.isCapturing = false; model.captureValues = [:] }
    }
}

/// What can be done with the rows picked.
struct PickedBar: View {
    @Bindable var model: DatabaseModel
    let rows: [Page]
    let onChoose: (ValueRequest) -> Void
    @State private var typing: PropertyDefinition?
    @State private var words = ""

    var body: some View {
        let picked = model.pickedRows
        VStack(spacing: Theme.Space.m) {
            HStack {
                Text("\(picked.count) selected").font(.system(size: Theme.Size.control, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText())
                Spacer()
                let all = Set(rows.map(\.uuid))
                Button(model.picked == all ? "Select None" : "Select All") { withAnimation(Theme.Motion.quick) { model.picked = model.picked == all ? [] : all } }
                    .foregroundStyle(Theme.ink2)
                Button("Done") { model.stopPicking() }.fontWeight(.semibold).foregroundStyle(Theme.accent).padding(.leading, Theme.Space.m)
            }
            .font(.system(size: Theme.Size.control))
            HStack(spacing: Theme.Space.s) {
                Menu {
                    ForEach(model.database.orderedProperties.filter { PageRepository.convertibleKinds.contains($0.type) }) { property in
                        if property.type == .checkbox {
                            Menu {
                                Button("Checked") { model.set(CellValue(bool: true), for: property, in: picked) }
                                Button("Unchecked") { model.set(CellValue(), for: property, in: picked) }
                            } label: { Label(verbatim: property.name, glyph: property.type.glyph) }
                        } else {
                            Button {
                                if DatabaseModel.isTyped(property.type) { words = ""; typing = property } else { onChoose(ValueRequest(property: property, rows: picked)) }
                            } label: { Label(verbatim: property.name, glyph: property.type.glyph) }
                        }
                    }
                } label: { face(.pencil, "Change", Theme.accent) }
                Button { model.duplicate(picked) } label: { face(.copy, "Duplicate", Theme.ink2) }
                Button { model.delete(picked) } label: { face(.trash, "Delete", Theme.overdue) }
            }
            .disabled(picked.isEmpty)
            .opacity(picked.isEmpty ? 0.45 : 1)
        }
        .buttonStyle(.pressable)
        .padding(Theme.Space.m)
        .footPanel()
        .alert(Text(verbatim: typing?.name ?? ""), isPresented: Binding(get: { typing != nil }, set: { if !$0 { typing = nil } })) {
            TextField("Value", text: $words)
            Button("Cancel", role: .cancel) {}
            Button("Change") { if let typing { change(typing, picked) } }
        } message: {
            Text("Goes in every selected row.")
        }
    }

    private func change(_ property: PropertyDefinition, _ picked: [Page]) {
        switch property.type {
        case .number:
            let read = SheetNumber.parse(words)
            guard words.isEmpty || read != nil else { return }
            model.set(CellValue(number: read.map { $0.format == .percent ? $0.value * 100 : $0.value }), for: property, in: picked)
        case .url: model.set(CellValue(url: words), for: property, in: picked)
        default: model.set(CellValue(text: words), for: property, in: picked)
        }
    }

    private func face(_ glyph: Glyph, _ name: LocalizedStringKey, _ color: Color) -> some View {
        HStack(spacing: 6) {
            GlyphIcon(glyph, size: 17, weight: GlyphStroke.control)
            Text(name).font(.system(size: Theme.Size.label, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(color)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(Theme.inGlass, in: .rect(cornerRadius: Theme.Radius.inside(Theme.Radius.panel, by: Theme.Space.m)))
        .contentShape(.rect)
    }
}
