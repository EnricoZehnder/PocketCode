import SwiftUI
import UniformTypeIdentifiers

struct FileRow: Identifiable {
    var node: FileNode
    var depth: Int
    var id: URL { node.url }
}

struct SearchHit: Identifiable, Sendable {
    var url: URL
    var path: String
    var id: URL { url }
}

struct InfoRow: Identifiable, Sendable {
    var label: String
    var value: String
    var id: String { label }
}

/// Lazily loaded file tree for one project.
@MainActor
@Observable
final class FileTreeModel {
    let root: URL
    private(set) var children: [URL: [FileNode]] = [:]
    var expanded: Set<URL> = []
    var sort: FileSortOrder = .name
    var showHidden = false
    var clipboard: (urls: [URL], cut: Bool)?
    var searchText = ""
    private(set) var searchResults: [SearchHit] = []
    private var searchTask: Task<Void, Never>?

    init(root: URL) {
        self.root = root.standardizedFileURL
    }

    func load(_ directory: URL) async {
        let dir = directory.standardizedFileURL
        let hidden = showHidden
        let order = sort
        do {
            let nodes = try await IO.run { try FileService.list(directory: dir, showHidden: hidden, sort: order) }
            children[dir] = nodes
        } catch {
            children[dir] = []
        }
    }

    func reload() async {
        let dirs = [root] + expanded.sorted { $0.path < $1.path }
        for dir in dirs where dir == root || FileManager.default.fileExists(atPath: dir.path) { await load(dir) }
        expanded = expanded.filter { FileManager.default.fileExists(atPath: $0.path) }
        if !searchText.isEmpty { runSearch() }
    }

    func toggle(_ node: FileNode) {
        let url = node.url.standardizedFileURL
        if expanded.contains(url) {
            expanded.remove(url)
        } else {
            expanded.insert(url)
            if children[url] == nil { Task { await load(url) } }
        }
    }

    /// Visible rows (depth-first over expanded folders).
    func rows() -> [FileRow] {
        var out: [FileRow] = []
        func walk(_ dir: URL, _ depth: Int) {
            for node in children[dir] ?? [] {
                out.append(FileRow(node: node, depth: depth))
                if node.isDirectory, expanded.contains(node.url.standardizedFileURL) { walk(node.url.standardizedFileURL, depth + 1) }
            }
        }
        walk(root, 0)
        return out
    }

    func runSearch() {
        searchTask?.cancel()
        let q = searchText.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { searchResults = []; return }
        let root = root
        let hidden = showHidden
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let results = await IO.value {
                FileService.allFiles(in: root, showHidden: hidden).filter { $0.relativePath.localizedCaseInsensitiveContains(q) }.prefix(300).map { SearchHit(url: $0.url, path: $0.relativePath) }
            }
            guard !Task.isCancelled else { return }
            searchResults = results
        }
    }
}

struct FileExplorerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let project: ProjectMeta
    @State private var model: FileTreeModel
    @State private var namePrompt: NamePrompt?
    @State private var pendingDelete: FileNode?
    @State private var share: ShareItem?
    @State private var importTarget: URL?
    @State private var zipImportTarget: URL?
    @State private var details: FileNode?
    @State private var showSourceControl = false

    init(project: ProjectMeta, root: URL) {
        self.project = project
        _model = State(initialValue: FileTreeModel(root: root))
    }

    var body: some View {
        List {
            if model.searchText.isEmpty {
                let rows = model.rows()
                if rows.isEmpty {
                    EmptyStateView(symbol: "doc.badge.plus", title: "Empty Project", message: "Create or import a file to get started.", actionTitle: "New File") {
                        newFile(in: model.root)
                    }
                }
                ForEach(rows) { row in
                    rowView(row.node, depth: row.depth)
                }
            } else {
                ForEach(model.searchResults) { result in
                    Button {
                        open(result.url)
                    } label: {
                        Label {
                            VStack(alignment: .leading) {
                                Text(result.url.lastPathComponent)
                                Text(result.path).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: CodeLanguage.detect(fileName: result.url.lastPathComponent).symbolName)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 34)
        .searchable(text: $model.searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search files")
        .onChange(of: model.searchText) { _, _ in model.runSearch() }
        .navigationTitle(project.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            ToolbarItem(placement: .primaryAction) { addMenu(for: model.root) }
            ToolbarItem(placement: .secondaryAction) {
                Menu {
                    Picker("Sort", selection: $model.sort) {
                        ForEach(FileSortOrder.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("Show Hidden Files", isOn: $model.showHidden)
                    if model.clipboard != nil {
                        Button { paste(into: model.root) } label: { Label("Paste in Project Root", systemImage: "doc.on.clipboard") }
                    }
                    if project.github != nil {
                        Button { showSourceControl = true } label: { Label("Source Control", systemImage: "arrow.triangle.branch") }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .dropDestination(for: String.self) { items, _ in
            move(items, into: model.root)
        }
        .task {
            model.showHidden = app.settings.showHiddenFiles
            await model.load(model.root)
        }
        .onChange(of: model.sort) { _, _ in Task { await model.reload() } }
        .onChange(of: model.showHidden) { _, _ in Task { await model.reload() } }
        .namePrompt($namePrompt)
        .sheet(item: $share) { ShareSheet(items: $0.items) }
        .sheet(item: $details) { node in NavigationStack { FileDetailsView(node: node, root: model.root) } .presentationDetents([.medium, .large]) }
        .sheet(isPresented: $showSourceControl) { NavigationStack { SourceControlView(projectID: project.id) } }
        .fileImporter(isPresented: Binding(get: { importTarget != nil }, set: { if !$0 { importTarget = nil } }),
                      allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            let target = importTarget ?? model.root
            importTarget = nil
            importFiles(result, into: target)
        }
        .fileImporter(isPresented: Binding(get: { zipImportTarget != nil }, set: { if !$0 { zipImportTarget = nil } }),
                      allowedContentTypes: [.zip], allowsMultipleSelection: false) { result in
            let target = zipImportTarget ?? model.root
            zipImportTarget = nil
            extractZip(result, into: target)
        }
        .confirmationDialog("Delete “\(pendingDelete?.name ?? "")”?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let n = pendingDelete { delete(n) } }
        } message: {
            Text(pendingDelete?.isDirectory == true ? "The folder and everything inside it will be deleted." : "This file will be deleted permanently.")
        }
    }

    // MARK: Rows

    private func rowView(_ node: FileNode, depth: Int) -> some View {
        let isOpen = app.editor.activeDocument?.url.standardizedFileURL == node.url.standardizedFileURL
        let dirty = app.editor.documents.first { $0.url.standardizedFileURL == node.url.standardizedFileURL }?.isDirty ?? false
        return Button {
            if node.isDirectory { withAnimation(app.animation) { model.toggle(node) } } else { open(node.url) }
        } label: {
            HStack(spacing: 8) {
                if node.isDirectory {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(model.expanded.contains(node.url.standardizedFileURL) ? 90 : 0))
                        .frame(width: 12)
                } else {
                    Spacer().frame(width: 12)
                }
                Image(systemName: node.isDirectory ? "folder.fill" : node.language.symbolName)
                    .foregroundStyle(node.isDirectory ? Color.accentColor : iconColor(node))
                    .frame(width: 20)
                Text(node.name)
                    .font(.system(.subheadline, design: .monospaced))
                    .foregroundStyle(node.isHidden ? .secondary : .primary)
                    .fontWeight(isOpen ? .semibold : .regular)
                    .lineLimit(1)
                if dirty { Circle().fill(Color.orange).frame(width: 6, height: 6) }
                if project.entryFile == FileService.relativePath(of: node.url, in: model.root) {
                    Image(systemName: "eye.fill").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.leading, CGFloat(depth) * 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(isOpen ? Color.accentColor.opacity(0.12) : Color.clear)
        .draggable(node.url.path)
        .modifier(FolderDrop(node: node) { items in move(items, into: node.url) })
        .contextMenu { menu(for: node) }
        .swipeActions {
            Button(role: .destructive) { requestDelete(node) } label: { Label("Delete", systemImage: "trash") }
            Button { rename(node) } label: { Label("Rename", systemImage: "pencil") }.tint(.indigo)
        }
    }

    private func iconColor(_ node: FileNode) -> Color {
        switch node.language {
        case .html: .orange
        case .css: .blue
        case .javascript: .yellow
        case .typescript: .cyan
        case .json: .green
        case .markdown: .mint
        case .python: .teal
        case .swift: .orange
        default: .secondary
        }
    }

    @ViewBuilder
    private func menu(for node: FileNode) -> some View {
        if node.isDirectory {
            addMenuItems(for: node.url)
            Divider()
        } else {
            Button { open(node.url) } label: { Label("Open", systemImage: "doc.text") }
            if PreviewEntryResolver.previewableExtensions.contains(node.url.pathExtension.lowercased()) {
                Button {
                    app.previewFile(FileService.relativePath(of: node.url, in: model.root))
                    dismiss()
                } label: { Label("Preview This File", systemImage: "eye") }
                Button {
                    app.projects.setEntryFile(project, relativePath: FileService.relativePath(of: node.url, in: model.root))
                    app.showToast("Preview entry set to \(node.name)")
                } label: { Label("Set as Preview Entry", systemImage: "star") }
            }
        }
        Button { rename(node) } label: { Label("Rename", systemImage: "pencil") }
        Button { duplicate(node) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
        Button { model.clipboard = ([node.url], false); app.showToast("Copied \(node.name)") } label: { Label("Copy", systemImage: "doc.on.doc") }
        Button { model.clipboard = ([node.url], true); app.showToast("Cut \(node.name)") } label: { Label("Cut", systemImage: "scissors") }
        if node.isDirectory, model.clipboard != nil {
            Button { paste(into: node.url) } label: { Label("Paste", systemImage: "doc.on.clipboard") }
        }
        Button { exportNode(node) } label: { Label(node.isDirectory ? "Export as ZIP" : "Share / Export", systemImage: "square.and.arrow.up") }
        Button { details = node } label: { Label("Get Info", systemImage: "info.circle") }
        Divider()
        Button(role: .destructive) { requestDelete(node) } label: { Label("Delete", systemImage: "trash") }
    }

    private func addMenu(for directory: URL) -> some View {
        Menu { addMenuItems(for: directory) } label: { Image(systemName: "plus") }
            .accessibilityLabel("Add")
    }

    @ViewBuilder
    private func addMenuItems(for directory: URL) -> some View {
        Button { newFile(in: directory) } label: { Label("New File", systemImage: "doc.badge.plus") }
        Button { newFolder(in: directory) } label: { Label("New Folder", systemImage: "folder.badge.plus") }
        Button { importTarget = directory } label: { Label("Import Files", systemImage: "square.and.arrow.down") }
        Button { zipImportTarget = directory } label: { Label("Import ZIP Here", systemImage: "doc.zipper") }
    }

    // MARK: Actions

    private func open(_ url: URL) {
        if FileService.isLikelyImage(url) && url.pathExtension.lowercased() != "svg" {
            details = FileNode(url: url, name: url.lastPathComponent, isDirectory: false, size: FileService.size(of: url), modified: .now)
            return
        }
        app.editor.open(url: url, project: project, root: model.root)
        app.selectedTab = .editor
        dismiss()
    }

    private func newFile(in directory: URL) {
        namePrompt = NamePrompt(title: "New File", message: "Include an extension, e.g. about.html", initial: "untitled.\(app.settings.defaultNewFileExtension)") { name in
            Task {
                do {
                    let url = try await IO.run { try FileService.createFile(named: name, in: directory) }
                    await refresh(expand: directory)
                    open(url)
                } catch { app.present(error, title: "Couldn't Create File") }
            }
        }
    }

    private func newFolder(in directory: URL) {
        namePrompt = NamePrompt(title: "New Folder", initial: "folder") { name in
            Task {
                do {
                    _ = try await IO.run { try FileService.createFolder(named: name, in: directory) }
                    await refresh(expand: directory)
                } catch { app.present(error, title: "Couldn't Create Folder") }
            }
        }
    }

    private func rename(_ node: FileNode) {
        namePrompt = NamePrompt(title: "Rename", initial: node.name, confirm: "Rename") { name in
            Task {
                do {
                    let old = node.url
                    let new = try await IO.run { try FileService.rename(old, to: name) }
                    app.editor.fileWasMoved(from: old, to: new, root: model.root)
                    if let entry = project.entryFile, entry == FileService.relativePath(of: old, in: model.root) {
                        app.projects.setEntryFile(project, relativePath: FileService.relativePath(of: new, in: model.root))
                    }
                    if model.expanded.remove(old.standardizedFileURL) != nil { model.expanded.insert(new.standardizedFileURL) }
                    await model.reload()
                } catch { app.present(error, title: "Rename Failed") }
            }
        }
    }

    private func duplicate(_ node: FileNode) {
        Task {
            do {
                let url = node.url
                _ = try await IO.run { try FileService.duplicate(url) }
                await model.reload()
            } catch { app.present(error, title: "Duplicate Failed") }
        }
    }

    private func requestDelete(_ node: FileNode) {
        if app.settings.confirmBeforeDelete { pendingDelete = node } else { delete(node) }
    }

    private func delete(_ node: FileNode) {
        pendingDelete = nil
        Task {
            do {
                let url = node.url
                try await IO.run { try FileService.delete(url) }
                app.editor.fileWasDeleted(url)
                await model.reload()
            } catch { app.present(error, title: "Delete Failed") }
        }
    }

    private func paste(into directory: URL) {
        guard let clip = model.clipboard else { return }
        Task {
            do {
                for url in clip.urls {
                    if clip.cut {
                        let dest = try await IO.run { try FileService.move(url, into: directory) }
                        app.editor.fileWasMoved(from: url, to: dest, root: model.root)
                    } else {
                        _ = try await IO.run { try FileService.copy(url, into: directory) }
                    }
                }
                if clip.cut { model.clipboard = nil }
                await refresh(expand: directory)
            } catch { app.present(error, title: "Paste Failed") }
        }
    }

    private func move(_ paths: [String], into directory: URL) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue else { return false }
        let rootPath = model.root.path
        let urls = paths.map { URL(fileURLWithPath: $0) }.filter { $0.standardizedFileURL.path.hasPrefix(rootPath + "/") }
        guard !urls.isEmpty else { return false }
        Task {
            do {
                for url in urls {
                    let dest = try await IO.run { try FileService.move(url, into: directory) }
                    app.editor.fileWasMoved(from: url, to: dest, root: model.root)
                }
                await refresh(expand: directory)
            } catch { app.present(error, title: "Move Failed") }
        }
        return true
    }

    private func refresh(expand directory: URL) async {
        let dir = directory.standardizedFileURL
        if dir != model.root { model.expanded.insert(dir) }
        await model.reload()
        await model.load(dir)
    }

    private func importFiles(_ result: Result<[URL], Error>, into directory: URL) {
        switch result {
        case .success(let urls):
            Task {
                var failures: [String] = []
                for url in urls {
                    do { _ = try await IO.run { try FileService.importItem(from: url, into: directory) } }
                    catch { failures.append("\(url.lastPathComponent): \((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)") }
                }
                await refresh(expand: directory)
                if !failures.isEmpty { app.presentError(title: "Some Files Weren't Imported", message: failures.joined(separator: "\n")) }
                else { app.showToast("Imported \(urls.count) item\(urls.count == 1 ? "" : "s")") }
            }
        case .failure(let error):
            app.present(error, title: "Import Failed")
        }
    }

    private func extractZip(_ result: Result<[URL], Error>, into directory: URL) {
        guard case .success(let urls) = result, let url = urls.first else {
            if case .failure(let error) = result { app.present(error, title: "Import Failed") }
            return
        }
        Task {
            do {
                _ = try await IO.run { try ZipService.extract(archive: url, into: directory) }
                await refresh(expand: directory)
                app.showToast("Extracted \(url.lastPathComponent)")
            } catch { app.present(error, title: "Couldn't Extract ZIP") }
        }
    }

    private func exportNode(_ node: FileNode) {
        if !node.isDirectory { share = ShareItem(items: [node.url]); return }
        Task {
            do {
                let url = node.url
                let hidden = app.settings.includeHiddenFilesInExport
                let zip = try await IO.run { try ZipService.zip(folder: url, archiveName: url.lastPathComponent, includeHidden: hidden) }
                share = ShareItem(items: [zip])
            } catch { app.present(error, title: "Export Failed") }
        }
    }
}

/// Lets folder rows accept dragged rows (moving files within the project).
private struct FolderDrop: ViewModifier {
    let node: FileNode
    let perform: ([String]) -> Bool
    @State private var targeted = false

    func body(content: Content) -> some View {
        if node.isDirectory {
            content
                .dropDestination(for: String.self) { items, _ in perform(items) } isTargeted: { targeted = $0 }
                .background(targeted ? Color.accentColor.opacity(0.2) : Color.clear)
        } else {
            content
        }
    }
}

struct FileDetailsView: View {
    @Environment(\.dismiss) private var dismiss
    let node: FileNode
    let root: URL
    @State private var info: [InfoRow] = []
    @State private var image: UIImage?

    var body: some View {
        List {
            if let image {
                Section { Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 260).frame(maxWidth: .infinity) }
            }
            Section {
                ForEach(info) { item in
                    LabeledContent(item.label) { Text(item.value).font(.callout.monospaced()).textSelection(.enabled).multilineTextAlignment(.trailing) }
                }
            }
        }
        .navigationTitle(node.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .task { await load() }
    }

    private func load() async {
        let url = node.url
        let rootURL = root
        let result: ([InfoRow], Data?) = await IO.value {
            var rows: [InfoRow] = []
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .creationDateKey, .contentModificationDateKey, .isDirectoryKey])
            let isDir = values?.isDirectory ?? false
            rows.append(InfoRow(label: "Kind", value: isDir ? "Folder" : CodeLanguage.detect(fileName: url.lastPathComponent).displayName + (url.pathExtension.isEmpty ? "" : " (.\(url.pathExtension))")))
            rows.append(InfoRow(label: "Path", value: FileService.relativePath(of: url, in: rootURL)))
            rows.append(InfoRow(label: "Size", value: FileService.size(of: url).byteString))
            if let c = values?.creationDate { rows.append(InfoRow(label: "Created", value: c.formatted(date: .abbreviated, time: .shortened))) }
            if let m = values?.contentModificationDate { rows.append(InfoRow(label: "Modified", value: m.formatted(date: .abbreviated, time: .shortened))) }
            var imageData: Data?
            if isDir {
                let count = FileService.allFiles(in: url, showHidden: true).count
                rows.append(InfoRow(label: "Files", value: "\(count)"))
            } else if FileService.isLikelyImage(url) {
                imageData = try? Data(contentsOf: url)
                rows.append(InfoRow(label: "MIME Type", value: FileService.mimeType(for: url)))
            } else if let decoded = try? TextFileCodec.read(url: url, fallback: .utf8) {
                rows.append(InfoRow(label: "Encoding", value: TextFileCodec.encodingName(decoded.encoding) + (decoded.hasBOM ? " with BOM" : "")))
                rows.append(InfoRow(label: "Line Endings", value: decoded.lineEnding.rawValue))
                rows.append(InfoRow(label: "Lines", value: "\(decoded.text.reduce(into: 1) { if $1 == "\n" { $0 += 1 } })"))
                rows.append(InfoRow(label: "Execution", value: CodeLanguage.detect(fileName: url.lastPathComponent).execution.label))
            } else {
                rows.append(InfoRow(label: "Content", value: "Binary"))
                rows.append(InfoRow(label: "MIME Type", value: FileService.mimeType(for: url)))
            }
            return (rows, imageData)
        }
        info = result.0
        if let data = result.1 { image = UIImage(data: data) }
    }
}
