import Foundation
import ZIPFoundation

enum ZipError: LocalizedError {
    case invalidArchive(String)
    case emptyArchive

    var errorDescription: String? {
        switch self {
        case .invalidArchive(let reason): "The ZIP archive is invalid or damaged. \(reason)"
        case .emptyArchive: "The ZIP archive doesn't contain any files."
        }
    }
}

/// ZIP import/export built on ZIPFoundation. ZIPFoundation rejects entries whose paths escape the
/// destination folder ("zip slip"), and we additionally validate every entry before extracting.
enum ZipService {
    /// Zips the contents of `folder` (not the folder itself) into a new archive in the temporary directory.
    static func zip(folder: URL, archiveName: String, includeHidden: Bool) throws -> URL {
        let fm = FileManager.default
        let exportDir = fm.temporaryDirectory.appendingPathComponent("Exports", isDirectory: true)
        try fm.createDirectory(at: exportDir, withIntermediateDirectories: true)
        let dest = exportDir.appendingPathComponent(archiveName).appendingPathExtension("zip")
        try? fm.removeItem(at: dest)

        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }

        if includeHidden {
            try fm.zipItem(at: folder, to: dest, shouldKeepParent: false, compressionMethod: .deflate)
        } else {
            // Stage a copy without hidden files so dotfiles (.git, .DS_Store, …) aren't exported.
            let staging = fm.temporaryDirectory.appendingPathComponent("zip-staging-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: staging) }
            try copyVisible(from: folder, to: staging)
            try fm.zipItem(at: staging, to: dest, shouldKeepParent: false, compressionMethod: .deflate)
        }
        return dest
    }

    private static func copyVisible(from source: URL, to dest: URL) throws {
        let fm = FileManager.default
        for item in try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            try fm.copyItem(at: item, to: dest.appendingPathComponent(item.lastPathComponent))
        }
    }

    /// Extracts `archive` into a new folder inside `parent`. If the archive contains exactly one
    /// top-level folder, that folder's contents become the project root.
    static func unzip(archive: URL, into parent: URL, folderName: String) throws -> URL {
        let fm = FileManager.default
        let scoped = archive.startAccessingSecurityScopedResource()
        defer { if scoped { archive.stopAccessingSecurityScopedResource() } }

        let archiveObj: Archive
        do {
            archiveObj = try Archive(url: archive, accessMode: .read)
        } catch {
            throw ZipError.invalidArchive(error.localizedDescription)
        }
        var total: Int64 = 0
        var count = 0
        for entry in archiveObj {
            let path = entry.path
            if path.hasPrefix("/") || path.split(separator: "/").contains("..") {
                throw ZipError.invalidArchive("It contains an unsafe path: \(path)")
            }
            total += Int64(entry.uncompressedSize)
            count += 1
        }
        if count == 0 { throw ZipError.emptyArchive }
        try FileService.ensureSpace(for: total)

        let staging = fm.temporaryDirectory.appendingPathComponent("unzip-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        do {
            try fm.unzipItem(at: archive, to: staging)
        } catch {
            throw ZipError.invalidArchive(error.localizedDescription)
        }

        // Ignore macOS metadata folders.
        try? fm.removeItem(at: staging.appendingPathComponent("__MACOSX"))
        var root = staging
        let top = try fm.contentsOfDirectory(at: staging, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        if top.count == 1, (try? top[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            root = top[0]
        }
        let dest = FileService.uniqueURL(in: parent, name: folderName)
        try fm.moveItem(at: root, to: dest)
        return dest
    }

    /// Extracts an archive's files into an existing directory (used for importing a zip into a project folder).
    static func extract(archive: URL, into directory: URL) throws -> URL {
        let name = archive.deletingPathExtension().lastPathComponent
        return try unzip(archive: archive, into: directory, folderName: name)
    }
}
