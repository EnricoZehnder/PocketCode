import SwiftUI
import UniformTypeIdentifiers
import WebKit
import os

enum SettingsRoute: Hashable {
    case appearance, editor, preview, keyboard, files, github, privacy, advanced, about
}

struct SettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: Binding(get: { app.settingsRoute.map { [$0] } ?? [] }, set: { app.settingsRoute = $0.last })) {
            List {
                Section {
                    link(.appearance, "Appearance", "paintpalette", .pink)
                    link(.editor, "Editor", "chevron.left.forwardslash.chevron.right", .blue)
                    link(.preview, "Preview", "eye", .teal)
                    link(.keyboard, "Keyboard", "keyboard", .gray)
                    link(.files, "Files & Projects", "folder", .orange)
                }
                Section {
                    link(.github, "GitHub", "arrow.triangle.branch", .purple)
                    link(.privacy, "Privacy & Security", "lock.shield", .green)
                    link(.advanced, "Advanced", "wrench.and.screwdriver", .indigo)
                    link(.about, "About PocketCode", "info.circle", .secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .appearance: AppearanceSettings()
                case .editor: EditorSettings()
                case .preview: PreviewSettings()
                case .keyboard: KeyboardSettings()
                case .files: FilesSettings()
                case .github: GitHubAccountView()
                case .privacy: PrivacySettings()
                case .advanced: AdvancedSettings()
                case .about: AboutView()
                }
            }
        }
    }

    private func link(_ route: SettingsRoute, _ title: String, _ symbol: String, _ tint: Color) -> some View {
        NavigationLink(value: route) {
            Label { Text(title) } icon: { IconBadge(symbol: symbol, tint: tint, size: 28) }
        }
    }
}

/// Slider row with a live value label.
struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value)).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: $value, in: range, step: step) { Text(title) }
        }
    }
}

// MARK: - Appearance

struct AppearanceSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var store = app.settingsStore
        Form {
            Section("Theme") {
                Picker("Appearance", selection: $store.settings.colorScheme) {
                    ForEach(AppColorScheme.allCases) { Text($0.label).tag($0) }
                }
                Toggle("OLED Black", isOn: $store.settings.oledBlack)
            }
            Section("Accent Color") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 14) {
                    ForEach(AccentChoice.allCases) { choice in
                        Button { store.settings.accent = choice } label: {
                            VStack(spacing: 6) {
                                Circle().fill(color(choice)).frame(width: 30, height: 30)
                                    .overlay(Circle().strokeBorder(Color.primary, lineWidth: store.settings.accent == choice ? 2.5 : 0).padding(-4))
                                Text(choice.label).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(choice.label)
                        .accessibilityAddTraits(store.settings.accent == choice ? .isSelected : [])
                    }
                }
                .padding(.vertical, 6)
            }
            Section("Editor Theme") {
                ForEach(EditorThemeID.allCases) { theme in
                    Button { store.settings.editorTheme = theme } label: {
                        HStack {
                            ThemeSwatch(theme: theme)
                            Text(theme.label).foregroundStyle(.primary)
                            Spacer()
                            if store.settings.editorTheme == theme { Image(systemName: "checkmark").foregroundStyle(app.accentColor) }
                        }
                    }
                }
            }
            Section("Layout") {
                Picker("Interface Density", selection: $store.settings.density) {
                    ForEach(InterfaceDensity.allCases) { Text($0.label).tag($0) }
                }
                SliderRow(title: "Corner Radius", value: $store.settings.cornerRadius, range: 0...24, step: 1) { "\(Int($0)) pt" }
                Toggle("Reduce Animations", isOn: $store.settings.reduceAnimations)
            }
        }
        .navigationTitle("Appearance")
    }

    private func color(_ choice: AccentChoice) -> Color {
        Color(uiColor: AppModel.accentUIColor(for: choice))
    }
}

struct ThemeSwatch: View {
    let theme: EditorThemeID
    var body: some View {
        let p = theme.palette
        HStack(spacing: 0) {
            Color(hex: p.background)
            Color(hex: p.keyword)
            Color(hex: p.string)
            Color(hex: p.function)
        }
        .frame(width: 56, height: 22)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.15)))
    }
}

// MARK: - Editor

struct EditorSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var store = app.settingsStore
        Form {
            Section("Font") {
                Picker("Font Family", selection: $store.settings.fontFamily) {
                    ForEach(EditorFontFamily.allCases) { Text($0.label).tag($0) }
                }
                SliderRow(title: "Font Size", value: $store.settings.fontSize, range: 9...28, step: 1) { "\(Int($0)) pt" }
                SliderRow(title: "Line Height", value: $store.settings.lineHeight, range: 1.0...2.0, step: 0.05) { String(format: "%.2f×", $0) }
                Text("const greeting = \"Hello, PocketCode\";")
                    .font(Font(EditorFonts.font(store.settings.fontFamily, size: store.settings.fontSize)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            Section("Indentation") {
                Stepper("Tab Size: \(store.settings.tabSize)", value: $store.settings.tabSize, in: 1...8)
                Picker("Indent Using", selection: $store.settings.useSpaces) {
                    Text("Spaces").tag(true)
                    Text("Tabs").tag(false)
                }
                .pickerStyle(.segmented)
                Toggle("Auto Indent", isOn: $store.settings.autoIndent)
            }
            Section("Typing") {
                Toggle("Auto Close Brackets", isOn: $store.settings.autoCloseBrackets)
                Toggle("Auto Close Quotes", isOn: $store.settings.autoCloseQuotes)
                Toggle("Autocomplete Suggestions", isOn: $store.settings.autocomplete)
            }
            Section("Display") {
                Toggle("Word Wrap", isOn: $store.settings.wordWrap)
                Toggle("Line Numbers", isOn: $store.settings.showLineNumbers)
                Toggle("Highlight Current Line", isOn: $store.settings.highlightCurrentLine)
                Toggle("Highlight Matching Brackets", isOn: $store.settings.highlightBrackets)
                Toggle("Code Folding", isOn: $store.settings.codeFolding)
                Toggle("Show Invisible Characters", isOn: $store.settings.showInvisibles)
                Toggle("Page Guide", isOn: $store.settings.showPageGuide)
                if store.settings.showPageGuide {
                    Stepper("Guide Column: \(store.settings.pageGuideColumn)", value: $store.settings.pageGuideColumn, in: 40...160, step: 4)
                }
            }
            Section {
                Toggle("Syntax Error Indicators", isOn: $store.settings.syntaxCheck)
            } footer: {
                Text("Checks JavaScript (JavaScriptCore), TypeScript (Sucrase parser) and JSON as you type.")
            }
            Section {
                Toggle("Auto Save", isOn: $store.settings.autoSave)
                if store.settings.autoSave {
                    SliderRow(title: "Auto Save Delay", value: $store.settings.autoSaveDelay, range: 0.3...10, step: 0.1) { String(format: "%.1f s", $0) }
                }
                Toggle("Format on Save", isOn: $store.settings.formatOnSave)
            } header: {
                Text("Saving")
            } footer: {
                Text("Format on Save runs Prettier on manual saves (⌘S) for HTML, CSS, JS, TS, JSON, Markdown and YAML.")
            }
            Section {
                Text("A minimap isn't offered: on a 6.3\" screen it would take space from the code without being readable.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Editor")
    }
}

// MARK: - Preview

struct PreviewSettings: View {
    @Environment(AppModel.self) private var app
    @State private var cleared = false

    var body: some View {
        @Bindable var store = app.settingsStore
        Form {
            Section("Live Reload") {
                Toggle("Automatic Refresh", isOn: $store.settings.autoRefresh)
                SliderRow(title: "Refresh Delay", value: $store.settings.refreshDelay, range: 0...3, step: 0.1) { String(format: "%.1f s", $0) }
                Toggle("Hot-Reload CSS Without Reloading", isOn: $store.settings.hotReloadCSS)
                Toggle("Keep Scroll Position on Reload", isOn: $store.settings.preserveScrollOnReload)
            }
            Section("Viewport") {
                Picker("Default Device", selection: $store.settings.defaultViewport) {
                    ForEach(ViewportPreset.allCases.filter { $0 != .custom }) { Text($0.label).tag($0) }
                }
                Picker("Default Orientation", selection: $store.settings.defaultOrientation) {
                    ForEach(ViewportOrientation.allCases) { Text($0.label).tag($0) }
                }
                SliderRow(title: "Preview Zoom", value: $store.settings.previewZoom, range: 0.5...2, step: 0.05) { "\(Int(($0 * 100).rounded()))%" }
                Toggle("Show Viewport Dimensions", isOn: $store.settings.showViewportSize)
            }
            Section("Page") {
                Toggle("JavaScript Enabled", isOn: $store.settings.javaScriptEnabled)
                Toggle("Capture Console Messages", isOn: $store.settings.consoleLogging)
                Toggle("Error Overlay", isOn: $store.settings.errorOverlay)
                Picker("Cache", selection: $store.settings.cacheBehavior) {
                    ForEach(PreviewCacheBehavior.allCases) { Text($0.label).tag($0) }
                }
            }
            Section {
                Button(role: .destructive) {
                    Task { await app.preview.clearWebsiteData(); cleared = true }
                } label: { Label(cleared ? "Website Data Cleared" : "Clear Website Data", systemImage: "trash") }
            } footer: {
                Text("Removes cookies, localStorage, IndexedDB and cached files created by previewed pages.")
            }
        }
        .navigationTitle("Preview")
        .onChange(of: store.settings.defaultViewport) { _, v in app.preview.viewport = v }
        .onChange(of: store.settings.defaultOrientation) { _, v in app.preview.orientation = v }
    }
}

// MARK: - Keyboard

struct KeyboardSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var store = app.settingsStore
        Form {
            Section {
                Toggle("Show Developer Toolbar", isOn: $store.settings.showToolbar)
                Toggle("Haptic Feedback", isOn: $store.settings.hapticFeedback)
            }
            Section {
                ForEach(store.settings.toolbarKeys, id: \.self) { key in
                    HStack {
                        Text(key).font(.system(.body, design: .monospaced)).frame(width: 30)
                        Text(KeyboardToolbar.accessibilityName(for: key)).foregroundStyle(.secondary)
                    }
                }
                .onMove { store.settings.toolbarKeys.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { store.settings.toolbarKeys.remove(atOffsets: $0) }
                Menu {
                    ForEach(AppSettings.availableToolbarKeys.filter { !store.settings.toolbarKeys.contains($0) }, id: \.self) { key in
                        Button("\(key)  \(KeyboardToolbar.accessibilityName(for: key))") { store.settings.toolbarKeys.append(key) }
                    }
                } label: { Label("Add Key", systemImage: "plus.circle") }
                Button("Restore Default Keys") { store.settings.toolbarKeys = AppSettings.defaultToolbarKeys }
            } header: {
                HStack { Text("Toolbar Keys"); Spacer(); EditButton().font(.caption) }
            }
            Section("Text Input") {
                Toggle("Automatic Capitalization", isOn: $store.settings.autoCapitalization)
                Toggle("Auto-Correction & Spell Check", isOn: $store.settings.autoCorrection)
            }
            Section {
                Toggle("Hardware Keyboard Shortcuts", isOn: $store.settings.hardwareShortcuts)
                if store.settings.hardwareShortcuts {
                    ForEach(Self.shortcuts.indices, id: \.self) { i in
                        LabeledContent(Self.shortcuts[i].1) { Text(Self.shortcuts[i].0).font(.callout.monospaced()) }
                    }
                }
            } header: { Text("Hardware Keyboard") }
        }
        .navigationTitle("Keyboard")
    }

    static let shortcuts: [(String, String)] = [
        ("⌘S", "Save"), ("⌥⌘S", "Save All"), ("⌘F", "Find"), ("⌥⌘F", "Find & Replace"), ("⌘G / ⇧⌘G", "Next / Previous Match"),
        ("⌘L", "Go to Line"), ("⌘P", "Quick Open"), ("⇧⌘P", "Command Palette"), ("⌘R", "Preview"), ("⇧⌘F", "Format"),
        ("⌘/", "Toggle Comment"), ("⌘W", "Close Tab"), ("⇧⌘E", "Explorer"), ("⇧⌘C", "Console"), ("⌘Z / ⇧⌘Z", "Undo / Redo"),
    ]
}

// MARK: - Files

struct FilesSettings: View {
    @Environment(AppModel.self) private var app
    @State private var share: ShareItem?
    @State private var moving = false

    var body: some View {
        @Bindable var store = app.settingsStore
        Form {
            Section {
                Picker("Projects Location", selection: Binding(get: { store.settings.projectsLocation }, set: { newValue in
                    moving = true
                    Task {
                        do { try await app.projects.relocate(to: newValue) } catch { app.present(error, title: "Couldn't Move Projects") }
                        moving = false
                    }
                })) {
                    ForEach(ProjectsLocation.allCases) { Text($0.label).tag($0) }
                }
                .disabled(moving)
            } header: { Text("Storage") } footer: { Text(store.settings.projectsLocation.detail + " Changing this moves all projects.") }
            Section("Projects") {
                Stepper("Recent Projects Shown: \(store.settings.recentProjectLimit)", value: $store.settings.recentProjectLimit, in: 0...20)
                Toggle("Confirm Before Deleting", isOn: $store.settings.confirmBeforeDelete)
                Toggle("Show Hidden Files", isOn: $store.settings.showHiddenFiles)
            }
            Section("New Files") {
                Picker("Default Encoding", selection: $store.settings.defaultEncoding) {
                    ForEach(TextEncodingChoice.allCases) { Text($0.label).tag($0) }
                }
                Picker("Default File Type", selection: $store.settings.defaultNewFileExtension) {
                    ForEach(CodeLanguage.allCases) { Text("\($0.displayName) (.\($0.defaultExtension))").tag($0.defaultExtension) }
                }
            }
            Section("Import & Export") {
                Toggle("Include Hidden Files in Exports", isOn: $store.settings.includeHiddenFilesInExport)
            }
            Section {
                Toggle("Automatic Backups", isOn: $store.settings.autoBackup)
                Stepper("Keep \(store.settings.backupsToKeep) per Project", value: $store.settings.backupsToKeep, in: 1...30)
                NavigationLink("Manage Backups (\(app.backups.backups.count), \(app.backups.totalSize.byteString))") { BackupsView() }
            } header: { Text("Backups") } footer: {
                Text("Modified projects are zipped when PocketCode goes to the background.")
            }
        }
        .navigationTitle("Files & Projects")
        .overlay { if moving { ProgressView("Moving projects…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)) } }
    }
}

struct BackupsView: View {
    @Environment(AppModel.self) private var app
    @State private var share: ShareItem?

    var body: some View {
        List {
            Section {
                Button { Task { await backupAll() } } label: { Label("Back Up All Projects Now", systemImage: "arrow.clockwise.icloud") }
                    .disabled(app.backups.isWorking)
            }
            if app.backups.backups.isEmpty {
                ContentUnavailableView("No Backups", systemImage: "archivebox", description: Text("Backups appear here after PocketCode goes to the background."))
            }
            ForEach(app.backups.backups) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.projectName).font(.body.weight(.medium))
                    Text("\(entry.date.formatted(date: .abbreviated, time: .shortened)) · \(entry.size.byteString)").font(.caption).foregroundStyle(.secondary)
                }
                .swipeActions {
                    Button(role: .destructive) { Task { await app.backups.delete(entry) } } label: { Label("Delete", systemImage: "trash") }
                    Button { share = ShareItem(items: [entry.url]) } label: { Label("Share", systemImage: "square.and.arrow.up") }.tint(.blue)
                }
                .contextMenu {
                    Button { restore(entry) } label: { Label("Restore as New Project", systemImage: "arrow.uturn.backward") }
                    Button { share = ShareItem(items: [entry.url]) } label: { Label("Share", systemImage: "square.and.arrow.up") }
                    Button(role: .destructive) { Task { await app.backups.delete(entry) } } label: { Label("Delete", systemImage: "trash") }
                }
            }
            if !app.backups.backups.isEmpty {
                Button("Delete All Backups", role: .destructive) { Task { await app.backups.deleteAll() } }
            }
        }
        .navigationTitle("Backups")
        .sheet(item: $share) { ShareSheet(items: $0.items) }
        .task { await app.backups.refresh() }
    }

    private func backupAll() async {
        for project in app.projects.projects where !project.isArchived {
            do { try await app.backups.backup(project) } catch { app.present(error, title: "Backup Failed"); return }
        }
        app.showToast("Backups complete")
    }

    private func restore(_ entry: BackupEntry) {
        Task {
            do { let p = try await app.backups.restore(entry); app.showToast("Restored “\(p.name)”") }
            catch { app.present(error, title: "Restore Failed") }
        }
    }
}

// MARK: - Privacy

struct PrivacySettings: View {
    @Environment(AppModel.self) private var app
    @State private var tempSize: Int64 = 0

    var body: some View {
        @Bindable var store = app.settingsStore
        Form {
            Section {
                Toggle("Require \(AppModel.biometryName())", isOn: $store.settings.biometricLock)
                if store.settings.biometricLock {
                    Picker("Lock After", selection: $store.settings.lockGracePeriod) {
                        Text("Immediately").tag(0.0)
                        Text("1 Minute").tag(60.0)
                        Text("5 Minutes").tag(300.0)
                        Text("15 Minutes").tag(900.0)
                    }
                }
            } header: { Text("App Lock") } footer: { Text("Uses Face ID, Touch ID or your device passcode when PocketCode returns from the background.") }
            Section("Data") {
                Button("Clear Recent Projects") { app.projects.clearRecents(); app.showToast("Recent projects cleared") }
                Button("Clear Cached Previews") { Task { await app.preview.clearWebsiteData(); app.showToast("Preview cache cleared") } }
                Button("Clear Temporary Files (\(tempSize.byteString))") { Task { await clearTemp() } }
            }
            Section("Privacy") {
                Label("Projects are stored locally on this iPhone.", systemImage: "iphone")
                Label("No analytics, tracking or telemetry are collected — there's nothing to opt out of.", systemImage: "hand.raised")
                Label("GitHub tokens are kept in the iOS Keychain on this device only.", systemImage: "key")
                Label("The preview loads project files through a private in-app scheme; no local web server or network port is opened.", systemImage: "network.slash")
                Label("Network access happens only when you use GitHub or a previewed page loads web resources.", systemImage: "arrow.up.arrow.down")
            }
            .font(.callout)
        }
        .navigationTitle("Privacy & Security")
        .task { await measureTemp() }
    }

    private func measureTemp() async {
        tempSize = await IO.value { FileService.size(of: FileManager.default.temporaryDirectory) }
    }

    private func clearTemp() async {
        await IO.value {
            let fm = FileManager.default
            for url in (try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil)) ?? [] { try? fm.removeItem(at: url) }
        }
        await measureTemp()
        app.showToast("Temporary files cleared")
    }
}

// MARK: - Advanced

struct AdvancedSettings: View {
    @Environment(AppModel.self) private var app
    @State private var showReset = false
    @State private var exportDoc: SettingsDocument?
    @State private var showImport = false
    @State private var memory: String = "–"
    @State private var share: ShareItem?

    var body: some View {
        @Bindable var store = app.settingsStore
        Form {
            Section("Diagnostics") {
                LabeledContent("Memory Available to App", value: memory)
                LabeledContent("Projects", value: "\(app.projects.projects.count)")
                LabeledContent("Open Tabs", value: "\(app.editor.documents.count) (\(app.editor.documents.filter(\.isLoaded).count) loaded)")
                LabeledContent("Last Preview Load", value: app.preview.lastLoadDuration.map { String(format: "%.0f ms", $0 * 1000) } ?? "–")
                LabeledContent("Preview Reloads", value: "\(app.preview.reloadCount) (+\(app.preview.cssHotReloads) CSS hot reloads)")
                LabeledContent("Free Storage", value: FileService.availableCapacity()?.byteString ?? "–")
            }
            Section {
                Toggle("Debug Logging", isOn: $store.settings.debugLogging)
                NavigationLink("View Debug Log") { DebugLogView() }
            } footer: { Text("Logs stay on device. Share them manually if you need to report a problem.") }
            Section("Developer Console") {
                Stepper("Max Entries: \(store.settings.consoleMaxEntries)", value: $store.settings.consoleMaxEntries, in: 100...10000, step: 100)
                Toggle("Preserve Log on Reload", isOn: $store.settings.consolePreserveOnReload)
                Toggle("Show Timestamps", isOn: $store.settings.consoleShowTimestamps)
            }
            Section("Settings") {
                Button { exportDoc = (try? app.settingsStore.exportData()).map { SettingsDocument(data: $0) } } label: { Label("Export Settings", systemImage: "square.and.arrow.up") }
                Button { showImport = true } label: { Label("Import Settings", systemImage: "square.and.arrow.down") }
                Button(role: .destructive) { showReset = true } label: { Label("Reset All Settings", systemImage: "arrow.counterclockwise") }
            }
            Section("Version") {
                LabeledContent("Version", value: Bundle.main.appVersion)
                LabeledContent("Build", value: Bundle.main.buildNumber)
            }
        }
        .navigationTitle("Advanced")
        .task {
            while !Task.isCancelled {
                memory = Diagnostics.availableMemory().byteString
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .fileExporter(isPresented: Binding(get: { exportDoc != nil }, set: { if !$0 { exportDoc = nil } }), document: exportDoc, contentType: .json, defaultFilename: "PocketCode-Settings") { result in
            if case .failure(let error) = result { app.present(error, title: "Export Failed") }
        }
        .fileImporter(isPresented: $showImport, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    try app.settingsStore.importData(Data(contentsOf: url))
                    app.showToast("Settings imported")
                } catch { app.present(error, title: "Import Failed") }
            case .failure(let error):
                app.present(error, title: "Import Failed")
            }
        }
        .confirmationDialog("Reset all settings to their defaults?", isPresented: $showReset, titleVisibility: .visible) {
            Button("Reset Settings", role: .destructive) { app.settingsStore.reset(); app.showToast("Settings reset") }
        } message: { Text("Your projects aren't affected.") }
    }
}

struct SettingsDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct DebugLogView: View {
    @State private var entries: [DebugLog.Entry] = []
    @State private var share: ShareItem?

    var body: some View {
        List(entries.reversed()) { e in
            VStack(alignment: .leading, spacing: 2) {
                Text(e.message).font(.caption.monospaced())
                Text("\(e.date.formatted(date: .omitted, time: .standard)) · \(e.level.rawValue)").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .overlay { if entries.isEmpty { ContentUnavailableView("No Log Entries", systemImage: "doc.text", description: Text("Enable Debug Logging to record app events.")) } }
        .navigationTitle("Debug Log")
        .toolbar {
            Button { share = ShareItem(items: [DebugLog.shared.exportText()]) } label: { Image(systemName: "square.and.arrow.up") }
            Button(role: .destructive) { DebugLog.shared.clear(); entries = [] } label: { Image(systemName: "trash") }
        }
        .sheet(item: $share) { ShareSheet(items: $0.items) }
        .onAppear { entries = DebugLog.shared.entries }
    }
}

enum Diagnostics {
    /// Memory the app can still allocate before iOS terminates it (os_proc_available_memory).
    static func availableMemory() -> Int64 {
        Int64(os_proc_available_memory())
    }
}

extension Bundle {
    var appVersion: String { infoDictionary?["CFBundleShortVersionString"] as? String ?? "–" }
    var buildNumber: String { infoDictionary?["CFBundleVersion"] as? String ?? "–" }
}

// MARK: - About

struct AboutView: View {
    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image("LaunchLogo").resizable().frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    VStack(alignment: .leading) {
                        Text("PocketCode").font(.title3.weight(.bold))
                        Text("Version \(Bundle.main.appVersion) (\(Bundle.main.buildNumber))").foregroundStyle(.secondary)
                    }
                }
            }
            Section("Execution Support") {
                LabeledContent("HTML, CSS, SVG", value: "Live preview")
                LabeledContent("JavaScript", value: "Preview + JavaScriptCore")
                LabeledContent("TypeScript", value: "Types stripped (no type check)")
                LabeledContent("Markdown, JSON", value: "Rendered preview")
                LabeledContent("Python, Swift, C, C++, C#, Java, PHP, SQL, XML, YAML, Shell", value: "Editing only")
            }
            .font(.callout)
            Section("Open Source") {
                Text("Runestone & TreeSitterLanguages — Simon B. Støvring (MIT)")
                Text("Tree-sitter grammars — respective authors (MIT)")
                Text("ZIPFoundation — Thomas Zoechling (MIT)")
                Text("Prettier — James Long and contributors (MIT)")
                Text("Sucrase — Alan Pierce (MIT)")
                Text("marked — Christopher Jeffrey and contributors (MIT)")
            }
            .font(.callout)
        }
        .navigationTitle("About")
    }
}
