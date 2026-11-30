import Foundation
import WebKit

/// Resolves preview URLs to files. Pure logic so it can be unit tested without WebKit.
enum PreviewRouter {
    static let scheme = "pocketcode"

    static func url(projectID: UUID, relativePath: String, render: Bool = false) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = projectID.uuidString.lowercased()
        components.path = "/" + relativePath
        if render { components.queryItems = [URLQueryItem(name: "render", value: "1")] }
        return components.url!
    }

    enum Resolution: Equatable {
        case file(URL)
        case directoryIndex(URL)
        case notFound(String)
        case forbidden
    }

    /// Maps a URL path to a file inside `root`, refusing anything that escapes the project folder.
    static func resolve(path rawPath: String, root: URL) -> Resolution {
        let decoded = rawPath.removingPercentEncoding ?? rawPath
        let trimmed = decoded.hasPrefix("/") ? String(decoded.dropFirst()) : decoded
        let components = trimmed.split(separator: "/", omittingEmptySubsequences: true)
        if components.contains("..") { return .forbidden }
        let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path
        var candidate = root
        for c in components { candidate.appendPathComponent(String(c)) }
        let resolved = candidate.standardizedFileURL.resolvingSymlinksInPath()
        guard resolved.path == rootPath || resolved.path.hasPrefix(rootPath + "/") else { return .forbidden }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDir) else { return .notFound(trimmed) }
        if isDir.boolValue {
            for index in ["index.html", "index.htm"] {
                let i = resolved.appendingPathComponent(index)
                if FileManager.default.fileExists(atPath: i.path) { return .directoryIndex(i) }
            }
            return .notFound(trimmed.isEmpty ? "index.html" : trimmed + "/index.html")
        }
        return .file(resolved)
    }
}

/// Finds the main entry point of a project for the eye button.
enum PreviewEntryResolver {
    static let previewableExtensions: Set<String> = ["html", "htm", "md", "markdown", "json", "svg", "xml"]

    static func entry(root: URL, configured: String?, activeFile: String?) -> String? {
        let fm = FileManager.default
        func exists(_ rel: String) -> Bool { fm.fileExists(atPath: root.appendingPathComponent(rel).path) }

        if let configured, exists(configured) { return configured }
        for name in ["index.html", "index.htm"] where exists(name) { return name }

        // Any HTML file at the root.
        let rootItems = (try? fm.contentsOfDirectory(atPath: root.path)) ?? []
        if let html = rootItems.filter({ ["html", "htm"].contains(($0 as NSString).pathExtension.lowercased()) }).sorted().first {
            return html
        }
        for folder in ["public", "src", "docs", "dist", "www", "site", "build"] {
            for name in ["index.html", "index.htm"] where exists("\(folder)/\(name)") { return "\(folder)/\(name)" }
        }
        // If the user is looking at a renderable document, preview that.
        if let activeFile, previewableExtensions.contains((activeFile as NSString).pathExtension.lowercased()), exists(activeFile) {
            return activeFile
        }
        // Breadth-first search for any HTML file.
        let all = FileService.allFiles(in: root, showHidden: false, limit: 5000)
            .map(\.relativePath)
            .filter { ["html", "htm"].contains(($0 as NSString).pathExtension.lowercased()) }
            .sorted { a, b in
                let da = a.split(separator: "/").count, db = b.split(separator: "/").count
                return da == db ? a < b : da < db
            }
        if let first = all.first { return first }
        for readme in ["README.md", "readme.md", "Readme.md"] where exists(readme) { return readme }
        return nil
    }

    /// Markdown and JSON are rendered through a generated viewer page.
    static func needsRenderer(_ relativePath: String) -> Bool {
        ["md", "markdown", "json"].contains((relativePath as NSString).pathExtension.lowercased())
    }
}

/// Serves project files to WKWebView through the custom `pocketcode://` scheme. Nothing is exposed
/// on the network: only the app's own web view can load these URLs.
@MainActor
final class PreviewSchemeHandler: NSObject, @preconcurrency WKURLSchemeHandler {
    private var roots: [String: URL] = [:]
    private var activeTasks = Set<ObjectIdentifier>()
    var noStore = true
    /// Called for requests of files that don't exist (broken links).
    var onMissingResource: ((String) -> Void)?

    func register(projectID: UUID, root: URL) {
        roots[projectID.uuidString.lowercased()] = root
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        let taskID = ObjectIdentifier(urlSchemeTask)
        activeTasks.insert(taskID)
        guard let url = urlSchemeTask.request.url, let host = url.host?.lowercased() else {
            fail(urlSchemeTask, status: 400, message: "Bad request")
            return
        }
        let path = url.path

        if path.hasPrefix("/__pocketcode/") {
            serveInternal(String(path.dropFirst("/__pocketcode/".count)), task: urlSchemeTask, url: url)
            return
        }
        guard let root = roots[host] else {
            fail(urlSchemeTask, status: 404, message: "Unknown project")
            return
        }
        let render = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains { $0.name == "render" } ?? false

        switch PreviewRouter.resolve(path: path, root: root) {
        case .forbidden:
            fail(urlSchemeTask, status: 403, message: "Access outside the project folder is not allowed.")
        case .notFound(let rel):
            onMissingResource?(rel)
            fail(urlSchemeTask, status: 404, message: "File not found: \(rel)")
        case .file(let fileURL), .directoryIndex(let fileURL):
            let ext = fileURL.pathExtension.lowercased()
            if render, PreviewEntryResolver.needsRenderer(fileURL.lastPathComponent) {
                serveRenderedDocument(fileURL, task: urlSchemeTask, url: url)
            } else if ["ts", "tsx", "mts"].contains(ext) {
                serveTypeScript(fileURL, task: urlSchemeTask, url: url)
            } else {
                Task {
                    do {
                        let data = try await IO.run { try Data(contentsOf: fileURL, options: .mappedIfSafe) }
                        self.respond(urlSchemeTask, url: url, data: data, mime: FileService.mimeType(for: fileURL))
                    } catch {
                        self.fail(urlSchemeTask, status: 500, message: error.localizedDescription)
                    }
                }
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        activeTasks.remove(ObjectIdentifier(urlSchemeTask))
    }

    // MARK: Responses

    private func respond(_ task: any WKURLSchemeTask, url: URL, data: Data, mime: String, status: Int = 200) {
        guard activeTasks.remove(ObjectIdentifier(task)) != nil else { return }
        var headers = [
            "Content-Type": mime.hasPrefix("text/") || mime.contains("javascript") || mime.contains("json") ? "\(mime); charset=utf-8" : mime,
            "Content-Length": "\(data.count)",
            "Access-Control-Allow-Origin": "*",
        ]
        headers["Cache-Control"] = noStore ? "no-store" : "max-age=60"
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    private func fail(_ task: any WKURLSchemeTask, status: Int, message: String) {
        guard let url = task.request.url else { return }
        let html = "<!doctype html><meta name=viewport content='width=device-width'><body style='font:15px -apple-system;padding:24px;color:#555'><h3>\(status)</h3><p>\(message.htmlEscaped)</p></body>"
        respond(task, url: url, data: Data(html.utf8), mime: "text/html", status: status)
    }

    private func serveInternal(_ name: String, task: any WKURLSchemeTask, url: URL) {
        let allowed = ["marked.min.js"]
        guard allowed.contains(name),
              let resource = Bundle.main.url(forResource: (name as NSString).deletingPathExtension, withExtension: (name as NSString).pathExtension),
              let data = try? Data(contentsOf: resource) else {
            fail(task, status: 404, message: "Not found")
            return
        }
        respond(task, url: url, data: data, mime: "text/javascript")
    }

    private func serveTypeScript(_ fileURL: URL, task: any WKURLSchemeTask, url: URL) {
        Task {
            do {
                let source = try await IO.run { try TextFileCodec.read(url: fileURL, fallback: .utf8).text }
                let js = try await JSToolbox.shared.transpileTypeScript(source, fileName: fileURL.lastPathComponent)
                self.respond(task, url: url, data: Data(js.utf8), mime: "text/javascript")
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                let js = "console.error(\(Self.jsString("TypeScript error in \(fileURL.lastPathComponent): \(message)")));"
                self.respond(task, url: url, data: Data(js.utf8), mime: "text/javascript")
            }
        }
    }

    private func serveRenderedDocument(_ fileURL: URL, task: any WKURLSchemeTask, url: URL) {
        Task {
            do {
                let source = try await IO.run { try TextFileCodec.read(url: fileURL, fallback: .utf8).text }
                let html = fileURL.pathExtension.lowercased() == "json"
                    ? Self.jsonViewerPage(title: fileURL.lastPathComponent, json: source)
                    : Self.markdownPage(title: fileURL.lastPathComponent, markdown: source)
                self.respond(task, url: url, data: Data(html.utf8), mime: "text/html")
            } catch {
                self.fail(task, status: 500, message: error.localizedDescription)
            }
        }
    }

    // MARK: Generated pages

    nonisolated static func jsString(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s], options: [.fragmentsAllowed])) ?? Data("[\"\"]".utf8)
        let array = String(decoding: data, as: UTF8.self)
        // Prevent "</script>" from terminating inline scripts.
        return String(array.dropFirst().dropLast()).replacingOccurrences(of: "</", with: "<\\/")
    }

    nonisolated static func markdownPage(title: String, markdown: String) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(title.htmlEscaped)</title>
        <style>
        :root { color-scheme: light dark; }
        body { font: 16px/1.65 -apple-system, system-ui, sans-serif; max-width: 760px; margin: 0 auto; padding: 24px 20px 60px; }
        pre { background: rgba(127,127,127,.12); padding: 12px; border-radius: 10px; overflow-x: auto; }
        code { font: 13px ui-monospace, Menlo, monospace; background: rgba(127,127,127,.12); padding: 1px 5px; border-radius: 5px; }
        pre code { background: none; padding: 0; }
        blockquote { margin: 0; padding-left: 14px; border-left: 3px solid rgba(127,127,127,.4); color: gray; }
        table { border-collapse: collapse; } td, th { border: 1px solid rgba(127,127,127,.35); padding: 6px 10px; }
        img { max-width: 100%; } a { color: #4f7cff; }
        </style>
        <script src="/__pocketcode/marked.min.js"></script></head>
        <body><article id="content"></article>
        <script>
        var source = \(jsString(markdown));
        document.getElementById("content").innerHTML = marked.parse(source, { gfm: true });
        </script></body></html>
        """
    }

    nonisolated static func jsonViewerPage(title: String, json: String) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(title.htmlEscaped)</title>
        <style>
        :root { color-scheme: light dark; }
        body { font: 13px/1.6 ui-monospace, Menlo, monospace; padding: 16px; margin: 0; }
        details { margin-left: 14px; } summary { cursor: pointer; } .k { color: #c678dd; } .s { color: #50a14f; }
        .n { color: #d19a66; } .b { color: #4f7cff; } .z { color: gray; } .row { margin-left: 14px; }
        .err { color: #e5484d; white-space: pre-wrap; }
        </style></head><body><h3 style="font-family:-apple-system">\(title.htmlEscaped)</h3><div id="root"></div>
        <script>
        var raw = \(jsString(json));
        function esc(s) { return String(s).replace(/[&<>]/g, function (c) { return { "&": "&amp;", "<": "&lt;", ">": "&gt;" }[c]; }); }
        function leaf(v) {
          if (v === null) return '<span class="z">null</span>';
          if (typeof v === "string") return '<span class="s">"' + esc(v) + '"</span>';
          if (typeof v === "number") return '<span class="n">' + v + '</span>';
          return '<span class="b">' + v + '</span>';
        }
        function node(key, v, open) {
          var label = key === null ? "" : '<span class="k">' + esc(key) + '</span>: ';
          if (v === null || typeof v !== "object") return '<div class="row">' + label + leaf(v) + '</div>';
          var isArr = Array.isArray(v), keys = Object.keys(v);
          var html = '<details' + (open ? ' open' : '') + '><summary>' + label + (isArr ? 'Array(' + v.length + ')' : 'Object {' + keys.length + '}') + '</summary>';
          keys.forEach(function (k) { html += node(isArr ? Number(k) : k, v[k], false); });
          return html + '</details>';
        }
        try { document.getElementById("root").innerHTML = node(null, JSON.parse(raw), true); }
        catch (e) { document.getElementById("root").innerHTML = '<div class="err">Invalid JSON: ' + esc(e.message) + '</div>'; console.error("Invalid JSON: " + e.message); }
        </script></body></html>
        """
    }
}

extension String {
    var htmlEscaped: String {
        replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
