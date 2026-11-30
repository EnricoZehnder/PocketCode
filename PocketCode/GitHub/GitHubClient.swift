import CryptoKit
import Foundation

enum GitHubError: LocalizedError {
    case notSignedIn
    case unauthorized
    case forbidden(String)
    case notFound(String)
    case conflict(String)
    case rateLimited(Date?)
    case http(Int, String)
    case invalidResponse
    case deviceFlow(String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: "You're not signed in to GitHub."
        case .unauthorized: "GitHub rejected the access token. It may have expired or been revoked. Sign in again with a new token."
        case .forbidden(let m): "GitHub denied access: \(m). Check that the token has the “repo” scope (classic) or Contents read/write permission (fine-grained)."
        case .notFound(let what): "\(what) wasn't found on GitHub, or the token can't access it."
        case .conflict(let m): m
        case .rateLimited(let reset):
            if let reset { "GitHub's API rate limit was reached. Try again after \(reset.formatted(date: .omitted, time: .shortened))." } else { "GitHub's API rate limit was reached. Try again later." }
        case .http(let code, let m): "GitHub returned an error (\(code)): \(m)"
        case .invalidResponse: "GitHub returned an unexpected response."
        case .deviceFlow(let m): m
        }
    }
}

struct GitHubUser: Codable, Sendable { let login: String; let name: String?; let avatar_url: String? }

struct GitHubRepo: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let full_name: String
    let `private`: Bool
    let description: String?
    let default_branch: String
    let updated_at: String?
    let language: String?
    let owner: Owner
    struct Owner: Codable, Hashable, Sendable { let login: String }
}

struct GitHubTreeEntry: Codable, Sendable {
    let path: String
    let mode: String
    let type: String
    let sha: String
    let size: Int?
}

/// Thin GitHub REST API client (https://docs.github.com/rest). Sync is implemented with the Git
/// Data API (blobs → tree → commit → ref) — a clearly scoped subset of git, not a full git client.
struct GitHubClient: Sendable {
    let token: String
    var session: URLSession = .shared
    static let api = URL(string: "https://api.github.com")!

    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil, query: [URLQueryItem] = []) throws -> URLRequest {
        var components = URLComponents(url: Self.api.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("PocketCode-iOS", forHTTPHeaderField: "User-Agent")
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.timeoutInterval = 60
        return request
    }

    private func send(_ request: URLRequest, what: String = "The resource") async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GitHubError.invalidResponse }
        switch http.statusCode {
        case 200..<300: return data
        case 401: throw GitHubError.unauthorized
        case 403, 429:
            if http.value(forHTTPHeaderField: "x-ratelimit-remaining") == "0" {
                let reset = http.value(forHTTPHeaderField: "x-ratelimit-reset").flatMap(Double.init).map { Date(timeIntervalSince1970: $0) }
                throw GitHubError.rateLimited(reset)
            }
            throw GitHubError.forbidden(Self.message(from: data))
        case 404: throw GitHubError.notFound(what)
        case 409, 422: throw GitHubError.conflict(Self.message(from: data))
        default: throw GitHubError.http(http.statusCode, Self.message(from: data))
        }
    }

    static func message(from data: Data) -> String {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String ?? String(decoding: data.prefix(300), as: UTF8.self)
    }

    private func json(_ path: String, method: String = "GET", body: [String: Any]? = nil, query: [URLQueryItem] = [], what: String = "The resource") async throws -> [String: Any] {
        let data = try await send(request(path, method: method, body: body, query: query), what: what)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw GitHubError.invalidResponse }
        return obj
    }

    // MARK: Read

    func user() async throws -> GitHubUser {
        try JSONDecoder().decode(GitHubUser.self, from: try await send(request("user")))
    }

    func repositories() async throws -> [GitHubRepo] {
        var all: [GitHubRepo] = []
        for page in 1...10 {
            let data = try await send(request("user/repos", query: [URLQueryItem(name: "per_page", value: "100"), URLQueryItem(name: "page", value: "\(page)"), URLQueryItem(name: "sort", value: "updated")]))
            let repos = try JSONDecoder().decode([GitHubRepo].self, from: data)
            all += repos
            if repos.count < 100 { break }
        }
        return all
    }

    func branches(owner: String, repo: String) async throws -> [String] {
        let data = try await send(request("repos/\(owner)/\(repo)/branches", query: [URLQueryItem(name: "per_page", value: "100")]), what: "Repository \(owner)/\(repo)")
        let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? []
        return list.compactMap { $0["name"] as? String }
    }

    func headCommit(owner: String, repo: String, branch: String) async throws -> String {
        let obj = try await json("repos/\(owner)/\(repo)/git/ref/heads/\(branch)", what: "Branch \(branch)")
        guard let sha = (obj["object"] as? [String: Any])?["sha"] as? String else { throw GitHubError.invalidResponse }
        return sha
    }

    func treeSHA(owner: String, repo: String, commit: String) async throws -> String {
        let obj = try await json("repos/\(owner)/\(repo)/git/commits/\(commit)")
        guard let sha = (obj["tree"] as? [String: Any])?["sha"] as? String else { throw GitHubError.invalidResponse }
        return sha
    }

    func tree(owner: String, repo: String, sha: String) async throws -> [GitHubTreeEntry] {
        let data = try await send(request("repos/\(owner)/\(repo)/git/trees/\(sha)", query: [URLQueryItem(name: "recursive", value: "1")]))
        struct Response: Decodable { let tree: [GitHubTreeEntry]; let truncated: Bool }
        let response = try JSONDecoder().decode(Response.self, from: data)
        if response.truncated {
            throw GitHubError.conflict("This repository is too large to sync through the GitHub API (the file tree was truncated).")
        }
        return response.tree
    }

    func blob(owner: String, repo: String, sha: String) async throws -> Data {
        let obj = try await json("repos/\(owner)/\(repo)/git/blobs/\(sha)")
        guard let content = obj["content"] as? String,
              let data = Data(base64Encoded: content.replacingOccurrences(of: "\n", with: "")) else { throw GitHubError.invalidResponse }
        return data
    }

    func downloadZipball(owner: String, repo: String, ref: String) async throws -> URL {
        let req = try request("repos/\(owner)/\(repo)/zipball/\(ref)")
        let (url, response) = try await session.download(for: req)
        guard let http = response as? HTTPURLResponse else { throw GitHubError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 { throw GitHubError.unauthorized }
            if http.statusCode == 404 { throw GitHubError.notFound("Repository \(owner)/\(repo)") }
            throw GitHubError.http(http.statusCode, "Download failed")
        }
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("\(repo)-\(UUID().uuidString).zip")
        try FileManager.default.moveItem(at: url, to: dest)
        return dest
    }

    // MARK: Write

    func createBlob(owner: String, repo: String, data: Data) async throws -> String {
        let obj = try await json("repos/\(owner)/\(repo)/git/blobs", method: "POST", body: ["content": data.base64EncodedString(), "encoding": "base64"])
        guard let sha = obj["sha"] as? String else { throw GitHubError.invalidResponse }
        return sha
    }

    func createTree(owner: String, repo: String, baseTree: String, entries: [[String: Any]]) async throws -> String {
        let obj = try await json("repos/\(owner)/\(repo)/git/trees", method: "POST", body: ["base_tree": baseTree, "tree": entries])
        guard let sha = obj["sha"] as? String else { throw GitHubError.invalidResponse }
        return sha
    }

    func createCommit(owner: String, repo: String, message: String, tree: String, parent: String) async throws -> String {
        let obj = try await json("repos/\(owner)/\(repo)/git/commits", method: "POST", body: ["message": message, "tree": tree, "parents": [parent]])
        guard let sha = obj["sha"] as? String else { throw GitHubError.invalidResponse }
        return sha
    }

    func updateRef(owner: String, repo: String, branch: String, sha: String) async throws {
        do {
            _ = try await json("repos/\(owner)/\(repo)/git/refs/heads/\(branch)", method: "PATCH", body: ["sha": sha, "force": false])
        } catch GitHubError.conflict {
            throw GitHubError.conflict("The branch “\(branch)” has new commits on GitHub. Pull first, then push again.")
        }
    }

    /// Git's blob object id: SHA-1 of "blob <size>\0<content>".
    static func gitBlobSHA(_ data: Data) -> String {
        var hasher = Insecure.SHA1()
        hasher.update(data: Data("blob \(data.count)\u{0}".utf8))
        hasher.update(data: data)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// GitHub OAuth device flow. Needs the client ID of an OAuth App the user registered
/// (GitHub › Settings › Developer settings › OAuth Apps, with "Enable Device Flow").
struct GitHubDeviceFlow: Sendable {
    let clientID: String

    struct Code: Sendable { let deviceCode: String; let userCode: String; let verificationURL: URL; let interval: Int; let expiresIn: Int }

    private func post(_ url: String, _ params: [String: String]) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var c = URLComponents()
        c.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = Data((c.percentEncodedQuery ?? "").utf8)
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw GitHubError.invalidResponse }
        return obj
    }

    func start() async throws -> Code {
        let obj = try await post("https://github.com/login/device/code", ["client_id": clientID, "scope": "repo"])
        if let error = obj["error_description"] as? String ?? obj["error"] as? String { throw GitHubError.deviceFlow(error) }
        guard let device = obj["device_code"] as? String, let user = obj["user_code"] as? String,
              let uri = (obj["verification_uri"] as? String).flatMap(URL.init(string:)) else { throw GitHubError.invalidResponse }
        return Code(deviceCode: device, userCode: user, verificationURL: uri, interval: obj["interval"] as? Int ?? 5, expiresIn: obj["expires_in"] as? Int ?? 900)
    }

    func poll(_ code: Code) async throws -> String {
        var interval = code.interval
        let deadline = Date.now.addingTimeInterval(TimeInterval(code.expiresIn))
        while Date.now < deadline {
            try await Task.sleep(for: .seconds(interval))
            let obj = try await post("https://github.com/login/oauth/access_token", [
                "client_id": clientID, "device_code": code.deviceCode, "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
            ])
            if let token = obj["access_token"] as? String { return token }
            switch obj["error"] as? String {
            case "authorization_pending": continue
            case "slow_down": interval += 5
            case "expired_token": throw GitHubError.deviceFlow("The code expired. Start again.")
            case "access_denied": throw GitHubError.deviceFlow("Authorization was cancelled.")
            case let e?: throw GitHubError.deviceFlow(obj["error_description"] as? String ?? e)
            case nil: throw GitHubError.invalidResponse
            }
        }
        throw GitHubError.deviceFlow("The code expired. Start again.")
    }
}
