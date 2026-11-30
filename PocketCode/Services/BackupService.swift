import Foundation
import Observation

struct BackupEntry: Identifiable, Hashable, Sendable {
    var url: URL
    var projectName: String
    var date: Date
    var size: Int64
    var id: URL { url }
}

/// Automatic ZIP backups of modified projects, stored in Application Support/Backups.
@MainActor
@Observable
final class BackupService {
    private(set) var backups: [BackupEntry] = []
    private(set) var isWorking = false
    private let projects: ProjectStore
    private let settingsStore: SettingsStore
    private let directory: URL

    init(projects: ProjectStore, settingsStore: SettingsStore, baseDirectory: URL? = nil) {
        self.projects = projects
        self.settingsStore = settingsStore
        let base = baseDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PocketCode", isDirectory: true)
        directory = base.appendingPathComponent("Backups", isDirectory: true)
    }

    nonisolated private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    func refresh() async {
        let dir = directory
        backups = await IO.value {
            let fm = FileManager.default
            let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey, .creationDateKey])) ?? []
            return files.filter { $0.pathExtension == "zip" }.compactMap { url -> BackupEntry? in
                let name = url.deletingPathExtension().lastPathComponent
                guard let sep = name.range(of: "__", options: .backwards) else { return nil }
                let project = String(name[..<sep.lowerBound])
                let date = BackupService.formatter.date(from: String(name[sep.upperBound...])) ?? .distantPast
                let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                return BackupEntry(url: url, projectName: project, date: date, size: size)
            }.sorted { $0.date > $1.date }
        }
    }

    /// Backs up every project modified since its latest backup, keeping `backupsToKeep` per project.
    func backupIfNeeded() async {
        await refresh()
        for project in projects.projects where !project.isArchived {
            let latest = backups.first { $0.projectName == project.folderName }?.date ?? .distantPast
            if project.modifiedAt > latest {
                try? await backup(project)
            }
        }
    }

    func backup(_ project: ProjectMeta) async throws {
        isWorking = true
        defer { isWorking = false }
        let source = projects.url(for: project)
        let dir = directory
        let name = "\(project.folderName)__\(Self.formatter.string(from: .now))"
        let keep = settingsStore.settings.backupsToKeep
        let folderName = project.folderName
        try await IO.run {
            let fm = FileManager.default
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let zip = try ZipService.zip(folder: source, archiveName: name, includeHidden: false)
            let dest = dir.appendingPathComponent(zip.lastPathComponent)
            try? fm.removeItem(at: dest)
            try fm.moveItem(at: zip, to: dest)
            // Prune old backups of this project.
            let mine = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.lastPathComponent.hasPrefix(folderName + "__") }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
            for old in mine.dropFirst(max(1, keep)) { try? fm.removeItem(at: old) }
        }
        await refresh()
    }

    func restore(_ entry: BackupEntry) async throws -> ProjectMeta {
        var meta = try await projects.importArchive(at: entry.url)
        meta.name = "\(entry.projectName) (restored)"
        projects.update(meta)
        return meta
    }

    func delete(_ entry: BackupEntry) async {
        let url = entry.url
        await IO.value { try? FileManager.default.removeItem(at: url) }
        await refresh()
    }

    func deleteAll() async {
        let dir = directory
        await IO.value { try? FileManager.default.removeItem(at: dir) }
        await refresh()
    }

    var totalSize: Int64 { backups.reduce(0) { $0 + $1.size } }
}
