import SwiftUI

struct GitHubAccountView: View {
    @Environment(AppModel.self) private var app
    @State private var token = ""
    @State private var working = false

    var body: some View {
        @Bindable var github = app.github
        Form {
            if let user = github.user {
                Section {
                    HStack(spacing: 12) {
                        AsyncImage(url: user.avatar_url.flatMap(URL.init(string:))) { image in image.resizable() } placeholder: { Color.secondary.opacity(0.2) }
                            .frame(width: 44, height: 44).clipShape(Circle())
                        VStack(alignment: .leading) {
                            Text(user.name ?? user.login).font(.headline)
                            Text("@\(user.login)").foregroundStyle(.secondary)
                        }
                    }
                    NavigationLink("Browse Repositories") { GitHubRepoBrowser() }
                    Button("Sign Out", role: .destructive) { github.signOut() }
                }
            } else {
                Section {
                    SecureField("Personal access token", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.callout.monospaced())
                    Button {
                        working = true
                        Task {
                            defer { working = false }
                            do { try await github.signIn(token: token); token = "" } catch { app.present(error, title: "Sign In Failed") }
                        }
                    } label: { if working { ProgressView() } else { Text("Sign In with Token") } }
                    .disabled(token.isEmpty || working)
                    Link(destination: URL(string: "https://github.com/settings/tokens?type=beta")!) {
                        Label("Create a fine-grained token on GitHub", systemImage: "arrow.up.right.square")
                    }
                } header: { Text("Access Token") } footer: {
                    Text("Grant “Contents: Read and write” for the repositories you want to sync (or the classic “repo” scope). The token is stored in the iOS Keychain on this device only and is never hard-coded or sent anywhere except api.github.com.")
                }
                Section {
                    TextField("OAuth App Client ID", text: $github.oauthClientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.callout.monospaced())
                    if let code = github.deviceCode {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Enter this code on GitHub:").font(.callout)
                            Text(code.userCode).font(.title.monospaced().weight(.bold)).textSelection(.enabled)
                            HStack {
                                Button("Copy Code") { UIPasteboard.general.string = code.userCode }
                                Spacer()
                                Link("Open GitHub", destination: code.verificationURL)
                            }
                            HStack { ProgressView(); Text("Waiting for authorization…").foregroundStyle(.secondary) }
                            Button("Cancel", role: .cancel) { github.cancelDeviceFlow() }
                        }
                    } else {
                        Button("Sign In with Device Code") {
                            Task { do { try await github.startDeviceFlow() } catch { app.present(error, title: "Sign In Failed") } }
                        }
                        .disabled(github.oauthClientID.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: { Text("Device Flow (Optional)") } footer: {
                    Text("Register your own OAuth App on GitHub with Device Flow enabled and paste its Client ID. PocketCode ships without a built-in client ID.")
                }
            }
            Section {
                Text("PocketCode syncs through the GitHub REST API: import a repository, view changes and diffs, commit & push, and pull updates. It's not a full git client — no local history, branching or merging. Pull keeps your local edits and saves GitHub's version next to conflicting files as “.remote”.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("GitHub")
    }
}

struct GitHubRepoBrowser: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var selected: GitHubRepo?
    @State private var loaded = false

    var body: some View {
        Group {
            if !app.github.isSignedIn {
                EmptyStateView(symbol: "person.crop.circle.badge.questionmark", title: "Not Signed In",
                               message: "Sign in to GitHub in Settings to browse your repositories.", actionTitle: "Open GitHub Settings") {
                    dismiss()
                    app.selectedTab = .settings
                    app.settingsRoute = .github
                }
            } else {
                List {
                    ForEach(app.github.repos.filter { search.isEmpty || $0.full_name.localizedCaseInsensitiveContains(search) }) { repo in
                        Button { selected = repo } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(repo.full_name).font(.body.weight(.medium)).foregroundStyle(.primary)
                                    if repo.private { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary) }
                                }
                                if let d = repo.description, !d.isEmpty { Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                                HStack(spacing: 8) {
                                    if let lang = repo.language { Text(lang) }
                                    Text(repo.default_branch)
                                }
                                .font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
                .searchable(text: $search, prompt: "Filter repositories")
                .overlay { if app.github.isBusy && app.github.repos.isEmpty { ProgressView("Loading repositories…") } }
                .refreshable { await load() }
                .task { if !loaded { await load() } }
            }
        }
        .navigationTitle("Repositories")
        .sheet(item: $selected) { repo in
            NavigationStack { GitHubImportSheet(repo: repo) { project in dismiss(); app.openProject(project) } }
                .presentationDetents([.medium])
        }
    }

    private func load() async {
        loaded = true
        do { try await app.github.loadRepositories() } catch { app.present(error, title: "Couldn't Load Repositories") }
    }
}

struct GitHubImportSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let repo: GitHubRepo
    let onImported: (ProjectMeta) -> Void
    @State private var branches: [String] = []
    @State private var branch = ""

    var body: some View {
        Form {
            Section {
                Picker("Branch", selection: $branch) {
                    ForEach(branches.isEmpty ? [repo.default_branch] : branches, id: \.self) { Text($0).tag($0) }
                }
            } footer: { Text("Downloads the branch's files as a new local project linked to \(repo.full_name).") }
            if let progress = app.github.progress {
                Section { HStack { ProgressView(); Text(progress) } }
            }
        }
        .navigationTitle(repo.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Import") {
                    Task {
                        do {
                            let project = try await app.github.importRepository(repo, branch: branch.isEmpty ? repo.default_branch : branch, projects: app.projects)
                            dismiss()
                            onImported(project)
                        } catch { app.present(error, title: "Import Failed") }
                    }
                }
                .disabled(app.github.isBusy)
            }
        }
        .task {
            branch = repo.default_branch
            branches = (try? await app.github.branches(for: repo)) ?? [repo.default_branch]
        }
    }
}

struct SourceControlView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let projectID: UUID
    @State private var changes: [LocalChange] = []
    @State private var selected = Set<String>()
    @State private var message = ""
    @State private var loading = true
    @State private var diffTarget: LocalChange?

    private var project: ProjectMeta? { app.projects.project(id: projectID) }

    var body: some View {
        List {
            if let project, let link = project.github {
                Section {
                    LabeledContent("Repository", value: link.fullName)
                    LabeledContent("Branch", value: link.branch)
                    LabeledContent("Base Commit", value: String(link.baseCommitSHA.prefix(7))).font(.callout.monospaced())
                    LabeledContent("Last Sync", value: link.lastSyncedAt.formatted(.relative(presentation: .named)))
                }
                Section {
                    if loading { ProgressView() }
                    else if changes.isEmpty { Text("No local changes").foregroundStyle(.secondary) }
                    ForEach(changes) { change in
                        HStack {
                            Button {
                                if selected.contains(change.path) { selected.remove(change.path) } else { selected.insert(change.path) }
                            } label: {
                                Image(systemName: selected.contains(change.path) ? "checkmark.circle.fill" : "circle")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(app.accentColor)
                            Text(change.kind.rawValue)
                                .font(.caption.monospaced().weight(.bold))
                                .foregroundStyle(change.kind == .added ? .green : change.kind == .deleted ? .red : .orange)
                                .frame(width: 16)
                            Button { diffTarget = change } label: {
                                Text(change.path).font(.callout.monospaced()).foregroundStyle(.primary).lineLimit(1).truncationMode(.middle)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: { Text("Changes (\(changes.count))") }
                Section {
                    TextField("Commit message", text: $message, axis: .vertical).lineLimit(1...4)
                    Button {
                        Task { await push(project) }
                    } label: { Label("Commit & Push \(selected.count) File\(selected.count == 1 ? "" : "s")", systemImage: "arrow.up.circle") }
                    .disabled(selected.isEmpty || message.trimmingCharacters(in: .whitespaces).isEmpty || app.github.isBusy)
                    Button { Task { await pull(project) } } label: { Label("Pull from GitHub", systemImage: "arrow.down.circle") }
                        .disabled(app.github.isBusy)
                }
                if let progress = app.github.progress { Section { HStack { ProgressView(); Text(progress) } } }
            } else {
                Text("This project isn't linked to GitHub.")
            }
        }
        .navigationTitle("Source Control")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            ToolbarItem(placement: .topBarLeading) { Button { Task { await refresh() } } label: { Image(systemName: "arrow.clockwise") } }
        }
        .sheet(item: $diffTarget) { change in
            if let project { NavigationStack { DiffView(change: change, project: project, root: app.projectRoot(project)) } }
        }
        .task { await refresh() }
    }

    private func refresh() async {
        guard let project else { return }
        loading = true
        await app.editor.saveAll()
        changes = await app.github.changes(in: project, root: app.projectRoot(project))
        selected = Set(changes.map(\.path))
        loading = false
    }

    private func push(_ project: ProjectMeta) async {
        do {
            try await app.github.commitAndPush(project: project, root: app.projectRoot(project), message: message,
                                               changes: changes.filter { selected.contains($0.path) }, projects: app.projects)
            message = ""
            app.showToast("Pushed to GitHub")
            await refresh()
        } catch { app.present(error, title: "Push Failed") }
    }

    private func pull(_ project: ProjectMeta) async {
        do {
            await app.editor.saveAll()
            let result = try await app.github.pull(project: project, root: app.projectRoot(project), projects: app.projects)
            if result.upToDate {
                app.showToast("Already up to date")
            } else {
                for doc in app.editor.documents(in: project.id) { await doc.reloadFromDiskIfChanged(config: app.editor.currentConfig) }
                var text = "Updated \(result.updated.count), deleted \(result.deleted.count) file(s)."
                if !result.conflicts.isEmpty {
                    text += "\n\nKept your local changes in:\n" + result.conflicts.joined(separator: "\n") + "\n\nGitHub's versions were saved next to them with a “.remote” suffix."
                }
                app.presentError(title: "Pull Complete", message: text)
            }
            await refresh()
        } catch { app.present(error, title: "Pull Failed") }
    }
}

struct DiffView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let change: LocalChange
    let project: ProjectMeta
    let root: URL
    @State private var hunks: [[LineDiff.Line]] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                if loading { ProgressView().padding() }
                if let error { Text(error).foregroundStyle(.red).padding() }
                if !loading && hunks.isEmpty && error == nil { Text("No textual differences.").foregroundStyle(.secondary).padding() }
                ForEach(hunks.indices, id: \.self) { h in
                    Text("@@ hunk \(h + 1) @@").font(.caption.monospaced()).foregroundStyle(.secondary).padding(.vertical, 4).padding(.horizontal, 8)
                    ForEach(hunks[h].indices, id: \.self) { i in line(hunks[h][i]) }
                }
            }
            .padding(.vertical, 8)
        }
        .navigationTitle(change.path)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .task {
            do {
                let (old, new) = try await app.github.diffTexts(for: change, project: project, root: root)
                hunks = await IO.value { LineDiff.hunks(LineDiff.diff(old: old, new: new)) }
            } catch let e {
                error = (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
            }
            loading = false
        }
    }

    @ViewBuilder
    private func line(_ l: LineDiff.Line) -> some View {
        switch l {
        case .same(let text, let o, let n): row(" ", text, o, n, .clear)
        case .added(let text, let n): row("+", text, nil, n, Color.green.opacity(0.18))
        case .removed(let text, let o): row("-", text, o, nil, Color.red.opacity(0.18))
        }
    }

    private func row(_ sign: String, _ text: String, _ old: Int?, _ new: Int?, _ bg: Color) -> some View {
        HStack(spacing: 6) {
            Text(old.map(String.init) ?? "").frame(width: 34, alignment: .trailing).foregroundStyle(.tertiary)
            Text(new.map(String.init) ?? "").frame(width: 34, alignment: .trailing).foregroundStyle(.tertiary)
            Text(sign + " " + text).fixedSize()
        }
        .font(.system(size: 12, design: .monospaced))
        .padding(.horizontal, 8)
        .padding(.vertical, 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bg)
    }
}
