import Foundation

/// Seeds sample projects and opens a specific screen when launched with `-demoScreen <name>`.
/// Used to capture the App Store–style screenshots in CI; inactive in normal use.
@MainActor
enum DemoMode {
    static var requestedScreen: String? {
        UserDefaults.standard.string(forKey: "demoScreen")
    }

    static func run(_ app: AppModel) async {
        guard let screen = requestedScreen else { return }
        if app.projects.projects.isEmpty {
            let seeds: [(String, ProjectTemplate)] = [
                ("Aurora Landing", .landingPage), ("Portfolio", .portfolio), ("JS Playground", .jsPlayground),
                ("TypeScript Lab", .typeScript), ("Field Notes", .markdownNotes), ("Data Scripts", .python),
            ]
            for (name, template) in seeds { _ = try? await app.projects.create(name: name, template: template) }
            if let first = app.projects.projects.first(where: { $0.name == "Aurora Landing" }) { app.projects.setPinned(first, true) }
            for name in ["Portfolio", "JS Playground", "Field Notes"] {
                if let p = app.projects.projects.first(where: { $0.name == name }) { app.projects.markOpened(p) }
            }
        }
        guard let aurora = app.projects.projects.first(where: { $0.name == "Aurora Landing" }),
              let playground = app.projects.projects.first(where: { $0.name == "JS Playground" }) else { return }
        let root = app.projectRoot(aurora)

        func openAurora() {
            app.openProject(aurora, openInitialFile: false)
            for file in ["styles.css", "app.js", "index.html"] { app.editor.open(url: root.appendingPathComponent(file), project: aurora, root: root) }
        }

        switch screen {
        case "home":
            app.openProject(aurora, openInitialFile: false, switchToEditor: false)
            app.selectedTab = .home
        case "projects":
            app.selectedTab = .projects
        case "editor":
            openAurora()
        case "preview":
            openAurora()
            app.showPreview()
        case "split":
            openAurora()
            app.showPreview(split: true)
        case "console":
            app.openProject(playground)
            try? await Task.sleep(for: .seconds(1.5))
            if let doc = app.editor.activeDocument { await app.editor.run(doc, console: app.console) }
            app.showConsole = true
        case "palette":
            openAurora()
            try? await Task.sleep(for: .seconds(1))
            app.showPalette = true
        case "settings":
            app.selectedTab = .settings
            app.settingsRoute = .editor
        default:
            break
        }
    }
}
