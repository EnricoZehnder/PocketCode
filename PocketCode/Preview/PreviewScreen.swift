import SwiftUI
import WebKit

/// Lays the shared WKWebView out at a simulated viewport size, scaled to fit the available space.
/// Whichever host is currently in a window adopts the web view (preview tab or split pane).
final class ViewportContainerView: UIView {
    var webView: WKWebView?
    var viewportSize: CGSize? { didSet { setNeedsLayout() } }
    var onScale: ((CGFloat) -> Void)?
    private var lastScale: CGFloat = 1

    override func didMoveToWindow() {
        super.didMoveToWindow()
        adoptIfNeeded()
    }

    func adoptIfNeeded() {
        guard window != nil, let webView, webView.superview !== self else { return }
        webView.removeFromSuperview()
        webView.transform = .identity
        addSubview(webView)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let webView, webView.superview === self else { return }
        let available = bounds.size
        guard available.width > 0, available.height > 0 else { return }
        if let size = viewportSize, size.width > 0, size.height > 0 {
            let scale = min(1, min(available.width / size.width, available.height / size.height))
            webView.transform = .identity
            webView.bounds = CGRect(origin: .zero, size: size)
            webView.center = CGPoint(x: bounds.midX, y: bounds.midY)
            webView.transform = CGAffineTransform(scaleX: scale, y: scale)
            webView.layer.cornerRadius = 10 / max(scale, 0.01)
            webView.layer.masksToBounds = true
            report(scale)
        } else {
            webView.transform = .identity
            webView.layer.cornerRadius = 0
            webView.frame = bounds
            report(1)
        }
    }

    private func report(_ scale: CGFloat) {
        guard abs(scale - lastScale) > 0.001 else { return }
        lastScale = scale
        let callback = onScale
        Task { @MainActor in callback?(scale) }
    }
}

struct ViewportHost: UIViewRepresentable {
    let preview: PreviewController
    let size: CGSize?
    @Binding var scale: CGFloat

    func makeUIView(context: Context) -> ViewportContainerView {
        let view = ViewportContainerView()
        view.backgroundColor = .clear
        view.clipsToBounds = true
        view.webView = preview.webView
        view.onScale = { scale = $0 }
        return view
    }

    func updateUIView(_ view: ViewportContainerView, context: Context) {
        view.webView = preview.webView
        view.viewportSize = size
        view.adoptIfNeeded()
    }
}

struct PreviewScreen: View {
    @Environment(AppModel.self) private var app
    @State private var share: ShareItem?
    @State private var showCustomSize = false
    @State private var scale: CGFloat = 1

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                PreviewToolbar(share: $share, showCustomSize: $showCustomSize)
                previewContent
            }
            .screenBackground()
            .navigationTitle(app.preview.pageTitle.isEmpty ? "Preview" : app.preview.pageTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { app.showPreview() } label: { Image(systemName: "eye") }
                        .accessibilityLabel("Reload project preview")
                        .disabled(app.currentProject == nil)
                }
                ToolbarItem(placement: .topBarLeading) {
                    if app.currentProject != nil {
                        Button { app.selectedTab = .editor } label: { Label("Editor", systemImage: "chevron.left.forwardslash.chevron.right") }
                    }
                }
            }
            .sheet(item: $share) { ShareSheet(items: $0.items) }
            .sheet(isPresented: $showCustomSize) { CustomViewportSheet().presentationDetents([.height(300)]) }
            .sheet(item: Binding(get: { app.preview.inspected }, set: { app.preview.inspected = $0 })) { element in
                NavigationStack { InspectorView(element: element) }
                    .presentationDetents([.medium, .large])
                    .presentationBackgroundInteraction(.enabled(upThrough: .medium))
            }
        }
    }

    @ViewBuilder
    private var previewContent: some View {
        let preview = app.preview
        ZStack {
            switch preview.state {
            case .idle:
                EmptyStateView(symbol: "eye", title: "Nothing to Preview",
                               message: app.currentProject == nil ? "Open a project, then tap the eye button." : "Tap the eye to render \(app.currentProject?.name ?? "the project").",
                               actionTitle: app.currentProject == nil ? "Browse Projects" : "Preview Project") {
                    if app.currentProject == nil { app.selectedTab = .projects } else { app.showPreview() }
                }
            case .noEntry:
                EmptyStateView(symbol: "doc.questionmark", title: "No HTML Entry Point",
                               message: "This project has no index.html or other previewable file. Create one to see a live preview.",
                               actionTitle: "Create index.html") { createIndex() }
            default:
                PreviewSurface(scale: $scale)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func createIndex() {
        guard let project = app.currentProject else { return }
        let root = app.projectRoot(project)
        let html = TemplateFactory.websiteHTML(project.name).replacingOccurrences(of: "<link rel=\"stylesheet\" href=\"style.css\">", with: "")
            .replacingOccurrences(of: "<script src=\"script.js\"></script>", with: "")
            .replacingOccurrences(of: "<img src=\"assets/logo.svg\" alt=\"Logo\" class=\"logo\" width=\"72\" height=\"72\">", with: "")
        Task {
            do {
                let url = try await IO.run { try FileService.createFile(named: "index.html", in: root, contents: html) }
                app.openFile(url)
                app.showPreview()
            } catch {
                app.present(error, title: "Couldn't Create index.html")
            }
        }
    }
}

/// The web view plus loading/error overlays and the viewport size label.
struct PreviewSurface: View {
    @Environment(AppModel.self) private var app
    @Binding var scale: CGFloat

    var body: some View {
        let preview = app.preview
        let size = preview.viewportSize()
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                ViewportHost(preview: preview, size: size, scale: $scale)
                    .padding(size == nil ? 0 : 8)
                if case .loading = preview.state {
                    ProgressView().padding(10).background(.regularMaterial, in: Circle()).padding(.top, 12)
                }
                if case .failed(let message) = preview.state {
                    VStack(spacing: 8) {
                        Label("Preview failed to load", systemImage: "exclamationmark.triangle.fill").font(.headline)
                        Text(message).font(.caption).multilineTextAlignment(.center)
                        Button("Retry") { preview.reload() }.buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .padding()
                }
            }
            if app.settings.showViewportSize {
                HStack(spacing: 10) {
                    Image(systemName: preview.viewport.symbol)
                    if let size {
                        Text("\(Int(size.width)) × \(Int(size.height))")
                        Text("\(Int((scale * 100).rounded()))%")
                    } else if let reported = preview.reportedViewport {
                        Text("\(Int(reported.width)) × \(Int(reported.height))")
                    }
                    if let d = preview.lastLoadDuration { Text(String(format: "%.0f ms", d * 1000)) }
                    Spacer()
                    if preview.autoRefresh { Label("Live", systemImage: "dot.radiowaves.left.and.right").foregroundStyle(.green) }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(.bar)
            }
        }
    }
}

struct PreviewToolbar: View {
    @Environment(AppModel.self) private var app
    @Binding var share: ShareItem?
    @Binding var showCustomSize: Bool

    var body: some View {
        @Bindable var preview = app.preview
        HStack(spacing: 18) {
            Button { preview.goBack() } label: { Image(systemName: "chevron.backward") }
                .disabled(!preview.canGoBack).accessibilityLabel("Back")
            Button { preview.goForward() } label: { Image(systemName: "chevron.forward") }
                .disabled(!preview.canGoForward).accessibilityLabel("Forward")
            Button { preview.reload() } label: { Image(systemName: "arrow.clockwise") }
                .disabled(preview.state == .idle).accessibilityLabel("Refresh")
            Toggle(isOn: $preview.autoRefresh) { Image(systemName: "bolt.horizontal.circle") }
                .toggleStyle(.button)
                .accessibilityLabel("Automatic Refresh")
            Spacer()
            Menu {
                Picker("Viewport", selection: $preview.viewport) {
                    ForEach(ViewportPreset.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
                Picker("Orientation", selection: $preview.orientation) {
                    ForEach(ViewportOrientation.allCases) { Text($0.label).tag($0) }
                }
                Button { showCustomSize = true } label: { Label("Custom Size…", systemImage: "slider.horizontal.3") }
            } label: {
                Image(systemName: preview.viewport.symbol)
            }
            .accessibilityLabel("Viewport")
            Toggle(isOn: $preview.isInspecting) { Image(systemName: "scope") }
                .toggleStyle(.button)
                .disabled(preview.state != .loaded)
                .accessibilityLabel("Inspect Element")
            Button { app.showConsole = true; app.console.markSeen() } label: {
                Image(systemName: "terminal")
                    .overlay(alignment: .topTrailing) {
                        if app.console.unseenErrors > 0 {
                            Text("\(min(99, app.console.unseenErrors))")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(3)
                                .background(Color.red, in: Circle())
                                .offset(x: 8, y: -8)
                        }
                    }
            }
            .accessibilityLabel("Console")
            Menu {
                Button { screenshot() } label: { Label("Screenshot", systemImage: "camera") }
                    .disabled(preview.state != .loaded)
                if let url = preview.externalURL {
                    Button { UIApplication.shared.open(url) } label: { Label("Open in Safari", systemImage: "safari") }
                    Button { UIPasteboard.general.url = url; app.showToast("URL copied") } label: { Label("Copy URL", systemImage: "link") }
                } else {
                    Button {} label: { Label("Open in Safari (local files stay in the app)", systemImage: "safari") }.disabled(true)
                }
                if let project = app.currentProject {
                    Menu {
                        let root = app.projectRoot(project)
                        let candidates = FileService.allFiles(in: root, showHidden: false, limit: 2000)
                            .map(\.relativePath)
                            .filter { PreviewEntryResolver.previewableExtensions.contains(($0 as NSString).pathExtension.lowercased()) }
                            .sorted()
                        ForEach(candidates.prefix(60), id: \.self) { path in
                            Button {
                                app.projects.setEntryFile(project, relativePath: path)
                                app.showPreview()
                            } label: {
                                if path == preview.entryPath { Label(path, systemImage: "checkmark") } else { Text(path) }
                            }
                        }
                        Divider()
                        Button("Automatic") { app.projects.setEntryFile(project, relativePath: nil); app.showPreview() }
                    } label: { Label("Entry File: \(preview.entryPath ?? "Automatic")", systemImage: "star") }
                }
                Divider()
                Button(role: .destructive) { Task { await preview.clearWebsiteData() ; app.showToast("Website data cleared") } } label: {
                    Label("Clear Website Data", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("More Preview Options")
        }
        .font(.body)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func screenshot() {
        Task {
            if let image = await app.preview.snapshot() {
                share = ShareItem(items: [image])
            } else {
                app.presentError(title: "Screenshot Failed", message: "The preview couldn't be captured.")
            }
        }
    }
}

struct CustomViewportSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var width = 1024.0
    @State private var height = 768.0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Width") {
                        TextField("Width", value: $width, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Height") {
                        TextField("Height", value: $height, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                } footer: {
                    Text("CSS pixels, 200–4000. The page is scaled down to fit the screen.")
                }
            }
            .navigationTitle("Custom Viewport")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        app.preview.customSize = CGSize(width: min(4000, max(200, width)), height: min(4000, max(200, height)))
                        app.preview.viewport = .custom
                        app.preview.orientation = .portrait
                        dismiss()
                    }
                }
            }
            .onAppear {
                width = app.preview.customSize.width
                height = app.preview.customSize.height
            }
        }
    }
}

/// Compact preview shown below/next to the editor in split mode.
struct SplitPreviewPane: View {
    @Environment(AppModel.self) private var app
    @State private var scale: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "eye").foregroundStyle(app.accentColor)
                Text(app.preview.entryPath ?? "Preview").font(.caption.monospaced()).lineLimit(1)
                Spacer()
                Button { app.preview.reload() } label: { Image(systemName: "arrow.clockwise") }
                Button { app.showConsole = true } label: { Image(systemName: "terminal") }
                Button { app.selectedTab = .preview } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .accessibilityLabel("Fullscreen Preview")
                Button { withAnimation(app.animation) { app.showSplitPreview = false } } label: { Image(systemName: "xmark") }
                    .accessibilityLabel("Close Split Preview")
            }
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
            if app.preview.state == .noEntry {
                Text("No HTML entry point in this project.").font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ViewportHost(preview: app.preview, size: app.preview.viewportSize(), scale: $scale)
            }
        }
        .background(Color(uiColor: .systemBackground))
    }
}
