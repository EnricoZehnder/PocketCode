import SwiftUI

struct ConsoleView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var expanded: Set<UUID> = []
    @State private var share: ShareItem?

    var body: some View {
        @Bindable var console = app.console
        let entries = console.filtered
        List {
            if entries.isEmpty {
                ContentUnavailableView(console.entries.isEmpty ? "Console Is Empty" : "No Matching Messages",
                                       systemImage: "terminal",
                                       description: Text(console.entries.isEmpty
                                            ? "console.log output, warnings and errors from the preview and the JavaScript runner appear here."
                                            : "Adjust the filters or search."))
                    .listRowBackground(Color.clear)
            }
            ForEach(entries) { entry in
                ConsoleRow(entry: entry, expanded: expanded.contains(entry.id), showTimestamp: app.settings.consoleShowTimestamps)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard entry.details != nil else { return }
                        if expanded.contains(entry.id) { expanded.remove(entry.id) } else { expanded.insert(entry.id) }
                    }
                    .contextMenu {
                        Button { UIPasteboard.general.string = console.exportText([entry]) } label: { Label("Copy", systemImage: "doc.on.doc") }
                        Button { UIPasteboard.general.string = entry.message } label: { Label("Copy Message Only", systemImage: "text.quote") }
                    }
                    .listRowBackground(background(for: entry.level))
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            }
        }
        .listStyle(.plain)
        .searchable(text: $console.searchText, prompt: "Filter messages")
        .navigationTitle("Console")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    ForEach(ConsoleLevel.allCases) { level in
                        Toggle(isOn: Binding(get: { console.enabledLevels.contains(level) },
                                             set: { on in if on { console.enabledLevels.insert(level) } else { console.enabledLevels.remove(level) } })) {
                            Label("\(level.label) (\(console.count(of: level)))", systemImage: level.symbol)
                        }
                    }
                    Divider()
                    Button("Show All") { console.enabledLevels = Set(ConsoleLevel.allCases) }
                    Button("Errors Only") { console.enabledLevels = [.error] }
                } label: {
                    Image(systemName: console.enabledLevels.count == ConsoleLevel.allCases.count ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
                .accessibilityLabel("Filter by level")
                Menu {
                    Button { UIPasteboard.general.string = console.exportText(); app.showToast("Console copied") } label: { Label("Copy All", systemImage: "doc.on.doc") }
                    Button { share = ShareItem(items: [console.exportText()]) } label: { Label("Share", systemImage: "square.and.arrow.up") }
                    Button(role: .destructive) { console.clear() } label: { Label("Clear Console", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .sheet(item: $share) { ShareSheet(items: $0.items) }
        .onAppear { console.markSeen() }
    }

    private func background(for level: ConsoleLevel) -> Color {
        switch level {
        case .error: Color.red.opacity(0.10)
        case .warn: Color.yellow.opacity(0.10)
        default: Color.clear
        }
    }
}

struct ConsoleRow: View {
    let entry: ConsoleEntry
    let expanded: Bool
    let showTimestamp: Bool

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: entry.level.symbol)
                .font(.caption)
                .foregroundStyle(color)
                .frame(width: 16)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.message)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(entry.level == .error ? Color.red : (entry.level == .warn ? Color.orange : Color.primary))
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    if showTimestamp { Text(Self.formatter.string(from: entry.date)) }
                    if let source = entry.source { Text(source).lineLimit(1) }
                    if entry.origin == "runner" { Text("runner") }
                    if entry.details != nil { Image(systemName: expanded ? "chevron.up" : "chevron.down") }
                }
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                if expanded, let details = entry.details {
                    Text(details)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch entry.level {
        case .log: .secondary
        case .info: .blue
        case .warn: .orange
        case .error: .red
        case .debug: .purple
        case .system: .teal
        }
    }
}

struct InspectorView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let element: InspectedElement

    var body: some View {
        List {
            Section("Element") {
                LabeledContent("Path") { Text(element.path).font(.caption.monospaced()).multilineTextAlignment(.trailing) }
                LabeledContent("Tag") { Text("<\(element.tag)>").font(.callout.monospaced()) }
                if !element.elementID.isEmpty { LabeledContent("ID") { Text("#\(element.elementID)").font(.callout.monospaced()) } }
                if !element.classes.isEmpty { LabeledContent("Classes") { Text(element.classes.map { "." + $0 }.joined(separator: " ")).font(.callout.monospaced()) } }
                LabeledContent("Box") {
                    Text("\(Int(element.box.width)) × \(Int(element.box.height)) at (\(Int(element.box.minX)), \(Int(element.box.minY)))").font(.callout.monospaced())
                }
            }
            Section("Computed Styles") {
                ForEach(element.styles.filter { !$0.value.isEmpty }) { item in
                    HStack(alignment: .top) {
                        Text(item.name).font(.caption.monospaced()).foregroundStyle(.secondary)
                        Spacer()
                        if let swatch = cssColor(item.value) {
                            RoundedRectangle(cornerRadius: 3).fill(swatch).frame(width: 14, height: 14)
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.primary.opacity(0.2)))
                        }
                        Text(item.value).font(.caption.monospaced()).multilineTextAlignment(.trailing).textSelection(.enabled)
                    }
                }
            }
            Section("HTML") {
                ScrollView(.horizontal) {
                    Text(element.html).font(.system(.caption, design: .monospaced)).textSelection(.enabled).padding(.vertical, 4)
                }
                Button { UIPasteboard.general.string = element.html; app.showToast("HTML copied") } label: { Label("Copy HTML", systemImage: "doc.on.doc") }
            }
            Section {
                Text("The inspector shows the selected element's markup and computed CSS. It is not the full Safari Web Inspector; for that, connect a Mac and use Safari › Develop.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("<\(element.tag)>")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            ToolbarItem(placement: .cancellationAction) {
                Button("Stop Inspecting") { app.preview.isInspecting = false; dismiss() }
            }
        }
    }

    private func cssColor(_ value: String) -> Color? {
        guard value.hasPrefix("rgb") else { return nil }
        let numbers = value.split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Double($0) }
        guard numbers.count >= 3 else { return nil }
        let alpha = numbers.count >= 4 ? numbers[3] : 1
        if alpha == 0 { return nil }
        return Color(red: numbers[0] / 255, green: numbers[1] / 255, blue: numbers[2] / 255, opacity: alpha)
    }
}
