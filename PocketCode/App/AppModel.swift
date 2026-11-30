import Foundation
import LocalAuthentication
import Observation
import SwiftUI
import UIKit

enum AppTab: String, Hashable, CaseIterable {
    case home, projects, editor, preview, settings
}

struct AppAlert: Identifiable {
    let id = UUID()
    var title: String
    var message: String
}

/// Root state container shared through the SwiftUI environment.
@MainActor
@Observable
final class AppModel {
    let settingsStore: SettingsStore
    let projects: ProjectStore
    let console: ConsoleStore
    let preview: PreviewController
    let editor: EditorModel
    let github: GitHubModel
    let backups: BackupService

    var selectedTab: AppTab = .home
    private(set) var currentProjectID: UUID?
    var showPalette = false
    var settingsRoute: SettingsRoute?
    /// Set by the command palette; the editor/projects screens react by showing their creation UI.
    var pendingNewFile = false
    var pendingNewProject = false
    var showConsole = false
    var showSplitPreview = false
    var alert: AppAlert?
    var toast: String?
    var isLocked = false
    private(set) var recentCommands: [String] = []
    @ObservationIgnored private var backgroundedAt: Date?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, baseDirectory: URL? = nil) {
        let settingsStore = SettingsStore(defaults: defaults)
        self.settingsStore = settingsStore
        let projects = ProjectStore(settingsStore: settingsStore, baseDirectory: baseDirectory)
        self.projects = projects
        let console = ConsoleStore()
        self.console = console
        preview = PreviewController(settingsStore: settingsStore, console: console)
        editor = EditorModel(settingsStore: settingsStore, projectStore: projects)
        github = GitHubModel()
        backups = BackupService(projects: projects, settingsStore: settingsStore, baseDirectory: baseDirectory)
        recentCommands = defaults.stringArray(forKey: "PocketCode.recentCommands") ?? []
        editor.app = self
        github.app = self
        isLocked = settingsStore.settings.biometricLock
    }

    var settings: AppSettings {
        get { settingsStore.settings }
        set { settingsStore.settings = newValue }
    }

    // MARK: Appearance

    var accentColor: Color { Color(uiColor: accentUIColor) }

    var accentUIColor: UIColor { Self.accentUIColor(for: settings.accent) }

    static func accentUIColor(for choice: AccentChoice) -> UIColor {
        switch choice {
        case .blue: UIColor(hex: 0x4F7CFF)
        case .indigo: UIColor(hex: 0x6E6BFF)
        case .purple: UIColor(hex: 0x9B6BFF)
        case .teal: UIColor(hex: 0x2EC4B6)
        case .green: UIColor(hex: 0x3FB950)
        case .orange: UIColor(hex: 0xF0883E)
        case .pink: UIColor(hex: 0xEC6CB9)
        case .graphite: UIColor(hex: 0x8B949E)
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch settings.colorScheme {
        case .system: nil
        case .dark: .dark
        case .light: .light
        }
    }

    var animation: Animation? { settings.reduceAnimations ? nil : .snappy(duration: 0.25) }

    // MARK: Projects

    var currentProject: ProjectMeta? { currentProjectID.flatMap { projects.project(id: $0) } }

    func projectRoot(_ project: ProjectMeta) -> URL { projects.url(for: project) }

    func openProject(_ project: ProjectMeta, openInitialFile: Bool = true, switchToEditor: Bool = true) {
        currentProjectID = project.id
        projects.markOpened(project)
        if openInitialFile, editor.documents(in: project.id).isEmpty {
            let root = projects.url(for: project)
            let candidate = projects.initialFile(for: project) ?? PreviewEntryResolver.entry(root: root, configured: project.entryFile, activeFile: nil).map { root.appendingPathComponent($0) }
            if let candidate, FileManager.default.fileExists(atPath: candidate.path) {
                editor.open(url: candidate, project: project, root: root)
            }
        } else if let doc = editor.documents(in: project.id).last {
            editor.activate(doc)
        }
        if switchToEditor { selectedTab = .editor }
    }

    func closeProject() async {
        if let id = currentProjectID { await editor.closeAll(in: id) }
        currentProjectID = nil
    }

    func openFile(_ url: URL) {
        guard let project = currentProject else { return }
        editor.open(url: url, project: project, root: projects.url(for: project))
        selectedTab = .editor
    }

    /// The eye button: saves pending edits, then renders the project's entry point.
    func showPreview(split: Bool = false) {
        guard let project = currentProject else {
            presentError(title: "No Project Open", message: "Open a project first, then tap the eye to preview it.")
            return
        }
        Task {
            await editor.saveAll()
            preview.open(project: project, root: projects.url(for: project), activeFile: editor.activeDocument?.relativePath)
            if split {
                withAnimation(animation) { showSplitPreview = true }
            } else {
                selectedTab = .preview
            }
        }
    }

    func previewFile(_ relativePath: String) {
        guard let project = currentProject else { return }
        Task {
            await editor.saveAll()
            preview.open(project: project, root: projects.url(for: project), file: relativePath)
            selectedTab = .preview
        }
    }

    // MARK: Messages

    func presentError(title: String, message: String) {
        DebugLog.shared.log("\(title): \(message)", level: .error)
        alert = AppAlert(title: title, message: message)
    }

    func present(_ error: Error, title: String) {
        presentError(title: title, message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(animation) { toast = message }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation(animation) { toast = nil }
        }
    }

    func recordCommand(_ id: String) {
        recentCommands.removeAll { $0 == id }
        recentCommands.insert(id, at: 0)
        if recentCommands.count > 8 { recentCommands.removeLast(recentCommands.count - 8) }
        UserDefaults.standard.set(recentCommands, forKey: "PocketCode.recentCommands")
    }

    // MARK: Lifecycle & lock

    func didEnterBackground() {
        backgroundedAt = .now
        Task {
            await editor.saveAll()
            if settings.autoBackup { await backups.backupIfNeeded() }
        }
    }

    func didBecomeActive() {
        if settings.biometricLock, let since = backgroundedAt, Date.now.timeIntervalSince(since) >= settings.lockGracePeriod {
            isLocked = true
        }
        backgroundedAt = nil
        if let doc = editor.activeDocument {
            Task { await doc.reloadFromDiskIfChanged(config: editor.currentConfig) }
        }
    }

    func unlock() async {
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // No passcode set on the device: the lock can't be enforced.
            isLocked = false
            presentError(title: "Lock Unavailable", message: "Set up a device passcode or Face ID to use the app lock. \(error?.localizedDescription ?? "")")
            settings.biometricLock = false
            return
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock PocketCode")
            if ok { isLocked = false }
        } catch {
            DebugLog.shared.log("Unlock failed: \(error.localizedDescription)", level: .warning)
        }
    }

    static func biometryName() -> String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Passcode"
        }
    }
}
