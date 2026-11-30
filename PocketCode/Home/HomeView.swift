import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @State private var showNewProject = false
    @State private var showImporter = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: app.settings.density.spacing * 1.6) {
                    header
                    quickActions
                    if let project = app.currentProject { continueCard(project) }
                    let pinned = app.projects.projects.filter { $0.isPinned && !$0.isArchived }
                    if !pinned.isEmpty { projectSection("Pinned", pinned) }
                    let recent = app.projects.recentProjects(limit: app.settings.recentProjectLimit).filter { !$0.isPinned }
                    if app.projects.projects.isEmpty {
                        EmptyStateView(symbol: "sparkles", title: "Start Coding",
                                       message: "Create a project from a template, import a ZIP, or bring in a GitHub repository.",
                                       actionTitle: "New Project") { showNewProject = true }
                            .card()
                    } else if !recent.isEmpty {
                        projectSection("Recent", recent)
                    }
                    capabilities
                }
                .padding()
            }
            .screenBackground()
            .navigationTitle("PocketCode")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { app.showPalette = true } label: { Image(systemName: "command") }
                        .accessibilityLabel("Command Palette")
                }
            }
            .sheet(isPresented: $showNewProject) { NewProjectSheet() }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip, .folder], allowsMultipleSelection: false) { result in
                importResult(result)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image("LaunchLogo")
                .resizable()
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(greeting).font(.title2.weight(.bold))
                Text("\(app.projects.projects.filter { !$0.isArchived }.count) projects · stored on this iPhone")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }

    private var quickActions: some View {
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            action("New Project", "plus.square.on.square", .blue) { showNewProject = true }
            action("Import", "square.and.arrow.down", .purple) { showImporter = true }
            action("Command Palette", "command", .teal) { app.showPalette = true }
            action("GitHub", "arrow.triangle.branch", .orange) {
                app.selectedTab = .settings
                app.settingsRoute = .github
            }
        }
    }

    private func action(_ title: String, _ symbol: String, _ tint: Color, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 10) {
                IconBadge(symbol: symbol, tint: tint, size: 32)
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Spacer(minLength: 0)
            }
            .padding(12)
            .card()
        }
        .buttonStyle(.plain)
    }

    private func continueCard(_ project: ProjectMeta) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Continue")
            Button { app.openProject(project, openInitialFile: false) } label: {
                HStack(spacing: 12) {
                    IconBadge(symbol: project.template.symbol, tint: app.accentColor, size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(project.name).font(.headline).foregroundStyle(.primary)
                        let docs = app.editor.documents(in: project.id)
                        Text(docs.isEmpty ? "No open files" : docs.map(\.name).prefix(3).joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button { app.showPreview() } label: {
                        Image(systemName: "eye").font(.headline)
                            .padding(10)
                            .background(app.accentColor.opacity(0.15), in: Circle())
                    }
                    .accessibilityLabel("Preview \(project.name)")
                }
                .padding(14)
                .card()
            }
            .buttonStyle(.plain)
        }
    }

    private func projectSection(_ title: String, _ projects: [ProjectMeta]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title)
            VStack(spacing: 0) {
                ForEach(Array(projects.enumerated()), id: \.element.id) { index, project in
                    Button { app.openProject(project) } label: {
                        ProjectRowLabel(project: project)
                            .padding(.horizontal, 14)
                            .padding(.vertical, app.settings.density.rowPadding + 2)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if index < projects.count - 1 { Divider().padding(.leading, 60) }
                }
            }
            .card()
        }
    }

    private var capabilities: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "What runs on iPhone")
            VStack(alignment: .leading, spacing: 10) {
                capability("eye", .blue, "Live preview", "HTML, CSS, JavaScript, TypeScript (types stripped), Markdown, JSON, SVG")
                capability("play.fill", .green, "Run on device", "JavaScript & TypeScript with JavaScriptCore")
                capability("pencil", .secondary, "Edit only", "Python, Swift, C, C++, C#, Java, PHP, SQL, XML, YAML, Shell — iOS doesn't allow running these toolchains")
            }
            .padding(14)
            .card()
        }
    }

    private func capability(_ symbol: String, _ tint: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            IconBadge(symbol: symbol, tint: tint, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func importResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            Task {
                do {
                    let project = url.pathExtension.lowercased() == "zip"
                        ? try await app.projects.importArchive(at: url)
                        : try await app.projects.importFolder(at: url)
                    app.showToast("Imported “\(project.name)”")
                    app.openProject(project)
                } catch {
                    app.present(error, title: "Import Failed")
                }
            }
        case .failure(let error):
            app.present(error, title: "Import Failed")
        }
    }
}

struct ProjectRowLabel: View {
    @Environment(AppModel.self) private var app
    var project: ProjectMeta

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(symbol: project.isExternal ? "link" : project.template.symbol, tint: tint, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(project.name).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                    if project.isPinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.orange) }
                    if project.github != nil { Image(systemName: "arrow.triangle.branch").font(.caption2).foregroundStyle(.secondary) }
                }
                Text("\(project.template.title) · \(project.modifiedAt.formatted(.relative(presentation: .named)))")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
    }

    private var tint: Color {
        switch project.template {
        case .website, .portfolio, .landingPage: .blue
        case .jsPlayground, .typeScript: .yellow
        case .markdownNotes: .mint
        case .json: .orange
        case .python: .green
        case .github: .purple
        default: app.accentColor
        }
    }
}
