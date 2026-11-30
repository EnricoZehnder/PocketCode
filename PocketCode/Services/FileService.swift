import Foundation
import UniformTypeIdentifiers

/// A node in a project's file tree. Children are loaded lazily by the explorer.
struct FileNode: Identifiable, Hashable, Sendable {
    var url: URL
    var name: String
    var isDirectory: Bool
    var size: Int64
    var modified: Date
    var id: URL { url }

    var language: CodeLanguage { CodeLanguage.detect(fileName: name) }
    var isHidden: Bool { name.hasPrefix(".") }
}

enum FileSortOrder: String, CaseIterable, Identifiable, Codable, Sendable {
    case name, kind, modified, size
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

/// User-presentable file errors.
enum FileError: LocalizedError, Equatable {
    case notFound(String)
    case alreadyExists(String)
    case invalidName(String)
    case binaryFile(String)
    case undecodable(String)
    case insufficientStorage
    case writeFailed(String, String)
    case outsideProject
    case moveIntoSelf

    var errorDescription: String? {
        switch self {
        case .notFound(let n): "“\(n)” could not be found. It may have been moved or deleted."
        case .alreadyExists(let n): "An item named “\(n)” already exists in this location."
        case .invalidName(let n): "“\(n)” is not a valid file name. Names can't be empty or contain “/” or “:”."
        case .binaryFile(let n): "“\(n)” is a binary file and can't be opened in the text editor."
        case .undecodable(let n): "“\(n)” uses a text encoding PocketCode couldn't detect."
        case .insufficientStorage: "There isn't enough free storage on this iPhone to complete the operation."
        case .writeFailed(let n, let reason): "Couldn't save “\(n)”: \(reason)"
        case .outsideProject: "The location is outside of the project folder."
        case .moveIntoSelf: "A folder can't be moved into itself."
        }
    }
}

/// Stateless file system helpers. All methods are synchronous and thread-safe; call them from a
/// background task (see `IO.run`) so the UI never blocks on disk access.
enum FileService {
    static var fm: FileManager { .default }

    static func validate(name: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.contains("/") || trimmed.contains(":") || trimmed == "." || trimmed == ".." {
            throw FileError.invalidName(name)
        }
    }

    static func list(directory: URL, showHidden: Bool, sort: FileSortOrder = .name) throws -> [FileNode] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        let urls = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys, options: options)
        let nodes = urls.compactMap { url -> FileNode? in
            let values = try? url.resourceValues(forKeys: Set(keys))
            let name = url.lastPathComponent
            if name == ".pocketcode" { return nil }
            return FileNode(url: url.standardizedFileURL, name: name, isDirectory: values?.isDirectory ?? false,
                            size: Int64(values?.fileSize ?? 0), modified: values?.contentModificationDate ?? .distantPast)
        }
        return sorted(nodes, by: sort)
    }

    static func sorted(_ nodes: [FileNode], by sort: FileSortOrder) -> [FileNode] {
        nodes.sorted { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            switch sort {
            case .name: return a.name.localizedStandardCompare(b.name) == .orderedAscending
            case .kind:
                let ea = (a.name as NSString).pathExtension, eb = (b.name as NSString).pathExtension
                return ea == eb ? a.name.localizedStandardCompare(b.name) == .orderedAscending : ea < eb
            case .modified: return a.modified > b.modified
            case .size: return a.size > b.size
            }
        }
    }

    /// Recursively lists all files (not folders) below `root`, relative paths included.
    static func allFiles(in root: URL, showHidden: Bool, limit: Int = 50_000) -> [(url: URL, relativePath: String)] {
        var result: [(URL, String)] = []
        let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        guard let e = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: options) else { return [] }
        let base = root.standardizedFileURL.path
        for case let url as URL in e {
            let name = url.lastPathComponent
            if name == ".pocketcode" || name == ".git" || name == "node_modules" {
                e.skipDescendants(); continue
            }
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir { continue }
            result.append((url.standardizedFileURL, relativePath(of: url, base: base)))
            if result.count >= limit { break }
        }
        return result
    }

    static func relativePath(of url: URL, base: String) -> String {
        let path = url.standardizedFileURL.path
        var b = base
        if !b.hasSuffix("/") { b += "/" }
        return path.hasPrefix(b) ? String(path.dropFirst(b.count)) : url.lastPathComponent
    }

    static func relativePath(of url: URL, in root: URL) -> String {
        relativePath(of: url, base: root.standardizedFileURL.path)
    }

    /// Returns a URL in `directory` named `name` that does not exist yet ("file 2.txt", "file 3.txt", ...).
    static func uniqueURL(in directory: URL, name: String) -> URL {
        var candidate = directory.appendingPathComponent(name)
        guard fm.fileExists(atPath: candidate.path) else { return candidate }
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var n = 2
        repeat {
            let newName = ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"
            candidate = directory.appendingPathComponent(newName)
            n += 1
        } while fm.fileExists(atPath: candidate.path)
        return candidate
    }

    @discardableResult
    static func createFile(named name: String, in directory: URL, contents: String = "") throws -> URL {
        try validate(name: name)
        let url = directory.appendingPathComponent(name)
        if fm.fileExists(atPath: url.path) { throw FileError.alreadyExists(name) }
        try ensureSpace(for: Int64(contents.utf8.count))
        try Data(contents.utf8).write(to: url, options: .withoutOverwriting)
        return url
    }

    @discardableResult
    static func createFolder(named name: String, in directory: URL) throws -> URL {
        try validate(name: name)
        let url = directory.appendingPathComponent(name, isDirectory: true)
        if fm.fileExists(atPath: url.path) { throw FileError.alreadyExists(name) }
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    static func rename(_ url: URL, to newName: String) throws -> URL {
        try validate(name: newName)
        guard fm.fileExists(atPath: url.path) else { throw FileError.notFound(url.lastPathComponent) }
        let dest = url.deletingLastPathComponent().appendingPathComponent(newName)
        if dest.path == url.path { return url }
        // Allow case-only renames on case-insensitive volumes.
        if fm.fileExists(atPath: dest.path), dest.path.lowercased() != url.path.lowercased() {
            throw FileError.alreadyExists(newName)
        }
        try fm.moveItem(at: url, to: dest)
        return dest
    }

    static func delete(_ url: URL) throws {
        guard fm.fileExists(atPath: url.path) else { throw FileError.notFound(url.lastPathComponent) }
        try fm.removeItem(at: url)
    }

    @discardableResult
    static func duplicate(_ url: URL) throws -> URL {
        guard fm.fileExists(atPath: url.path) else { throw FileError.notFound(url.lastPathComponent) }
        let ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent
        let name = ext.isEmpty ? "\(stem) copy" : "\(stem) copy.\(ext)"
        let dest = uniqueURL(in: url.deletingLastPathComponent(), name: name)
        try ensureSpace(for: size(of: url))
        try fm.copyItem(at: url, to: dest)
        return dest
    }

    @discardableResult
    static func copy(_ url: URL, into directory: URL) throws -> URL {
        guard fm.fileExists(atPath: url.path) else { throw FileError.notFound(url.lastPathComponent) }
        if isAncestor(url, of: directory) { throw FileError.moveIntoSelf }
        let dest = uniqueURL(in: directory, name: url.lastPathComponent)
        try ensureSpace(for: size(of: url))
        try fm.copyItem(at: url, to: dest)
        return dest
    }

    @discardableResult
    static func move(_ url: URL, into directory: URL) throws -> URL {
        guard fm.fileExists(atPath: url.path) else { throw FileError.notFound(url.lastPathComponent) }
        if url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL { return url }
        if isAncestor(url, of: directory) { throw FileError.moveIntoSelf }
        let dest = uniqueURL(in: directory, name: url.lastPathComponent)
        try fm.moveItem(at: url, to: dest)
        return dest
    }

    /// true if `a` is `b` or contains `b`.
    static func isAncestor(_ a: URL, of b: URL) -> Bool {
        let pa = a.standardizedFileURL.resolvingSymlinksInPath().path
        let pb = b.standardizedFileURL.resolvingSymlinksInPath().path
        return pb == pa || pb.hasPrefix(pa + "/")
    }

    static func size(of url: URL) -> Int64 {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            return Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        var total: Int64 = 0
        if let e = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
            for case let f as URL in e {
                total += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        return total
    }

    static func availableCapacity() -> Int64? {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    /// Throws `insufficientStorage` when the volume clearly can't hold `bytes` more data.
    static func ensureSpace(for bytes: Int64) throws {
        guard let free = availableCapacity(), free > 0 else { return }
        if bytes + 5_000_000 > free { throw FileError.insufficientStorage }
    }

    /// Copies an external (possibly security-scoped) item into `directory`.
    @discardableResult
    static func importItem(from external: URL, into directory: URL) throws -> URL {
        let scoped = external.startAccessingSecurityScopedResource()
        defer { if scoped { external.stopAccessingSecurityScopedResource() } }
        var coordError: NSError?
        var result: Result<URL, Error> = .failure(FileError.notFound(external.lastPathComponent))
        NSFileCoordinator().coordinate(readingItemAt: external, options: [.withoutChanges], error: &coordError) { readURL in
            do {
                let dest = uniqueURL(in: directory, name: external.lastPathComponent)
                try ensureSpace(for: size(of: readURL))
                try fm.copyItem(at: readURL, to: dest)
                result = .success(dest)
            } catch {
                result = .failure(error)
            }
        }
        if let coordError { throw coordError }
        return try result.get()
    }

    static func mimeType(for url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "html", "htm": return "text/html"
        case "css": return "text/css"
        case "js", "mjs", "cjs", "jsx": return "text/javascript"
        case "ts", "tsx", "mts": return "text/javascript"
        case "json", "map": return "application/json"
        case "webmanifest": return "application/manifest+json"
        case "svg": return "image/svg+xml"
        case "wasm": return "application/wasm"
        case "md", "markdown": return "text/markdown"
        case "txt": return "text/plain"
        case "xml": return "application/xml"
        default:
            if let type = UTType(filenameExtension: ext), let mime = type.preferredMIMEType { return mime }
            return "application/octet-stream"
        }
    }

    static func isLikelyImage(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return false }
        return type.conforms(to: .image)
    }
}

/// Runs blocking work off the main actor.
enum IO {
    static func run<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await Task.detached(priority: .userInitiated) { try work() }.value
    }

    static func value<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await Task.detached(priority: .userInitiated) { work() }.value
    }
}
