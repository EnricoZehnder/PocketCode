import Foundation
import Observation
import UIKit
import WebKit

struct CSSProperty: Identifiable, Hashable {
    var name: String
    var value: String
    var id: String { name }
}

struct InspectedElement: Identifiable, Equatable {
    let id = UUID()
    var tag: String
    var path: String
    var elementID: String
    var classes: [String]
    var html: String
    var styles: [CSSProperty]
    var box: CGRect

    static func == (a: InspectedElement, b: InspectedElement) -> Bool { a.id == b.id }
}

enum PreviewState: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
    case noEntry
}

/// Owns the preview WKWebView and everything around it: loading the project's entry point,
/// live reload, navigation, viewport simulation, console bridging and the element inspector.
@MainActor
@Observable
final class PreviewController: NSObject {
    let console: ConsoleStore
    private let settingsStore: SettingsStore
    @ObservationIgnored private let schemeHandler = PreviewSchemeHandler()
    @ObservationIgnored private(set) var webView: WKWebView!

    private(set) var state: PreviewState = .idle
    private(set) var projectID: UUID?
    private(set) var entryPath: String?
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var currentURL: URL?
    private(set) var pageTitle = ""
    private(set) var lastLoadDuration: TimeInterval?
    private(set) var reloadCount = 0
    private(set) var cssHotReloads = 0
    var autoRefresh: Bool
    var viewport: ViewportPreset
    var orientation: ViewportOrientation
    var customSize = CGSize(width: 1024, height: 768)
    var isInspecting = false { didSet { applyInspecting() } }
    var inspected: InspectedElement?
    /// Live viewport size reported by the page (CSS pixels).
    private(set) var reportedViewport: CGSize?

    @ObservationIgnored private var loadStart: Date?
    @ObservationIgnored private var pendingScroll: CGPoint?
    @ObservationIgnored private var reloadTask: Task<Void, Never>?
    @ObservationIgnored private var pendingChangedPaths = Set<String>()
    @ObservationIgnored private var bootstrapScript: WKUserScript?

    init(settingsStore: SettingsStore, console: ConsoleStore) {
        self.settingsStore = settingsStore
        self.console = console
        let s = settingsStore.settings
        autoRefresh = s.autoRefresh
        viewport = s.defaultViewport
        orientation = s.defaultOrientation
        super.init()
        makeWebView()
    }

    // MARK: Setup

    private func makeWebView() {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(schemeHandler, forURLScheme: PreviewRouter.scheme)
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.allowsContentJavaScript = settingsStore.settings.javaScriptEnabled
        let controller = WKUserContentController()
        controller.add(WeakScriptMessageHandler(self), name: "pocketcode")
        config.userContentController = controller
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.isOpaque = false
        web.backgroundColor = .systemBackground
        if #available(iOS 16.4, *) { web.isInspectable = true }
        webView = web
        installBootstrap()
        schemeHandler.onMissingResource = { [weak self] path in
            self?.console.add(.error, "Failed to load resource: \(path) (file not found in project)", origin: "preview")
        }
    }

    /// Re-installs the injected bridge script after settings changes.
    func installBootstrap() {
        let s = settingsStore.settings
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        let script = WKUserScript(source: PreviewScripts.bootstrap(errorOverlay: s.errorOverlay, captureConsole: s.consoleLogging),
                                  injectionTime: .atDocumentStart, forMainFrameOnly: false)
        controller.addUserScript(script)
        bootstrapScript = script
        schemeHandler.noStore = s.cacheBehavior == .alwaysFresh
        webView.pageZoom = s.previewZoom
        console.maxEntries = s.consoleMaxEntries
    }

    func applySettings() {
        installBootstrap()
    }

    // MARK: Loading

    /// Called by the eye button: loads the project's entry point.
    func open(project: ProjectMeta, root: URL, activeFile: String?) {
        schemeHandler.register(projectID: project.id, root: root)
        let entry = PreviewEntryResolver.entry(root: root, configured: project.entryFile, activeFile: activeFile)
        projectID = project.id
        entryPath = entry
        guard let entry else {
            state = .noEntry
            return
        }
        load(PreviewRouter.url(projectID: project.id, relativePath: entry, render: PreviewEntryResolver.needsRenderer(entry)))
    }

    /// Loads a specific file of the project (e.g. "Preview this file").
    func open(project: ProjectMeta, root: URL, file relativePath: String) {
        schemeHandler.register(projectID: project.id, root: root)
        projectID = project.id
        entryPath = relativePath
        load(PreviewRouter.url(projectID: project.id, relativePath: relativePath, render: PreviewEntryResolver.needsRenderer(relativePath)))
    }

    private func load(_ url: URL) {
        if !settingsStore.settings.consolePreserveOnReload { console.clear() }
        state = .loading
        loadStart = .now
        inspected = nil
        let policy: URLRequest.CachePolicy = settingsStore.settings.cacheBehavior == .alwaysFresh ? .reloadIgnoringLocalAndRemoteCacheData : .useProtocolCachePolicy
        webView.load(URLRequest(url: url, cachePolicy: policy))
    }

    func reload(preserveScroll: Bool? = nil) {
        guard currentURL != nil || entryPath != nil else { return }
        let keep = preserveScroll ?? settingsStore.settings.preserveScrollOnReload
        reloadCount += 1
        if !settingsStore.settings.consolePreserveOnReload { console.clear() }
        state = .loading
        loadStart = .now
        if keep {
            webView.evaluateJavaScript("[window.scrollX, window.scrollY]") { [weak self] result, _ in
                MainActor.assumeIsolated {
                    if let arr = result as? [NSNumber], arr.count == 2 {
                        self?.pendingScroll = CGPoint(x: arr[0].doubleValue, y: arr[1].doubleValue)
                    }
                    self?.performReload()
                }
            }
        } else {
            performReload()
        }
    }

    private func performReload() {
        if settingsStore.settings.cacheBehavior == .alwaysFresh { webView.reloadFromOrigin() } else { webView.reload() }
    }

    /// Called after a file in `projectID` was saved. Debounces rapid saves; CSS-only changes are
    /// hot-swapped without reloading the page so state (form input, scroll, JS variables) survives.
    func fileDidChange(projectID changed: UUID, relativePath: String) {
        guard autoRefresh, changed == projectID, state != .idle else { return }
        pendingChangedPaths.insert(relativePath)
        reloadTask?.cancel()
        let delay = settingsStore.settings.refreshDelay
        reloadTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            let paths = self.pendingChangedPaths
            self.pendingChangedPaths.removeAll()
            let onlyCSS = !paths.isEmpty && paths.allSatisfy { ["css"].contains(($0 as NSString).pathExtension.lowercased()) }
            if onlyCSS, self.settingsStore.settings.hotReloadCSS, self.state == .loaded {
                self.webView.evaluateJavaScript("window.__pocketcode ? window.__pocketcode.reloadCSS() : -1") { result, _ in
                    MainActor.assumeIsolated {
                        if let n = result as? Int, n >= 0 {
                            self.cssHotReloads += 1
                            self.console.add(.system, "Hot-reloaded \(n) stylesheet\(n == 1 ? "" : "s")", origin: "preview")
                        } else {
                            self.reload()
                        }
                    }
                }
            } else {
                self.reload()
            }
        }
    }

    func goBack() { webView.goBack() }
    func goForward() { webView.goForward() }

    /// Only http(s) pages can be opened in Safari; local project files live in the app sandbox.
    var externalURL: URL? {
        guard let url = currentURL, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    func snapshot() async -> UIImage? {
        let config = WKSnapshotConfiguration()
        return await withCheckedContinuation { continuation in
            webView.takeSnapshot(with: config) { image, _ in continuation.resume(returning: image) }
        }
    }

    func clearWebsiteData() async {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await store.removeData(ofTypes: types, modifiedSince: .distantPast)
        URLCache.shared.removeAllCachedResponses()
        console.add(.system, "Cleared website data (cache, cookies, local storage)", origin: "preview")
    }

    private func applyInspecting() {
        webView.evaluateJavaScript("window.__pocketcode && window.__pocketcode.setInspecting(\(isInspecting))", completionHandler: nil)
        if !isInspecting { inspected = nil }
    }

    /// The CSS size the web view should be laid out at for the current viewport (nil = fill).
    func viewportSize() -> CGSize? {
        var size: CGSize?
        switch viewport {
        case .fitScreen: size = nil
        case .custom: size = customSize
        default: size = viewport.size
        }
        guard var s = size else { return nil }
        let landscape = viewport.naturallyLandscape ? orientation == .portrait : orientation == .landscape
        if landscape { s = CGSize(width: s.height, height: s.width) }
        return s
    }

    var prefersDesktopContent: Bool { viewport.isDesktopClass || (viewport == .custom && customSize.width >= 1024) }

    fileprivate func updateNavigationState() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        currentURL = webView.url
        pageTitle = webView.title ?? ""
    }

    // MARK: Messages from the page

    fileprivate func handle(message body: Any) {
        guard let dict = body as? [String: Any], let type = dict["type"] as? String else { return }
        switch type {
        case "console":
            guard settingsStore.settings.consoleLogging else { return }
            let level = ConsoleLevel(rawValue: dict["level"] as? String ?? "log") ?? .log
            console.add(level, dict["message"] as? String ?? "", source: dict["source"] as? String, details: dict["details"] as? String, origin: "preview")
        case "clear":
            console.clear()
        case "inspect":
            let styles = (dict["styles"] as? [String: String] ?? [:]).sorted { $0.key < $1.key }.map { CSSProperty(name: $0.key, value: $0.value) }
            let box = dict["box"] as? [String: Double] ?? [:]
            inspected = InspectedElement(tag: dict["tag"] as? String ?? "", path: dict["path"] as? String ?? "",
                                         elementID: dict["id"] as? String ?? "", classes: dict["classes"] as? [String] ?? [],
                                         html: dict["html"] as? String ?? "", styles: styles,
                                         box: CGRect(x: box["x"] ?? 0, y: box["y"] ?? 0, width: box["width"] ?? 0, height: box["height"] ?? 0))
        case "ready":
            if isInspecting { applyInspecting() }
        default:
            break
        }
    }
}

// MARK: - WKNavigationDelegate / WKUIDelegate

extension PreviewController: @preconcurrency WKNavigationDelegate, @preconcurrency WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        preferences.allowsContentJavaScript = settingsStore.settings.javaScriptEnabled
        preferences.preferredContentMode = prefersDesktopContent ? .desktop : .mobile
        // Non-web links (mailto:, tel:, …) open in the system instead of the preview.
        if let url = navigationAction.request.url, let scheme = url.scheme?.lowercased(),
           !["pocketcode", "about", "data", "blob", "http", "https"].contains(scheme),
           navigationAction.navigationType == .linkActivated {
            await UIApplication.shared.open(url)
            return (.cancel, preferences)
        }
        return (.allow, preferences)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        state = .loading
        if loadStart == nil { loadStart = .now }
        updateNavigationState()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        state = .loaded
        if let start = loadStart { lastLoadDuration = Date.now.timeIntervalSince(start) }
        loadStart = nil
        updateNavigationState()
        if let scroll = pendingScroll {
            pendingScroll = nil
            webView.evaluateJavaScript("window.scrollTo(\(scroll.x), \(scroll.y))", completionHandler: nil)
        }
        webView.evaluateJavaScript("[window.innerWidth, window.innerHeight]") { [weak self] result, _ in
            MainActor.assumeIsolated {
                if let arr = result as? [NSNumber], arr.count == 2 {
                    self?.reportedViewport = CGSize(width: arr[0].doubleValue, height: arr[1].doubleValue)
                }
            }
        }
        if isInspecting { applyInspecting() }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleLoadError(error)
    }

    private func handleLoadError(_ error: Error) {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        // "Frame load interrupted" happens for downloads/unsupported content.
        state = .failed(ns.localizedDescription)
        loadStart = nil
        console.add(.error, "Preview failed to load: \(ns.localizedDescription)", origin: "preview")
        updateNavigationState()
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        console.add(.error, "The preview's web content process terminated (possibly out of memory). Reloading…", origin: "preview")
        webView.reload()
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        _ = await presentDialog(message: message, cancellable: false, textField: nil)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await presentDialog(message: message, cancellable: true, textField: nil) != nil
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo) async -> String? {
        await presentDialog(message: prompt, cancellable: true, textField: defaultText ?? "")
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        // target="_blank" links load in the same preview.
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }

    /// Shows a JS alert/confirm/prompt. Returns nil when cancelled, otherwise the entered text ("" without a field).
    private func presentDialog(message: String, cancellable: Bool, textField: String?) async -> String? {
        guard let presenter = topViewController() else { return cancellable ? nil : "" }
        return await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            let alert = UIAlertController(title: pageTitle.isEmpty ? nil : pageTitle, message: message, preferredStyle: .alert)
            if let textField { alert.addTextField { $0.text = textField } }
            if cancellable {
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in continuation.resume(returning: nil) })
            }
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
                continuation.resume(returning: alert?.textFields?.first?.text ?? "")
            })
            presenter.present(alert, animated: true)
        }
    }

    private func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.flatMap(\.windows).first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

/// Avoids the retain cycle WKUserContentController creates with its message handlers.
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: PreviewController?
    init(_ target: PreviewController) { self.target = target }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = message.body
        MainActor.assumeIsolated {
            target?.handle(message: body)
        }
    }
}
