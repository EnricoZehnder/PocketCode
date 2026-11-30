import Foundation
import Observation

/// Owns the list of projects and every project-level file operation.
/// Projects are plain folders, so users can also see and edit them in the Files app.
@MainActor
@Observable
final class ProjectStore {
    private(set) var projects: [ProjectMeta] = []
    private(set) var isLoaded = false

    @ObservationIgnored private let settingsStore: SettingsStore
    @ObservationIgnored private let baseOverride: URL?
    @ObservationIgnored private var accessedExternalURLs: [UUID: URL] = [:]
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(settingsStore: SettingsStore, baseDirectory: URL? = nil) {
        self.settingsStore = settingsStore
        self.baseOverride = baseDirectory
    }

    // MARK: Locations

    nonisolated static func rootURL(for location: ProjectsLocation, base: URL? = nil) -> URL {
        let fm = FileManager.default
        if let base { return base.appendingPathComponent(location == .documents ? "Projects" : "PrivateProjects", isDirectory: true) }
        switch location {
        case .documents:
            return fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Projects", isDirectory: true)
        case .appPrivate:
            return fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Projects", isDirectory: true)
        }
    }

    var rootURL: URL { Self.rootURL(for: settingsStore.settings.projectsLocation, base: baseOverride) }

    private var supportURL: URL {
        if let baseOverride { return baseOverride }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PocketCode", isDirectory: true)
    }

    private var indexURL: URL { supportURL.appendingPathComponent("projects.json") }

    func url(for project: ProjectMeta) -> URL {
        if let bookmark = project.externalBookmark {
            if let url = accessedExternalURLs[project.id] { return url }
            var stale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) {
                if url.startAccessingSecurityScopedResource() { accessedExternalURLs[project.id] = url }
                if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                    var updated = project
                    updated.externalBookmark = fresh
                    replace(updated)
                }
                return url
            }
        }
        return rootURL.appendingPathComponent(project.folderName, isDirectory: true)
    }

    func project(id: UUID) -> ProjectMeta? { projects.first { $0.id == id } }

    // MARK: Loading

    /// Loads the index and reconciles it with folders on disk (folders added in the Files app show up as projects).
    func load() async {
        let root = rootURL
        let index = indexURL
        let support = supportURL
        let result: ([ProjectMeta], [String]) = await IO.value {
            let fm = FileManager.default
            try? fm.createDirectory(at: root, withIntermediateDirectories: true)
            try? fm.createDirectory(at: support, withIntermediateDirectories: true)
            var stored: [ProjectMeta] = []
            if let data = try? Data(contentsOf: index) {
                stored = (try? JSONDecoder().decode([ProjectMeta].self, from: data)) ?? []
            }
            let folders = ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? [])
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                .map(\.lastPathComponent)
            return (stored, folders)
        }
        var (stored, folders) = result
        let folderSet = Set(folders)
        // Drop entries whose folder vanished (unless they're linked external folders).
        stored.removeAll { !$0.isExternal && !folderSet.contains($0.folderName) }
        let known = Set(stored.map(\.folderName))
        for folder in folders where !known.contains(folder) {
            stored.append(ProjectMeta(name: folder, folderName: folder, template: .imported))
        }
        projects = stored
        isLoaded = true
        save()
    }

    /// Writes the index. Writes are chained so they hit the disk in order (newest last).
    func save() {
        let snapshot = projects
        let index = indexURL
        let previous = saveTask
        saveTask = Task.detached(priority: .utility) {
            await previous?.value
            do {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted]
                try encoder.encode(snapshot).write(to: index, options: .atomic)
            } catch {
                DebugLog.shared.log("Failed to write project index: \(error.localizedDescription)", level: .error)
            }
        }
    }

    /// Waits until pending index writes are on disk.
    func flush() async { await saveTask?.value }

    private func replace(_ project: ProjectMeta) {
        if let i = projects.firstIndex(where: { $0.id == project.id }) {
            projects[i] = project
            save()
        }
    }

    func update(_ project: ProjectMeta) { replace(project) }

    // MARK: Creating

    @discardableResult
    func create(name: String, template: ProjectTemplate, copyFrom source: ProjectMeta? = nil) async throws -> ProjectMeta {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try FileService.validate(name: trimmed)
        let root = rootURL
        let sourceURL = source.map { url(for: $0) }
        let output = TemplateFactory.make(template, projectName: trimmed)
        let folderURL: URL = try await IO.run {
            let fm = FileManager.default
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            let dest = FileService.uniqueURL(in: root, name: trimmed)
            if let sourceURL {
                try FileService.ensureSpace(for: FileService.size(of: sourceURL))
                try fm.copyItem(at: sourceURL, to: dest)
                return dest
            }
            try fm.createDirectory(at: dest, withIntermediateDirectories: true)
            for folder in output.folders {
                try fm.createDirectory(at: dest.appendingPathComponent(folder, isDirectory: true), withIntermediateDirectories: true)
            }
            for (path, contents) in output.files {
                let fileURL = dest.appendingPathComponent(path)
                try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(contents.utf8).write(to: fileURL, options: .atomic)
            }
            return dest
        }
        var meta = ProjectMeta(name: folderURL.lastPathComponent, folderName: folderURL.lastPathComponent, template: source == nil ? template : .custom)
        meta.entryFile = source?.entryFile ?? output.entryFile
        projects.append(meta)
        save()
        DebugLog.shared.log("Created project \(meta.name) from template \(template.rawValue)")
        return meta
    }

    /// The file to open right after creating a project from a template.
    func initialFile(for project: ProjectMeta) -> URL? {
        let output = TemplateFactory.make(project.template, projectName: project.name)
        guard let first = output.openFirst else { return nil }
        let url = url(for: project).appendingPathComponent(first)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: Editing

    func rename(_ project: ProjectMeta, to newName: String) async throws {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        try FileService.validate(name: trimmed)
        var updated = project
        updated.name = trimmed
        if !project.isExternal {
            let source = url(for: project)
            let dest = try await IO.run { try FileService.rename(source, to: trimmed) }
            updated.folderName = dest.lastPathComponent
        }
        updated.modifiedAt = .now
        replace(updated)
    }

    @discardableResult
    func duplicate(_ project: ProjectMeta) async throws -> ProjectMeta {
        var copy = try await create(name: "\(project.name) copy", template: project.template, copyFrom: project)
        copy.template = project.template
        copy.github = nil
        replace(copy)
        return copy
    }

    func delete(_ project: ProjectMeta) async throws {
        if project.isExternal {
            // Linked folders are only unlinked; the user's files stay where they are.
            accessedExternalURLs[project.id]?.stopAccessingSecurityScopedResource()
            accessedExternalURLs[project.id] = nil
        } else {
            let folder = url(for: project)
            try await IO.run {
                if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
            }
        }
        projects.removeAll { $0.id == project.id }
        save()
    }

    func setPinned(_ project: ProjectMeta, _ pinned: Bool) {
        var p = project; p.isPinned = pinned; replace(p)
    }

    func setArchived(_ project: ProjectMeta, _ archived: Bool) {
        var p = project; p.isArchived = archived; if archived { p.isPinned = false }; replace(p)
    }

    func setEntryFile(_ project: ProjectMeta, relativePath: String?) {
        var p = project; p.entryFile = relativePath; replace(p)
    }

    func markOpened(_ project: ProjectMeta) {
        var p = project; p.lastOpenedAt = .now; replace(p)
    }

    func touch(_ projectID: UUID) {
        guard var p = project(id: projectID) else { return }
        p.modifiedAt = .now
        if let i = projects.firstIndex(where: { $0.id == projectID }) { projects[i] = p }
        // Index writes for modification dates are cheap but debounced by callers (autosave).
        save()
    }

    func clearRecents() {
        projects = projects.map { var p = $0; p.lastOpenedAt = nil; return p }
        save()
    }

    func recentProjects(limit: Int) -> [ProjectMeta] {
        projects.filter { $0.lastOpenedAt != nil && !$0.isArchived }
            .sorted { ($0.lastOpenedAt ?? .distantPast) > ($1.lastOpenedAt ?? .distantPast) }
            .prefix(max(0, limit)).map { $0 }
    }

    func sorted(_ list: [ProjectMeta], by sort: ProjectSort) -> [ProjectMeta] {
        list.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            switch sort {
            case .recent: return (a.lastOpenedAt ?? a.modifiedAt) > (b.lastOpenedAt ?? b.modifiedAt)
            case .name: return a.name.localizedStandardCompare(b.name) == .orderedAscending
            case .created: return a.createdAt > b.createdAt
            case .modified: return a.modifiedAt > b.modifiedAt
            }
        }
    }

    // MARK: Import / export

    func importArchive(at archive: URL) async throws -> ProjectMeta {
        let root = rootURL
        let name = archive.deletingPathExtension().lastPathComponent
        let folder = try await IO.run {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            return try ZipService.unzip(archive: archive, into: root, folderName: name)
        }
        return register(folder: folder, template: .imported)
    }

    func importFolder(at external: URL) async throws -> ProjectMeta {
        let root = rootURL
        let folder = try await IO.run {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            return try FileService.importItem(from: external, into: root)
        }
        return register(folder: folder, template: .imported)
    }

    /// Links an external folder (e.g. iCloud Drive or another app's folder) without copying it.
    func linkExternalFolder(_ external: URL) throws -> ProjectMeta {
        let scoped = external.startAccessingSecurityScopedResource()
        defer { if scoped { external.stopAccessingSecurityScopedResource() } }
        let bookmark = try external.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        var meta = ProjectMeta(name: external.lastPathComponent, folderName: external.lastPathComponent, template: .imported)
        meta.externalBookmark = bookmark
        projects.append(meta)
        save()
        return meta
    }

    @discardableResult
    func register(folder: URL, template: ProjectTemplate, github: GitHubLink? = nil) -> ProjectMeta {
        var meta = ProjectMeta(name: folder.lastPathComponent, folderName: folder.lastPathComponent, template: template)
        meta.github = github
        projects.append(meta)
        save()
        return meta
    }

    func exportArchive(_ project: ProjectMeta) async throws -> URL {
        let folder = url(for: project)
        let includeHidden = settingsStore.settings.includeHiddenFilesInExport
        let name = project.name
        return try await IO.run { try ZipService.zip(folder: folder, archiveName: name, includeHidden: includeHidden) }
    }

    /// Moves every local project to the new storage location.
    func relocate(to location: ProjectsLocation) async throws {
        let old = rootURL
        let new = Self.rootURL(for: location, base: baseOverride)
        guard old != new else { return }
        let names = projects.filter { !$0.isExternal }.map(\.folderName)
        try await IO.run {
            let fm = FileManager.default
            try fm.createDirectory(at: new, withIntermediateDirectories: true)
            for name in names {
                let src = old.appendingPathComponent(name)
                guard fm.fileExists(atPath: src.path) else { continue }
                let dest = new.appendingPathComponent(name)
                if fm.fileExists(atPath: dest.path) { continue }
                try fm.moveItem(at: src, to: dest)
            }
        }
        settingsStore.settings.projectsLocation = location
        await load()
    }
}
