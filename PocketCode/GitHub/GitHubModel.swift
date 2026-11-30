import Foundation
import Observation

enum FileChangeKind: String, Sendable {
    case added = "A", modified = "M", deleted = "D"
}

struct LocalChange: Identifiable, Hashable, Sendable {
    var path: String
    var kind: FileChangeKind
    var id: String { path }
}

struct PullResult: Sendable {
    var updated: [String]
    var deleted: [String]
    var conflicts: [String]
    var upToDate: Bool
}

/// GitHub sign-in and project synchronisation (import, status, diff, commit & push, pull).
@MainActor
@Observable
final class GitHubModel {
    private static let tokenAccount = "github.token"
    private static let clientIDKey = "PocketCode.github.clientID"

    private(set) var user: GitHubUser?
    private(set) var repos: [GitHubRepo] = []
    private(set) var isBusy = false
    var progress: String?
    var deviceCode: GitHubDeviceFlow.Code?
    var oauthClientID: String {
        didSet { UserDefaults.standard.set(oauthClientID, forKey: Self.clientIDKey) }
    }
    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored private var deviceTask: Task<Void, Never>?

    init() {
        oauthClientID = UserDefaults.standard.string(forKey: Self.clientIDKey) ?? ""
    }

    var isSignedIn: Bool { Keychain.get(Self.tokenAccount) != nil }

    private func client() throws -> GitHubClient {
        guard let token = Keychain.get(Self.tokenAccount) else { throw GitHubError.notSignedIn }
        return GitHubClient(token: token)
    }

    // MARK: Auth

    func signIn(token raw: String) async throws {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw GitHubError.unauthorized }
        isBusy = true
        defer { isBusy = false }
        let user = try await GitHubClient(token: token).user()
        try Keychain.set(token, for: Self.tokenAccount)
        self.user = user
    }

    func startDeviceFlow() async throws {
        let id = oauthClientID.trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty else { throw GitHubError.deviceFlow("Enter the Client ID of your GitHub OAuth App first.") }
        let flow = GitHubDeviceFlow(clientID: id)
        let code = try await flow.start()
        deviceCode = code
        deviceTask?.cancel()
        deviceTask = Task {
            do {
                let token = try await flow.poll(code)
                try await self.signIn(token: token)
                self.deviceCode = nil
            } catch is CancellationError {
            } catch {
                self.deviceCode = nil
                self.app?.present(error, title: "GitHub Sign In Failed")
            }
        }
    }

    func cancelDeviceFlow() {
        deviceTask?.cancel()
        deviceCode = nil
    }

    func signOut() {
        Keychain.delete(Self.tokenAccount)
        user = nil
        repos = []
    }

    func restoreSession() async {
        guard isSignedIn, user == nil else { return }
        do { user = try await client().user() } catch GitHubError.unauthorized { signOut() } catch {}
    }

    func loadRepositories() async throws {
        isBusy = true
        defer { isBusy = false }
        repos = try await client().repositories()
    }

    func branches(for repo: GitHubRepo) async throws -> [String] {
        try await client().branches(owner: repo.owner.login, repo: repo.name)
    }

    // MARK: Import

    func importRepository(_ repo: GitHubRepo, branch: String, projects: ProjectStore) async throws -> ProjectMeta {
        isBusy = true
        defer { isBusy = false; progress = nil }
        let c = try client()
        let owner = repo.owner.login
        progress = "Reading \(repo.full_name)…"
        let commit = try await c.headCommit(owner: owner, repo: repo.name, branch: branch)
        let treeSHA = try await c.treeSHA(owner: owner, repo: repo.name, commit: commit)
        let tree = try await c.tree(owner: owner, repo: repo.name, sha: treeSHA)
        progress = "Downloading…"
        let zip = try await c.downloadZipball(owner: owner, repo: repo.name, ref: commit)
        defer { try? FileManager.default.removeItem(at: zip) }
        progress = "Extracting…"
        let root = projects.rootURL
        let name = repo.name
        let folder = try await IO.run {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            return try ZipService.unzip(archive: zip, into: root, folderName: name)
        }
        var blobs: [String: String] = [:]
        for entry in tree where entry.type == "blob" { blobs[entry.path] = entry.sha }
        let link = GitHubLink(owner: owner, repo: repo.name, branch: branch, baseCommitSHA: commit, baseBlobs: blobs, lastSyncedAt: .now)
        return projects.register(folder: folder, template: .github, github: link)
    }

    // MARK: Status & diff

    func changes(in project: ProjectMeta, root: URL) async -> [LocalChange] {
        guard let link = project.github else { return [] }
        let base = link.baseBlobs
        return await IO.value {
            var result: [LocalChange] = []
            var seen = Set<String>()
            for file in FileService.allFiles(in: root, showHidden: true) {
                let rel = file.relativePath
                if rel.hasPrefix(".git/") || rel == ".DS_Store" || rel.hasSuffix("/.DS_Store") { continue }
                seen.insert(rel)
                guard let data = try? Data(contentsOf: file.url) else { continue }
                let sha = GitHubClient.gitBlobSHA(data)
                if let baseSHA = base[rel] {
                    if baseSHA != sha { result.append(LocalChange(path: rel, kind: .modified)) }
                } else {
                    result.append(LocalChange(path: rel, kind: .added))
                }
            }
            for path in base.keys where !seen.contains(path) {
                // Files skipped by allFiles (node_modules, .git) aren't treated as deletions.
                if path.hasPrefix("node_modules/") || path.contains("/node_modules/") { continue }
                result.append(LocalChange(path: path, kind: .deleted))
            }
            return result.sorted { $0.path < $1.path }
        }
    }

    /// Returns (base text, local text) for a changed file.
    func diffTexts(for change: LocalChange, project: ProjectMeta, root: URL) async throws -> (String, String) {
        guard let link = project.github else { return ("", "") }
        var baseText = ""
        if let sha = link.baseBlobs[change.path] {
            let data = try await client().blob(owner: link.owner, repo: link.repo, sha: sha)
            baseText = (try? TextFileCodec.decode(data, fileName: change.path, fallback: .utf8).text) ?? "(binary file)"
        }
        var localText = ""
        if change.kind != .deleted {
            let url = root.appendingPathComponent(change.path)
            localText = (try? await IO.run { try TextFileCodec.read(url: url, fallback: .utf8).text }) ?? "(binary file)"
        }
        return (baseText, localText)
    }

    // MARK: Commit & push

    func commitAndPush(project: ProjectMeta, root: URL, message: String, changes: [LocalChange], projects: ProjectStore) async throws {
        guard var link = project.github else { return }
        guard !changes.isEmpty else { return }
        isBusy = true
        defer { isBusy = false; progress = nil }
        let c = try client()
        progress = "Checking branch…"
        let head = try await c.headCommit(owner: link.owner, repo: link.repo, branch: link.branch)
        if head != link.baseCommitSHA {
            throw GitHubError.conflict("“\(link.branch)” has new commits on GitHub. Pull first, then push your changes.")
        }
        let baseTree = try await c.treeSHA(owner: link.owner, repo: link.repo, commit: head)
        var entries: [[String: Any]] = []
        var newBlobs = link.baseBlobs
        for (i, change) in changes.enumerated() {
            progress = "Uploading \(i + 1)/\(changes.count)…"
            switch change.kind {
            case .deleted:
                entries.append(["path": change.path, "mode": "100644", "type": "blob", "sha": NSNull()])
                newBlobs[change.path] = nil
            case .added, .modified:
                let url = root.appendingPathComponent(change.path)
                let data = try await IO.run { try Data(contentsOf: url) }
                let sha = try await c.createBlob(owner: link.owner, repo: link.repo, data: data)
                let executable = FileManager.default.isExecutableFile(atPath: url.path)
                entries.append(["path": change.path, "mode": executable ? "100755" : "100644", "type": "blob", "sha": sha])
                newBlobs[change.path] = sha
            }
        }
        progress = "Creating commit…"
        let tree = try await c.createTree(owner: link.owner, repo: link.repo, baseTree: baseTree, entries: entries)
        let commit = try await c.createCommit(owner: link.owner, repo: link.repo, message: message, tree: tree, parent: head)
        progress = "Pushing…"
        try await c.updateRef(owner: link.owner, repo: link.repo, branch: link.branch, sha: commit)
        link.baseCommitSHA = commit
        link.baseBlobs = newBlobs
        link.lastSyncedAt = .now
        var updated = project
        updated.github = link
        projects.update(updated)
    }

    // MARK: Pull

    func pull(project: ProjectMeta, root: URL, projects: ProjectStore) async throws -> PullResult {
        guard var link = project.github else { return PullResult(updated: [], deleted: [], conflicts: [], upToDate: true) }
        isBusy = true
        defer { isBusy = false; progress = nil }
        let c = try client()
        progress = "Fetching…"
        let head = try await c.headCommit(owner: link.owner, repo: link.repo, branch: link.branch)
        if head == link.baseCommitSHA { return PullResult(updated: [], deleted: [], conflicts: [], upToDate: true) }
        let treeSHA = try await c.treeSHA(owner: link.owner, repo: link.repo, commit: head)
        let remoteTree = try await c.tree(owner: link.owner, repo: link.repo, sha: treeSHA)
        var remote: [String: String] = [:]
        for e in remoteTree where e.type == "blob" { remote[e.path] = e.sha }

        let local = await changes(in: project, root: root)
        let locallyChanged = Set(local.map(\.path))
        var updated: [String] = [], deleted: [String] = [], conflicts: [String] = []

        for (path, sha) in remote where link.baseBlobs[path] != sha {
            let url = root.appendingPathComponent(path)
            progress = "Downloading \(path)…"
            let data = try await c.blob(owner: link.owner, repo: link.repo, sha: sha)
            if locallyChanged.contains(path) {
                // Keep local edits; save GitHub's version alongside for manual merging.
                let copy = url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + ".remote")
                try await IO.run { try data.write(to: copy, options: .atomic) }
                conflicts.append(path)
            } else {
                try await IO.run {
                    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try data.write(to: url, options: .atomic)
                }
                updated.append(path)
            }
        }
        for path in link.baseBlobs.keys where remote[path] == nil {
            if locallyChanged.contains(path) { conflicts.append(path); continue }
            let url = root.appendingPathComponent(path)
            try? await IO.run { try FileManager.default.removeItem(at: url) }
            deleted.append(path)
        }
        link.baseCommitSHA = head
        link.baseBlobs = remote
        link.lastSyncedAt = .now
        var p = project
        p.github = link
        projects.update(p)
        return PullResult(updated: updated.sorted(), deleted: deleted.sorted(), conflicts: conflicts.sorted(), upToDate: false)
    }
}

/// Line-based diff built on Swift's `CollectionDifference`.
enum LineDiff {
    enum Line: Equatable, Sendable {
        case same(String, old: Int, new: Int)
        case added(String, new: Int)
        case removed(String, old: Int)
    }

    static func diff(old: String, new: String) -> [Line] {
        let a = old.components(separatedBy: "\n")
        let b = new.components(separatedBy: "\n")
        let difference = b.difference(from: a)
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        var result: [Line] = []
        var i = 0, j = 0
        while i < a.count || j < b.count {
            if i < a.count, removed.contains(i) {
                result.append(.removed(a[i], old: i + 1)); i += 1
            } else if j < b.count, inserted.contains(j) {
                result.append(.added(b[j], new: j + 1)); j += 1
            } else if i < a.count, j < b.count {
                result.append(.same(a[i], old: i + 1, new: j + 1)); i += 1; j += 1
            } else if i < a.count {
                result.append(.removed(a[i], old: i + 1)); i += 1
            } else {
                result.append(.added(b[j], new: j + 1)); j += 1
            }
        }
        return result
    }

    /// Collapses unchanged runs longer than `context * 2` lines.
    static func hunks(_ lines: [Line], context: Int = 3) -> [[Line]] {
        let changed = lines.indices.filter { if case .same = lines[$0] { return false } else { return true } }
        guard !changed.isEmpty else { return [] }
        var ranges: [ClosedRange<Int>] = []
        for idx in changed {
            let r = max(0, idx - context)...min(lines.count - 1, idx + context)
            if let last = ranges.last, r.lowerBound <= last.upperBound + 1 {
                ranges[ranges.count - 1] = last.lowerBound...max(last.upperBound, r.upperBound)
            } else {
                ranges.append(r)
            }
        }
        return ranges.map { Array(lines[$0]) }
    }
}
