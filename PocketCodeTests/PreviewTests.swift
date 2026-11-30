import WebKit
import XCTest
@testable import PocketCode

final class PreviewRouterTests: XCTestCase {
    func testResolverBlocksTraversal() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("<h1>x</h1>".utf8).write(to: root.appendingPathComponent("index.html"))
        try FileManager.default.createDirectory(at: root.appendingPathComponent("docs"), withIntermediateDirectories: true)
        try Data("d".utf8).write(to: root.appendingPathComponent("docs/index.html"))

        XCTAssertEqual(PreviewRouter.resolve(path: "/../../etc/passwd", root: root), .forbidden)
        XCTAssertEqual(PreviewRouter.resolve(path: "/%2E%2E/secret", root: root), .forbidden)
        if case .file(let url) = PreviewRouter.resolve(path: "/index.html", root: root) {
            XCTAssertEqual(url.lastPathComponent, "index.html")
        } else { XCTFail() }
        if case .directoryIndex(let url) = PreviewRouter.resolve(path: "/docs/", root: root) {
            XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, "docs")
        } else { XCTFail() }
        XCTAssertEqual(PreviewRouter.resolve(path: "/missing.css", root: root), .notFound("missing.css"))
    }

    func testEntryResolution() throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertNil(PreviewEntryResolver.entry(root: root, configured: nil, activeFile: nil))
        try FileManager.default.createDirectory(at: root.appendingPathComponent("public"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: root.appendingPathComponent("public/index.html"))
        XCTAssertEqual(PreviewEntryResolver.entry(root: root, configured: nil, activeFile: nil), "public/index.html")
        try Data("y".utf8).write(to: root.appendingPathComponent("index.html"))
        XCTAssertEqual(PreviewEntryResolver.entry(root: root, configured: nil, activeFile: nil), "index.html")
        XCTAssertEqual(PreviewEntryResolver.entry(root: root, configured: "public/index.html", activeFile: nil), "public/index.html")
    }

    func testJSStringEscapesScriptTags() {
        XCTAssertFalse(PreviewSchemeHandler.jsString("</script><b>").contains("</script>"))
    }
}

/// End-to-end QA of the eye-button pipeline: real WKWebView + pocketcode:// scheme handler.
@MainActor
final class PreviewIntegrationTests: XCTestCase {
    func testWebsiteRendersRunsJavaScriptAndLiveReloads() async throws {
        let base = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let defaults = UserDefaults(suiteName: "test-\(UUID())")!
        let app = AppModel(defaults: defaults, baseDirectory: base)
        await app.projects.load()

        // 2. Create a new HTML project.
        let project = try await app.projects.create(name: "QA Site", template: .website)
        let root = app.projectRoot(project)

        // 4–6. Edit HTML, CSS (colours) and JS (button behaviour).
        try """
        <!DOCTYPE html><html><head><meta name="viewport" content="width=device-width">
        <link rel="stylesheet" href="style.css"></head>
        <body><button id="btn">Tap</button><img id="logo" src="assets/logo.svg"><script src="script.js"></script></body></html>
        """.write(to: root.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
        try "body { background-color: rgb(0, 0, 255); }".write(to: root.appendingPathComponent("style.css"), atomically: true, encoding: .utf8)
        try """
        document.getElementById("btn").addEventListener("click", () => {
          document.getElementById("btn").textContent = "Clicked";
          console.log("button clicked");
        });
        console.warn("loaded");
        """.write(to: root.appendingPathComponent("script.js"), atomically: true, encoding: .utf8)

        // 7–8. Tap the eye: the real site renders with project-relative CSS/JS/images.
        app.openProject(project, openInitialFile: false, switchToEditor: false)
        app.preview.open(project: project, root: root, activeFile: nil)
        let web = app.preview.webView!
        web.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        let loaded = await waitUntil(timeout: 20) { app.preview.state == .loaded }
        XCTAssertTrue(loaded, "preview did not load: \(app.preview.state)")

        let bg = try await web.evaluateJavaScript("getComputedStyle(document.body).backgroundColor") as? String
        XCTAssertEqual(bg, "rgb(0, 0, 255)")
        let imageOK = await waitUntil {
            ((try? await web.evaluateJavaScript("document.getElementById('logo').naturalWidth > 0")) as? Bool) == true
        }
        XCTAssertTrue(imageOK, "assets/logo.svg should load through the scheme handler")

        // 9. JavaScript interaction.
        _ = try await web.evaluateJavaScript("document.getElementById('btn').click(); 0")
        let label = try await web.evaluateJavaScript("document.getElementById('btn').textContent") as? String
        XCTAssertEqual(label, "Clicked")

        // 10. Console output is captured.
        let consoleOK = await waitUntil {
            app.console.entries.contains { $0.message == "button clicked" && $0.level == .log }
                && app.console.entries.contains { $0.message == "loaded" && $0.level == .warn }
        }
        XCTAssertTrue(consoleOK, "console: \(app.console.entries.map(\.message))")

        // 11–12. Edit again and verify live refresh (CSS hot reload).
        try "body { background-color: rgb(255, 0, 0); }".write(to: root.appendingPathComponent("style.css"), atomically: true, encoding: .utf8)
        app.preview.fileDidChange(projectID: project.id, relativePath: "style.css")
        let reloaded = await waitUntil(timeout: 15) {
            ((try? await web.evaluateJavaScript("getComputedStyle(document.body).backgroundColor")) as? String) == "rgb(255, 0, 0)"
        }
        XCTAssertTrue(reloaded, "live reload did not apply the new CSS")

        // Broken links are reported.
        try "<script src='missing.js'></script>".write(to: root.appendingPathComponent("broken.html"), atomically: true, encoding: .utf8)
        app.preview.open(project: project, root: root, file: "broken.html")
        let reported = await waitUntil { app.console.entries.contains { $0.message.contains("missing.js") } }
        XCTAssertTrue(reported)
    }

    func testTypeScriptAndMarkdownRenderInPreview() async throws {
        let base = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let app = AppModel(defaults: UserDefaults(suiteName: "test-\(UUID())")!, baseDirectory: base)
        await app.projects.load()
        let project = try await app.projects.create(name: "TS", template: .typeScript)
        let root = app.projectRoot(project)
        app.preview.open(project: project, root: root, activeFile: nil)
        let web = app.preview.webView!
        web.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        let rendered = await waitUntil(timeout: 20) {
            (((try? await web.evaluateJavaScript("document.querySelector('#app h1') ? document.querySelector('#app h1').textContent : ''")) as? String) ?? "").contains("Hello from PocketCode")
        }
        XCTAssertTrue(rendered, "TypeScript modules should be transpiled and executed; console: \(app.console.entries.map(\.message))")

        let notes = try await app.projects.create(name: "Notes", template: .markdownNotes)
        app.preview.open(project: notes, root: app.projectRoot(notes), activeFile: nil)
        let md = await waitUntil(timeout: 20) {
            ((try? await web.evaluateJavaScript("document.querySelector('article h1') ? document.querySelector('article h1').textContent : ''")) as? String) == "Notes"
        }
        XCTAssertTrue(md, "Markdown should render to HTML")
    }
}
