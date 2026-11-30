import SwiftUI
import UniformTypeIdentifiers

struct ProjectsView: View {
    @Environment(AppModel.self) private var app
    @State private var search = ""
    @AppStorage("PocketCode.projectSort") private var sort: ProjectSort = .recent
    @State private var showNewProject = false
    @State private var showArchived = false
    @State private var namePrompt: NamePrompt?
    @State private var pendingDelete: ProjectMeta?
    @State private var share: ShareItem?
    @State private var importMode: ImportMode?
    @State private var showGitHubImport = false
    @State private var busy = false

    enum ImportMode: Identifiable {
        case zip, folderCopy, folderLink
        var id: Self { self }
    }

    private var filtered: [ProjectMeta] {
        let q = search.trimmingCharacters(in: .whitespaces)
        let list = app.projects.projects.filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) }
        return app.projects.sorted(list, by: sort)
    }

    var body: some View {
        NavigationStack {
            List {
                let active = filtered.filter { !$0.isArchived }
                let archived = filtered.filter(\.isArchived)
                if active.isEmpty && archived.isEmpty {
                    if search.isEmpty {
                        EmptyStateView(symbol: "folder.badge.plus", title: "No Projects",
                                       message: "Create your first project from a template.", actionTitle: "New Project") { showNewProject = true }
                            .listRowBackground(Color.clear)
                    } else {
                        ContentUnavailableView.search(text: search).listRowBackground(Color.clear)
                    }
                }
                if !active.isEmpty {
                    Section {
                        ForEach(active) { project in row(project) }
                    } header: {
                        Text("\(active.count) Project\(active.count == 1 ? "" : "s")")
                    }
                }
                if !archived.isEmpty {
                    Section(isExpanded: $showArchived) {
                        ForEach(archived) { project in row(project) }
                    } header: {
                        Text("Archived (\(archived.count))")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .screenBackground()
            .searchable(text: $search, prompt: "Search projects")
            .navigationTitle("Projects")
            .overlay { if busy { ProgressView().controlSize(.large).padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)) } }
            .refreshable { await app.projects.load() }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Sort By", selection: $sort) {
                            ForEach(ProjectSort.allCases) { Text($0.label).tag($0) }
                        }
                    } label: { Image(systemName: "arrow.up.arrow.down") }
                        .accessibilityLabel("Sort")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showNewProject = true } label: { Label("New Project", systemImage: "plus") }
                        Divider()
                        Button { importMode = .zip } label: { Label("Import ZIP Archive", systemImage: "doc.zipper") }
                        Button { importMode = .folderCopy } label: { Label("Import Folder (Copy)", systemImage: "folder.badge.plus") }
                        Button { importMode = .folderLink } label: { Label("Open External Folder", systemImage: "link") }
                        Button { showGitHubImport = true } label: { Label("Import from GitHub", systemImage: "arrow.triangle.branch") }
                    } label: {
                        Image(systemName: "plus.circle.fill").font(.title3)
                    }
                    .accessibilityLabel("Add Project")
                }
            }
            .sheet(isPresented: $showNewProject) { NewProjectSheet() }
            .onChange(of: app.pendingNewProject, initial: true) { _, pending in
                if pending { app.pendingNewProject = false; showNewProject = true }
            }
            .sheet(isPresented: $showGitHubImport) { NavigationStack { GitHubRepoBrowser() } }
            .sheet(item: $share) { item in ShareSheet(items: item.items) }
            .namePrompt($namePrompt)
            .fileImporter(isPresented: Binding(get: { importMode != nil }, set: { if !$0 { importMode = nil } }),
                          allowedContentTypes: importMode == .zip ? [.zip] : [.folder], allowsMultipleSelection: false) { result in
                let mode = importMode
                importMode = nil
                handleImport(result, mode: mode)
            }
            .confirmationDialog("Delete “\(pendingDelete?.name ?? "")”?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
                Button(pendingDelete?.isExternal == true ? "Remove Link" : "Delete Project", role: .destructive) {
                    if let p = pendingDelete { delete(p) }
                }
            } message: {
                Text(pendingDelete?.isExternal == true ? "The folder stays where it is; only the link is removed." : "This permanently deletes the project and all of its files from this iPhone.")
            }
        }
    }

    private func row(_ project: ProjectMeta) -> some View {
        Button { app.openProject(project) } label: {
            ProjectRowLabel(project: project)
                .padding(.vertical, app.settings.density.rowPadding / 2)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { requestDelete(project) } label: { Label("Delete", systemImage: "trash") }
            Button { app.projects.setArchived(project, !project.isArchived) } label: {
                Label(project.isArchived ? "Unarchive" : "Archive", systemImage: "archivebox")
            }.tint(.indigo)
        }
        .swipeActions(edge: .leading) {
            Button { app.projects.setPinned(project, !project.isPinned) } label: {
                Label(project.isPinned ? "Unpin" : "Pin", systemImage: project.isPinned ? "pin.slash" : "pin")
            }.tint(.orange)
        }
        .contextMenu { contextMenu(project) }
    }

    @ViewBuilder
    private func contextMenu(_ project: ProjectMeta) -> some View {
        Button { app.openProject(project) } label: { Label("Open", systemImage: "arrow.up.forward.app") }
        Button {
            app.openProject(project, switchToEditor: false)
            app.showPreview()
        } label: { Label("Preview", systemImage: "eye") }
        Divider()
        Button {
            namePrompt = NamePrompt(title: "Rename Project", initial: project.name, confirm: "Rename") { name in
                Task { do { try await app.projects.rename(project, to: name) } catch { app.present(error, title: "Rename Failed") } }
            }
        } label: { Label("Rename", systemImage: "pencil") }
        Button {
            Task {
                do { let copy = try await app.projects.duplicate(project); app.showToast("Created “\(copy.name)”") }
                catch { app.present(error, title: "Duplicate Failed") }
            }
        } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
        Button { app.projects.setPinned(project, !project.isPinned) } label: {
            Label(project.isPinned ? "Unpin" : "Pin to Top", systemImage: project.isPinned ? "pin.slash" : "pin")
        }
        Button { app.projects.setArchived(project, !project.isArchived) } label: {
            Label(project.isArchived ? "Unarchive" : "Archive", systemImage: "archivebox")
        }
        Button { export(project) } label: { Label("Export as ZIP", systemImage: "square.and.arrow.up") }
        Divider()
        Button(role: .destructive) { requestDelete(project) } label: { Label(project.isExternal ? "Remove Link" : "Delete", systemImage: "trash") }
    }

    private func requestDelete(_ project: ProjectMeta) {
        if app.settings.confirmBeforeDelete { pendingDelete = project } else { delete(project) }
    }

    private func delete(_ project: ProjectMeta) {
        pendingDelete = nil
        Task {
            await app.editor.closeAll(in: project.id)
            if app.currentProject?.id == project.id { await app.closeProject() }
            do { try await app.projects.delete(project) } catch { app.present(error, title: "Delete Failed") }
        }
    }

    private func export(_ project: ProjectMeta) {
        busy = true
        Task {
            defer { busy = false }
            await app.editor.saveAll()
            do {
                let url = try await app.projects.exportArchive(project)
                share = ShareItem(items: [url])
            } catch {
                app.present(error, title: "Export Failed")
            }
        }
    }

    private func handleImport(_ result: Result<[URL], Error>, mode: ImportMode?) {
        guard case .success(let urls) = result, let url = urls.first, let mode else {
            if case .failure(let error) = result { app.present(error, title: "Import Failed") }
            return
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                let project: ProjectMeta
                switch mode {
                case .zip: project = try await app.projects.importArchive(at: url)
                case .folderCopy: project = try await app.projects.importFolder(at: url)
                case .folderLink: project = try app.projects.linkExternalFolder(url)
                }
                app.showToast("Imported “\(project.name)”")
            } catch {
                app.present(error, title: "Import Failed")
            }
        }
    }
}

struct NewProjectSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var name = "My Project"
    @State private var template: ProjectTemplate = .website
    @State private var source: ProjectMeta?
    @State private var creating = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Project name", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($nameFocused)
                }
                Section("Template") {
                    ForEach(ProjectTemplate.creatable) { t in
                        Button { template = t } label: {
                            HStack(spacing: 12) {
                                IconBadge(symbol: t.symbol, tint: app.accentColor, size: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.title).foregroundStyle(.primary)
                                    Text(t.subtitle).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if template == t { Image(systemName: "checkmark.circle.fill").foregroundStyle(app.accentColor) }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                if template == .custom {
                    Section {
                        Picker("Copy From", selection: $source) {
                            Text("Choose a project").tag(ProjectMeta?.none)
                            ForEach(app.projects.projects) { p in Text(p.name).tag(Optional(p)) }
                        }
                    } footer: {
                        Text("A custom template copies all files of an existing project into the new one.")
                    }
                }
            }
            .navigationTitle("New Project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { create() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || creating || (template == .custom && source == nil))
                }
            }
        }
    }

    private func create() {
        creating = true
        Task {
            defer { creating = false }
            do {
                let project = try await app.projects.create(name: name, template: template == .custom ? (source?.template ?? .blank) : template,
                                                            copyFrom: template == .custom ? source : nil)
                dismiss()
                app.openProject(project)
            } catch {
                app.present(error, title: "Couldn't Create Project")
            }
        }
    }
}
