import SwiftUI
@preconcurrency import Runestone

/// Hosts the active document's Runestone `TextView`. Each document owns its view, so switching
/// tabs just swaps the subview and nothing is rebuilt per keystroke.
struct CodeEditorHost: UIViewRepresentable {
    let document: EditorDocument

    final class Container: UIView {
        weak var hosted: UIView?
    }

    func makeUIView(context: Context) -> Container {
        let c = Container()
        c.backgroundColor = .clear
        return c
    }

    func updateUIView(_ container: Container, context: Context) {
        guard let view = document.textView else { return }
        if container.hosted !== view {
            container.hosted?.removeFromSuperview()
            view.frame = container.bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            container.addSubview(view)
            container.hosted = view
        }
    }
}

struct EditorScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var showExplorer = false
    @State private var showGoToLine = false
    @State private var goToLineText = ""
    @State private var showSourceControl = false
    @State private var closingDirty: EditorDocument?
    @State private var namePrompt: NamePrompt?

    var body: some View {
        NavigationStack {
            Group {
                if let project = app.currentProject {
                    editorBody(project)
                } else {
                    EmptyStateView(symbol: "chevron.left.forwardslash.chevron.right", title: "No Project Open",
                                   message: "Open a project to start editing. Tap the eye in the toolbar to preview it.",
                                   actionTitle: "Browse Projects") { app.selectedTab = .projects }
                        .screenBackground()
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showExplorer) {
                if let project = app.currentProject {
                    NavigationStack { FileExplorerView(project: project, root: app.projectRoot(project)) }
                        .presentationDetents([.medium, .large])
                        .presentationDragIndicator(.visible)
                }
            }
            .sheet(isPresented: $showSourceControl) {
                if let project = app.currentProject { NavigationStack { SourceControlView(projectID: project.id) } }
            }
            .namePrompt($namePrompt)
            .onChange(of: app.pendingNewFile, initial: true) { _, pending in
                guard pending else { return }
                app.pendingNewFile = false
                newFileAtRoot()
            }
            .alert("Go to Line", isPresented: $showGoToLine) {
                TextField("Line number", text: $goToLineText).keyboardType(.numberPad)
                Button("Cancel", role: .cancel) {}
                Button("Go") { goToLine() }
            } message: {
                if let doc = app.editor.activeDocument, let tv = doc.textView {
                    Text("Enter a line between 1 and \(tv.lineCountEstimate).")
                }
            }
            .confirmationDialog("Save changes to “\(closingDirty?.name ?? "")”?", isPresented: Binding(get: { closingDirty != nil }, set: { if !$0 { closingDirty = nil } }), titleVisibility: .visible) {
                Button("Save") { if let d = closingDirty { Task { await app.editor.close(d) } }; closingDirty = nil }
                Button("Discard Changes", role: .destructive) {
                    if let d = closingDirty { d.isDirty = false; Task { await app.editor.close(d) } }
                    closingDirty = nil
                }
            }
        }
    }

    // MARK: Layout

    @ViewBuilder
    private func editorBody(_ project: ProjectMeta) -> some View {
        let docs = app.editor.documents(in: project.id)
        VStack(spacing: 0) {
            if !docs.isEmpty { TabStrip(documents: docs, onClose: requestClose) }
            if app.editor.find.isVisible { FindBar() }
            let split = app.showSplitPreview
            let landscape = verticalSizeClass == .compact
            Group {
                if split && landscape {
                    HStack(spacing: 0) {
                        editorArea(project)
                        Divider()
                        SplitPreviewPane()
                    }
                } else if split {
                    VStack(spacing: 0) {
                        editorArea(project)
                        Divider()
                        SplitPreviewPane().frame(maxHeight: .infinity)
                    }
                } else {
                    editorArea(project)
                }
            }
            if let doc = app.editor.activeDocument, doc.projectID == project.id { StatusBar(document: doc) }
        }
        .background(Color(hex: app.editor.currentConfig.themeID.palette.background).ignoresSafeArea())
        .background { shortcutButtons }
    }

    @ViewBuilder
    private func editorArea(_ project: ProjectMeta) -> some View {
        if let doc = app.editor.activeDocument, doc.projectID == project.id {
            ZStack {
                if let error = doc.loadError {
                    EmptyStateView(symbol: "exclamationmark.triangle", title: "Can't Open File", message: error,
                                   actionTitle: "Close Tab") { Task { await app.editor.close(doc) } }
                } else if doc.isLoading {
                    ProgressView()
                } else {
                    CodeEditorHost(document: doc)
                        .id(doc.id)
                        .ignoresSafeArea(.container, edges: .bottom)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            EmptyStateView(symbol: "doc.text.magnifyingglass", title: "No File Open",
                           message: "Choose a file from the explorer.", actionTitle: "Show Explorer") { showExplorer = true }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if let project = app.currentProject {
            ToolbarItem(placement: .topBarLeading) {
                Button { showExplorer = true } label: { Image(systemName: "sidebar.left") }
                    .accessibilityLabel("File Explorer")
            }
            ToolbarItem(placement: .principal) {
                Menu {
                    ForEach(app.projects.recentProjects(limit: 6).filter { $0.id != project.id }) { p in
                        Button { app.openProject(p) } label: { Label(p.name, systemImage: p.template.symbol) }
                    }
                    Divider()
                    Button { app.selectedTab = .projects } label: { Label("All Projects", systemImage: "folder") }
                } label: {
                    HStack(spacing: 4) {
                        Text(project.name).font(.headline).lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let doc = app.editor.activeDocument, doc.language.execution == .runnable {
                    Button {
                        Task { await app.editor.run(doc, console: app.console); app.showConsole = true }
                    } label: { Image(systemName: "play.fill") }
                        .accessibilityLabel("Run with JavaScriptCore")
                }
                Button { app.showPreview() } label: {
                    Image(systemName: "eye")
                        .fontWeight(.semibold)
                }
                .accessibilityLabel("Preview")
                .contextMenu {
                    Button { app.showPreview() } label: { Label("Fullscreen Preview", systemImage: "eye") }
                    Button { app.showPreview(split: true) } label: { Label("Split Preview", systemImage: "rectangle.split.1x2") }
                }
                moreMenu
            }
        }
    }

    private var moreMenu: some View {
        let doc = app.editor.activeDocument
        return Menu {
            if let doc {
                ControlGroup {
                    Button { doc.textView?.undoManager?.undo(); doc.updateUndoState() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                        .disabled(!doc.canUndo)
                    Button { doc.textView?.undoManager?.redo(); doc.updateUndoState() } label: { Label("Redo", systemImage: "arrow.uturn.forward") }
                        .disabled(!doc.canRedo)
                    Button { Task { await app.editor.save(doc) } } label: { Label("Save", systemImage: "square.and.arrow.down") }
                }
                Button { openFind(replace: false) } label: { Label("Find", systemImage: "magnifyingglass") }
                Button { openFind(replace: true) } label: { Label("Find & Replace", systemImage: "arrow.left.arrow.right") }
                Button { goToLineText = ""; showGoToLine = true } label: { Label("Go to Line", systemImage: "arrow.right.to.line") }
                Divider()
                Button { Task { await app.editor.format(doc) } } label: {
                    Label(doc.selectionLength > 0 ? "Format Selection" : "Format Document", systemImage: "text.alignleft")
                }
                .disabled(JSToolbox.prettierParser(for: doc.name) == nil)
                Button { app.editor.normalizeIndentation(doc) } label: { Label("Normalize Indentation", systemImage: "increase.indent") }
                Button { doc.toggleComment() } label: { Label("Toggle Comment", systemImage: "text.bubble") }
                Divider()
            }
            Button {
                withAnimation(app.animation) {
                    if app.showSplitPreview { app.showSplitPreview = false } else { app.showPreview(split: true) }
                }
            } label: { Label(app.showSplitPreview ? "Hide Split Preview" : "Split Preview", systemImage: "rectangle.split.1x2") }
            Button { app.showConsole = true } label: { Label("Console", systemImage: "terminal") }
            Button { app.showPalette = true } label: { Label("Command Palette", systemImage: "command") }
            if app.currentProject?.github != nil {
                Button { showSourceControl = true } label: { Label("Source Control", systemImage: "arrow.triangle.branch") }
            }
            if let doc {
                Divider()
                Menu {
                    ForEach(TextEncodingChoice.allCases) { choice in
                        Button(choice.label) { Task { await app.editor.reopen(doc, with: choice.encoding) } }
                    }
                } label: { Label("Reopen with Encoding", systemImage: "character.book.closed") }
                Menu {
                    ForEach(TextEncodingChoice.allCases) { choice in
                        Button(choice.label) { Task { await app.editor.changeEncoding(doc, to: choice.encoding) } }
                    }
                } label: { Label("Save with Encoding", systemImage: "character.cursor.ibeam") }
                Button { requestClose(doc) } label: { Label("Close Tab", systemImage: "xmark") }
                Button { Task { await app.editor.closeOthers(doc) } } label: { Label("Close Other Tabs", systemImage: "xmark.square") }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("More")
    }

    /// Hidden buttons providing hardware keyboard shortcuts.
    @ViewBuilder
    private var shortcutButtons: some View {
        if app.settings.hardwareShortcuts {
            Group {
                Button("Save") { if let d = app.editor.activeDocument { Task { await app.editor.save(d) } } }.keyboardShortcut("s")
                Button("Save All") { Task { await app.editor.saveAll() } }.keyboardShortcut("s", modifiers: [.command, .option])
                Button("Find") { openFind(replace: false) }.keyboardShortcut("f")
                Button("Replace") { openFind(replace: true) }.keyboardShortcut("f", modifiers: [.command, .option])
                Button("Find Next") { app.editor.find.next(in: app.editor.activeDocument) }.keyboardShortcut("g")
                Button("Find Previous") { app.editor.find.previous(in: app.editor.activeDocument) }.keyboardShortcut("g", modifiers: [.command, .shift])
                Button("Go to Line") { goToLineText = ""; showGoToLine = true }.keyboardShortcut("l")
                Button("Palette") { app.showPalette = true }.keyboardShortcut("p", modifiers: [.command, .shift])
                Button("Quick Open") { app.showPalette = true }.keyboardShortcut("p")
                Button("Preview") { app.showPreview() }.keyboardShortcut("r")
                Button("Format") { if let d = app.editor.activeDocument { Task { await app.editor.format(d) } } }.keyboardShortcut("f", modifiers: [.command, .shift])
                Button("Comment") { app.editor.activeDocument?.toggleComment() }.keyboardShortcut("/")
                Button("Close Tab") { if let d = app.editor.activeDocument { requestClose(d) } }.keyboardShortcut("w")
                Button("Explorer") { showExplorer = true }.keyboardShortcut("e", modifiers: [.command, .shift])
                Button("Console") { app.showConsole.toggle() }.keyboardShortcut("c", modifiers: [.command, .shift])
            }
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func openFind(replace: Bool) {
        let find = app.editor.find
        if let doc = app.editor.activeDocument, let tv = doc.textView, tv.selectedRange.length > 0, tv.selectedRange.length < 200,
           let selected = tv.text(in: tv.selectedRange), !selected.contains("\n") {
            find.query = selected
        }
        find.showReplace = replace
        withAnimation(app.animation) { find.isVisible = true }
        find.search(in: app.editor.activeDocument)
    }

    private func goToLine() {
        guard let line = Int(goToLineText.trimmingCharacters(in: .whitespaces)), let tv = app.editor.activeDocument?.textView else { return }
        if !tv.goToLine(max(0, line - 1)) {
            app.presentError(title: "Invalid Line", message: "Line \(line) doesn't exist in this file.")
        }
    }

    private func newFileAtRoot() {
        guard let project = app.currentProject else { return }
        let root = app.projectRoot(project)
        namePrompt = NamePrompt(title: "New File", message: "Created in the project root.", initial: "untitled.\(app.settings.defaultNewFileExtension)") { name in
            Task {
                do {
                    let url = try await IO.run { try FileService.createFile(named: name, in: root) }
                    app.openFile(url)
                } catch { app.present(error, title: "Couldn't Create File") }
            }
        }
    }

    private func requestClose(_ doc: EditorDocument) {
        if doc.isDirty && !app.settings.autoSave { closingDirty = doc } else { Task { await app.editor.close(doc) } }
    }
}

extension TextView {
    /// Number of lines, derived from the last character offset (cheap; no text copy).
    var lineCountEstimate: Int {
        let end = offset(from: beginningOfDocument, to: endOfDocument)
        return (textLocation(at: end)?.lineNumber ?? 0) + 1
    }
}

// MARK: - Tab strip

struct TabStrip: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    let documents: [EditorDocument]
    let onClose: (EditorDocument) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(documents) { doc in
                        tab(doc).id(doc.id)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
            .onChange(of: app.editor.activeID) { _, id in
                if let id { withAnimation(app.animation) { proxy.scrollTo(id, anchor: .center) } }
            }
        }
        .background(Color(hex: app.editor.currentConfig.themeID.palette.gutter))
        .overlay(alignment: .bottom) { Divider() }
    }

    private func tab(_ doc: EditorDocument) -> some View {
        let active = doc.id == app.editor.activeID
        return HStack(spacing: 6) {
            Image(systemName: doc.language.symbolName).font(.caption2).foregroundStyle(.secondary)
            Text(doc.name)
                .font(.system(size: 13, weight: active ? .semibold : .regular, design: .monospaced))
                .lineLimit(1)
            Button { onClose(doc) } label: {
                ZStack {
                    if doc.isDirty {
                        Circle().fill(Color.orange).frame(width: 7, height: 7)
                    } else {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(doc.isDirty ? "Unsaved changes. Close \(doc.name)" : "Close \(doc.name)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 7)
        .background(active ? app.accentColor.opacity(0.16) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .bottom) {
            if active { Capsule().fill(app.accentColor).frame(height: 2).padding(.horizontal, 8) }
        }
        .contentShape(Rectangle())
        .onTapGesture { app.editor.activate(doc) }
        .contextMenu {
            Button { onClose(doc) } label: { Label("Close", systemImage: "xmark") }
            Button { Task { await app.editor.closeOthers(doc) } } label: { Label("Close Others", systemImage: "xmark.square") }
            Button { Task { await app.editor.save(doc) } } label: { Label("Save", systemImage: "square.and.arrow.down") }
            if PreviewEntryResolver.previewableExtensions.contains((doc.name as NSString).pathExtension.lowercased()) {
                Button { app.previewFile(doc.relativePath) } label: { Label("Preview This File", systemImage: "eye") }
            }
        }
    }
}

// MARK: - Find bar

struct FindBar: View {
    @Environment(AppModel.self) private var app
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var find = app.editor.find
        let doc = app.editor.activeDocument
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find", text: $find.query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.system(.callout, design: .monospaced))
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit { find.next(in: doc) }
                Text(find.regexError ?? (find.query.isEmpty ? "" : "\(find.currentIndex.map { "\($0 + 1)/" } ?? "")\(find.matchCount)"))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(find.regexError == nil ? Color.secondary : Color.red)
                Button { find.previous(in: doc) } label: { Image(systemName: "chevron.up") }.disabled(find.matchCount == 0)
                Button { find.next(in: doc) } label: { Image(systemName: "chevron.down") }.disabled(find.matchCount == 0)
                Menu {
                    Toggle("Match Case", isOn: $find.caseSensitive)
                    Toggle("Whole Word", isOn: $find.wholeWord)
                    Toggle("Regular Expression", isOn: $find.useRegex)
                    Toggle("Replace", isOn: $find.showReplace)
                } label: { Image(systemName: "slider.horizontal.3") }
                Button { withAnimation(app.animation) { find.close(doc) } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .accessibilityLabel("Close Find")
            }
            if find.showReplace {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.turn.down.right").foregroundStyle(.secondary)
                    TextField(find.useRegex ? "Replace ($1 for groups)" : "Replace", text: $find.replacement)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.callout, design: .monospaced))
                    Button("Replace") { find.replaceCurrent(in: doc) }.disabled(find.currentIndex == nil)
                    Button("All") {
                        let n = find.replaceAll(in: doc)
                        app.showToast("Replaced \(n) occurrence\(n == 1 ? "" : "s")")
                    }
                    .disabled(find.matchCount == 0)
                }
                .font(.callout)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .onChange(of: find.query) { _, _ in find.search(in: doc) }
        .onChange(of: find.caseSensitive) { _, _ in find.search(in: doc) }
        .onChange(of: find.wholeWord) { _, _ in find.search(in: doc) }
        .onChange(of: find.useRegex) { _, _ in find.search(in: doc) }
        .onAppear { focused = true }
    }
}

// MARK: - Status bar

struct StatusBar: View {
    @Environment(AppModel.self) private var app
    let document: EditorDocument

    var body: some View {
        HStack(spacing: 12) {
            if let issue = document.syntaxIssue {
                Button {
                    _ = document.textView?.goToLine(issue.line - 1)
                    app.presentError(title: "Syntax Error on Line \(issue.line)", message: issue.message)
                } label: {
                    Label("Ln \(issue.line)", systemImage: "xmark.octagon.fill").foregroundStyle(.red)
                }
                .accessibilityLabel("Syntax error on line \(issue.line)")
            } else if [.json, .javascript, .typescript].contains(document.language), app.settings.syntaxCheck {
                Image(systemName: "checkmark.circle").foregroundStyle(.green).accessibilityLabel("No syntax errors")
            }
            Text("Ln \(document.cursorLine), Col \(document.cursorColumn)")
            if document.selectionLength > 0 { Text("(\(document.selectionLength) sel)") }
            Spacer()
            if let msg = document.lastSaveError {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(msg)
            } else if document.isSaving {
                ProgressView().controlSize(.mini)
            } else if document.isDirty {
                Text("Edited").foregroundStyle(.orange)
            }
            Text(app.settings.useSpaces ? "Spaces: \(app.settings.tabSize)" : "Tabs: \(app.settings.tabSize)")
            Text(TextFileCodec.encodingName(document.encoding))
            Text(document.lineEnding.rawValue)
            Text(document.language.displayName).foregroundStyle(app.accentColor)
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Color(hex: app.editor.currentConfig.themeID.palette.gutter))
        .overlay(alignment: .top) { Divider() }
    }
}
