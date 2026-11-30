import SwiftUI

@main
struct PocketCodeApp: App {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .tint(app.accentColor)
                .preferredColorScheme(app.preferredColorScheme)
                .task {
                    await app.projects.load()
                    await app.github.restoreSession()
                    await app.backups.refresh()
                    await DemoMode.run(app)
                }
                .onOpenURL { url in handleIncoming(url) }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: app.didEnterBackground()
            case .active: app.didBecomeActive()
            default: break
            }
        }
    }

    /// ZIP archives shared to PocketCode ("Open in PocketCode") are imported as projects.
    private func handleIncoming(_ url: URL) {
        guard url.isFileURL else { return }
        Task {
            do {
                let project: ProjectMeta
                if url.pathExtension.lowercased() == "zip" {
                    project = try await app.projects.importArchive(at: url)
                } else {
                    project = try await app.projects.importFolder(at: url)
                }
                app.showToast("Imported “\(project.name)”")
                app.selectedTab = .projects
            } catch {
                app.present(error, title: "Import Failed")
            }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.selectedTab) {
            HomeView()
                .tabItem { Label("Home", systemImage: "house") }
                .tag(AppTab.home)
            ProjectsView()
                .tabItem { Label("Projects", systemImage: "folder") }
                .tag(AppTab.projects)
            EditorScreen()
                .tabItem { Label("Editor", systemImage: "chevron.left.forwardslash.chevron.right") }
                .tag(AppTab.editor)
            PreviewScreen()
                .tabItem { Label("Preview", systemImage: "eye") }
                .tag(AppTab.preview)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
        .sheet(isPresented: $app.showPalette) {
            CommandPaletteView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $app.showConsole) {
            NavigationStack { ConsoleView() }
                .presentationDetents([.medium, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
        .alert(app.alert?.title ?? "", isPresented: Binding(get: { app.alert != nil }, set: { if !$0 { app.alert = nil } })) {
            Button("OK", role: .cancel) { app.alert = nil }
        } message: {
            Text(app.alert?.message ?? "")
        }
        .overlay(alignment: .top) {
            if let toast = app.toast {
                ToastView(message: toast)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay {
            if app.isLocked {
                LockView()
                    .transition(.opacity)
            }
        }
        .onChange(of: app.settings) { old, new in
            app.editor.applySettings()
            if old.errorOverlay != new.errorOverlay || old.consoleLogging != new.consoleLogging
                || old.cacheBehavior != new.cacheBehavior || old.previewZoom != new.previewZoom || old.consoleMaxEntries != new.consoleMaxEntries {
                app.preview.applySettings()
            }
            if old.autoRefresh != new.autoRefresh { app.preview.autoRefresh = new.autoRefresh }
        }
        .onChange(of: app.settings.accent) { _, _ in app.editor.applySettings() }
        .transaction { t in if app.settings.reduceAnimations { t.animation = nil } }
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThickMaterial).ignoresSafeArea()
            VStack(spacing: 18) {
                Image("LaunchLogo")
                    .resizable()
                    .frame(width: 84, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                Text("PocketCode is Locked").font(.title3.weight(.semibold))
                Button {
                    Task { await app.unlock() }
                } label: {
                    Label("Unlock with \(AppModel.biometryName())", systemImage: "lock.open")
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .task { await app.unlock() }
    }
}
