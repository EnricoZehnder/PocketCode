import SwiftUI

struct PaletteCommand: Identifiable {
    let id: String
    let title: String
    let symbol: String
    var detail: String? = nil
    var shortcut: String? = nil
    let run: @MainActor () -> Void
}

/// VS Code-style command palette: run commands, open files and switch projects.
/// Prefix the query with ">" to show only commands, "@" for projects.
struct CommandPaletteView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var files: [SearchHit] = []
    @State private var textHits: [TextHit] = []
    @FocusState private var focused: Bool

    struct TextHit: Identifiable, Sendable {
        let id = UUID()
        let url: URL
        let path: String
        let line: Int
        let preview: String
    }

    var body: some View {
        NavigationStack {
            List {
                let q = query.trimmingCharacters(in: .whitespaces)
                let mode: Character? = q.first.flatMap { ">@#".contains($0) ? $0 : nil }
                let term = mode == nil ? q : String(q.dropFirst()).trimmingCharacters(in: .whitespaces)
                let commands = allCommands.filter { term.isEmpty || $0.title.localizedCaseInsensitiveContains(term) }

                if q.isEmpty {
                    let recent = app.recentCommands.compactMap { id in allCommands.first { $0.id == id } }
                    if !recent.isEmpty {
                        Section("Recently Used") { ForEach(recent) { commandRow($0) } }
                    }
                }
                if mode == nil || mode == ">" {
                    if !commands.isEmpty { Section("Commands") { ForEach(commands) { commandRow($0) } } }
                }
                if (mode == nil && !term.isEmpty) || mode == "@" {
                    let projects = app.projects.projects.filter { term.isEmpty || $0.name.localizedCaseInsensitiveContains(term) }
                    if !projects.isEmpty {
                        Section("Projects") {
                            ForEach(projects.prefix(20)) { p in
                                Button { finish { app.openProject(p) } } label: { Label(p.name, systemImage: p.template.symbol) }
                            }
                        }
                    }
                }
                if mode == nil, !files.isEmpty {
                    Section("Files") {
                        ForEach(files.prefix(40)) { hit in
                            Button { finish { app.openFile(hit.url) } } label: {
                                Label {
                                    VStack(alignment: .leading) {
                                        Text(hit.url.lastPathComponent)
                                        Text(hit.path).font(.caption).foregroundStyle(.secondary)
                                    }
                                } icon: { Image(systemName: CodeLanguage.detect(fileName: hit.url.lastPathComponent).symbolName) }
                            }
                        }
                    }
                }
                if mode == "#" {
                    Section(term.count < 2 ? "Type at least 2 characters to search in files" : "Text Matches (\(textHits.count))") {
                        ForEach(textHits) { hit in
                            Button { finish { openTextHit(hit) } } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(hit.preview).font(.caption.monospaced()).lineLimit(1)
                                    Text("\(hit.path):\(hit.line)").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .safeAreaInset(edge: .top) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search commands, files…  ( > commands  @ projects  # text )", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused)
                        .submitLabel(.go)
                        .onSubmit { runFirst() }
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) } }
                }
                .padding(12)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal)
                .padding(.top, 8)
            }
            .navigationTitle("Command Palette")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .onAppear { focused = true }
            .task(id: query) { await search() }
        }
    }

    private func commandRow(_ c: PaletteCommand) -> some View {
        Button {
            if c.id == "search" { query = "#"; return }
            app.recordCommand(c.id)
            finish(c.run)
        } label: {
            HStack {
                Label(c.title, systemImage: c.symbol).foregroundStyle(.primary)
                Spacer()
                if let detail = c.detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                if let s = c.shortcut { Text(s).font(.caption.monospaced()).foregroundStyle(.tertiary) }
            }
        }
    }

    private func finish(_ action: @escaping @MainActor () -> Void) {
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            action()
        }
    }

    private func runFirst() {
        let q = query.trimmingCharacters(in: .whitespaces)
        let term = q.hasPrefix(">") ? String(q.dropFirst()).trimmingCharacters(in: .whitespaces) : q
        if let c = allCommands.first(where: { term.isEmpty || $0.title.localizedCaseInsensitiveContains(term) }), q.hasPrefix(">") || files.isEmpty {
            app.recordCommand(c.id); finish(c.run)
        } else if let f = files.first {
            finish { app.openFile(f.url) }
        }
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard let project = app.currentProject else { files = []; textHits = []; return }
        let root = app.projectRoot(project)
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        if q.hasPrefix("#") {
            let term = String(q.dropFirst()).trimmingCharacters(in: .whitespaces)
            guard term.count >= 2 else { textHits = []; return }
            textHits = await IO.value { Self.grep(term, root: root) }
            files = []
        } else if !q.isEmpty, !q.hasPrefix(">"), !q.hasPrefix("@") {
            files = await IO.value {
                FileService.allFiles(in: root, showHidden: false).filter { $0.relativePath.localizedCaseInsensitiveContains(q) }
                    .sorted { $0.relativePath.count < $1.relativePath.count }.prefix(40).map { SearchHit(url: $0.url, path: $0.relativePath) }
            }
        } else {
            files = []
            textHits = []
        }
    }

    nonisolated static func grep(_ term: String, root: URL) -> [TextHit] {
        var hits: [TextHit] = []
        for file in FileService.allFiles(in: root, showHidden: false, limit: 5000) {
            guard let size = try? file.url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 2_000_000,
                  let decoded = try? TextFileCodec.read(url: file.url, fallback: .utf8) else { continue }
            var lineNo = 0
            decoded.text.enumerateLines { line, stop in
                lineNo += 1
                if line.localizedCaseInsensitiveContains(term) {
                    hits.append(TextHit(url: file.url, path: file.relativePath, line: lineNo, preview: line.trimmingCharacters(in: .whitespaces)))
                    if hits.count >= 200 { stop = true }
                }
            }
            if hits.count >= 200 { break }
        }
        return hits
    }

    private func openTextHit(_ hit: TextHit) {
        app.openFile(hit.url)
        Task {
            for _ in 0..<20 {
                if let doc = app.editor.activeDocument, doc.url.standardizedFileURL == hit.url.standardizedFileURL, let tv = doc.textView {
                    _ = tv.goToLine(hit.line - 1, select: .line)
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private var allCommands: [PaletteCommand] {
        var list: [PaletteCommand] = []
        let doc = app.editor.activeDocument
        list.append(PaletteCommand(id: "preview", title: "Open Preview", symbol: "eye", shortcut: "⌘R") { app.showPreview() })
        list.append(PaletteCommand(id: "split", title: "Toggle Split Preview", symbol: "rectangle.split.1x2") {
            if app.showSplitPreview { app.showSplitPreview = false } else { app.showPreview(split: true); app.selectedTab = .editor }
        })
        list.append(PaletteCommand(id: "refresh", title: "Refresh Preview", symbol: "arrow.clockwise") { app.preview.reload() })
        list.append(PaletteCommand(id: "autorefresh", title: app.preview.autoRefresh ? "Disable Auto Refresh" : "Enable Auto Refresh", symbol: "bolt.horizontal.circle") {
            app.preview.autoRefresh.toggle()
        })
        list.append(PaletteCommand(id: "console", title: "Toggle Console", symbol: "terminal", shortcut: "⇧⌘C") { app.showConsole.toggle() })
        if let doc {
            list.append(PaletteCommand(id: "format", title: "Format Document", symbol: "text.alignleft", detail: JSToolbox.prettierParser(for: doc.name) == nil ? "unsupported" : "Prettier", shortcut: "⇧⌘F") {
                Task { await app.editor.format(doc) }
            })
            list.append(PaletteCommand(id: "save", title: "Save File", symbol: "square.and.arrow.down", shortcut: "⌘S") { Task { await app.editor.save(doc) } })
            list.append(PaletteCommand(id: "comment", title: "Toggle Line Comment", symbol: "text.bubble", shortcut: "⌘/") { doc.toggleComment() })
            if doc.language.execution == .runnable {
                list.append(PaletteCommand(id: "run", title: "Run \(doc.name) with JavaScriptCore", symbol: "play.fill") {
                    Task { await app.editor.run(doc, console: app.console); app.showConsole = true }
                })
            }
            list.append(PaletteCommand(id: "search", title: "Search in Files…", symbol: "text.magnifyingglass") { })
        }
        list.append(PaletteCommand(id: "saveall", title: "Save All", symbol: "square.and.arrow.down.on.square") { Task { await app.editor.saveAll() } })
        if app.currentProject != nil {
            list.append(PaletteCommand(id: "newfile", title: "New File…", symbol: "doc.badge.plus") { app.pendingNewFile = true; app.selectedTab = .editor })
        }
        list.append(PaletteCommand(id: "newproject", title: "New Project…", symbol: "plus.square.on.square") { app.selectedTab = .projects; app.pendingNewProject = true })
        list.append(PaletteCommand(id: "projects", title: "Switch Project…", symbol: "folder") { app.selectedTab = .projects })
        for theme in EditorThemeID.allCases {
            list.append(PaletteCommand(id: "theme.\(theme.rawValue)", title: "Theme: \(theme.label)", symbol: "paintpalette") { app.settings.editorTheme = theme })
        }
        list.append(PaletteCommand(id: "appearance", title: "Toggle Light/Dark Appearance", symbol: "circle.lefthalf.filled") {
            app.settings.colorScheme = app.settings.colorScheme == .light ? .dark : .light
        })
        list.append(PaletteCommand(id: "wrap", title: app.settings.wordWrap ? "Disable Word Wrap" : "Enable Word Wrap", symbol: "text.word.spacing") { app.settings.wordWrap.toggle() })
        list.append(PaletteCommand(id: "fontup", title: "Increase Font Size", symbol: "textformat.size.larger") { app.settings.fontSize = min(28, app.settings.fontSize + 1) })
        list.append(PaletteCommand(id: "fontdown", title: "Decrease Font Size", symbol: "textformat.size.smaller") { app.settings.fontSize = max(9, app.settings.fontSize - 1) })
        list.append(PaletteCommand(id: "settings", title: "Open Settings", symbol: "gearshape") { app.selectedTab = .settings })
        list.append(PaletteCommand(id: "github", title: "GitHub Account", symbol: "arrow.triangle.branch") { app.selectedTab = .settings; app.settingsRoute = .github })
        return list
    }
}
