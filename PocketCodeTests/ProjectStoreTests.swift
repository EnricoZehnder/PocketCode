import XCTest
@testable import PocketCode

@MainActor
final class ProjectStoreTests: XCTestCase {
    private func makeStores(base: URL, suite: String) -> (SettingsStore, ProjectStore) {
        let defaults = UserDefaults(suiteName: suite)!
        let settings = SettingsStore(defaults: defaults)
        return (settings, ProjectStore(settingsStore: settings, baseDirectory: base))
    }

    func testWebsiteTemplateCreatesLinkedFiles() async throws {
        let base = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let (_, store) = makeStores(base: base, suite: "test-\(UUID())")
        await store.load()
        let project = try await store.create(name: "Site", template: .website)
        let root = store.url(for: project)
        for file in ["index.html", "style.css", "script.js", "assets/logo.svg"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(file).path), file)
        }
        let html = try String(contentsOf: root.appendingPathComponent("index.html"), encoding: .utf8)
        XCTAssertTrue(html.contains(#"<link rel="stylesheet" href="style.css">"#))
        XCTAssertTrue(html.contains(#"<script src="script.js"></script>"#))
        XCTAssertTrue(html.contains(#"src="assets/logo.svg""#))
        XCTAssertEqual(PreviewEntryResolver.entry(root: root, configured: project.entryFile, activeFile: nil), "index.html")
    }

    func testEveryTemplateHasRealFiles() async throws {
        let base = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let (_, store) = makeStores(base: base, suite: "test-\(UUID())")
        await store.load()
        for template in ProjectTemplate.creatable where template != .custom {
            let p = try await store.create(name: template.rawValue, template: template)
            let files = FileService.allFiles(in: store.url(for: p), showHidden: false)
            XCTAssertFalse(files.isEmpty, "\(template) has no files")
        }
    }

    func testRenameDuplicateArchiveDelete() async throws {
        let base = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let (_, store) = makeStores(base: base, suite: "test-\(UUID())")
        await store.load()
        let p = try await store.create(name: "One", template: .blank)
        try await store.rename(p, to: "Two")
        let renamed = try XCTUnwrap(store.project(id: p.id))
        XCTAssertEqual(renamed.name, "Two")
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.url(for: renamed).appendingPathComponent("README.md").path))
        let copy = try await store.duplicate(renamed)
        XCTAssertNotEqual(copy.folderName, renamed.folderName)
        store.setArchived(copy, true)
        XCTAssertTrue(store.project(id: copy.id)?.isArchived == true)
        store.setPinned(renamed, true)
        XCTAssertTrue(store.project(id: renamed.id)?.isPinned == true)
        try await store.delete(copy)
        XCTAssertNil(store.project(id: copy.id))
    }

    /// QA steps 13–16: export, import, restart, data persists.
    func testExportImportAndPersistenceAcrossRestart() async throws {
        let base = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let suite = "test-\(UUID())"
        let (settings, store) = makeStores(base: base, suite: suite)
        await store.load()
        let p = try await store.create(name: "Exported", template: .website)
        store.setPinned(p, true)
        settings.settings.fontSize = 19

        let zip = try await store.exportArchive(p)
        XCTAssertTrue(FileManager.default.fileExists(atPath: zip.path))
        let imported = try await store.importArchive(at: zip)
        let importedRoot = store.url(for: imported)
        XCTAssertTrue(FileManager.default.fileExists(atPath: importedRoot.appendingPathComponent("index.html").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: importedRoot.appendingPathComponent("assets/logo.svg").path))

        // Let pending index writes finish, then "restart" with fresh stores.
        await store.flush()
        let (settings2, store2) = makeStores(base: base, suite: suite)
        await store2.load()
        XCTAssertEqual(settings2.settings.fontSize, 19)
        XCTAssertEqual(store2.project(id: p.id)?.isPinned, true)
        XCTAssertNotNil(store2.project(id: imported.id))
    }

    func testInvalidZipFailsCleanly() async throws {
        let base = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let (_, store) = makeStores(base: base, suite: "test-\(UUID())")
        await store.load()
        let bogus = base.appendingPathComponent("bogus.zip")
        try Data("not a zip".utf8).write(to: bogus)
        do {
            _ = try await store.importArchive(at: bogus)
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error is ZipError, "\(error)")
        }
    }
}
