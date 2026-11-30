import Foundation
import Observation
import UIKit
@preconcurrency import Runestone

/// Find & replace state for the active document.
@MainActor
@Observable
final class FindModel {
    var isVisible = false
    var showReplace = false
    var query = "" { didSet { if query != oldValue { needsSearch = true } } }
    var replacement = ""
    var caseSensitive = false { didSet { needsSearch = true } }
    var wholeWord = false { didSet { needsSearch = true } }
    var useRegex = false { didSet { needsSearch = true } }
    private(set) var matchCount = 0
    private(set) var currentIndex: Int?
    private(set) var regexError: String?
    @ObservationIgnored private var needsSearch = true
    @ObservationIgnored private weak var document: EditorDocument?
    @ObservationIgnored private var invalidateTask: Task<Void, Never>?

    private var searchQuery: SearchQuery {
        SearchQuery(text: query, matchMethod: useRegex ? .regularExpression : (wholeWord ? .fullWord : .contains), isCaseSensitive: caseSensitive)
    }

    func search(in doc: EditorDocument?, selectFirst: Bool = true) {
        document = doc
        needsSearch = false
        guard let doc, let textView = doc.textView, !query.isEmpty else {
            doc?.findRanges = []
            doc?.currentFindIndex = nil
            doc?.refreshHighlights()
            matchCount = 0
            currentIndex = nil
            regexError = nil
            return
        }
        if useRegex {
            do { _ = try NSRegularExpression(pattern: query) ; regexError = nil } catch { regexError = "Invalid regular expression"; matchCount = 0; return }
        }
        let results = textView.search(for: searchQuery)
        doc.findRanges = results.map(\.range)
        matchCount = results.count
        if results.isEmpty {
            currentIndex = nil
        } else {
            let cursor = textView.selectedRange.location
            currentIndex = selectFirst ? (results.firstIndex { $0.range.location >= cursor } ?? 0) : nil
        }
        doc.currentFindIndex = currentIndex
        doc.refreshHighlights()
        if let currentIndex { reveal(doc.findRanges[currentIndex], in: textView) }
    }

    func invalidate(for doc: EditorDocument) {
        guard isVisible, doc === document else { return }
        invalidateTask?.cancel()
        invalidateTask = Task { [weak self, weak doc] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self, let doc else { return }
            self.search(in: doc, selectFirst: false)
        }
    }

    func next(in doc: EditorDocument?) { step(doc, by: 1) }
    func previous(in doc: EditorDocument?) { step(doc, by: -1) }

    private func step(_ doc: EditorDocument?, by delta: Int) {
        if needsSearch || doc !== document { search(in: doc) ; if delta > 0 { return } }
        guard let doc, let textView = doc.textView, matchCount > 0 else { return }
        let base = currentIndex ?? (delta > 0 ? -1 : 0)
        let index = (base + delta + matchCount) % matchCount
        currentIndex = index
        doc.currentFindIndex = index
        doc.refreshHighlights()
        reveal(doc.findRanges[index], in: textView)
    }

    private func reveal(_ range: NSRange, in textView: TextView) {
        textView.selectedRange = range
        textView.scrollRangeToVisible(range)
    }

    func replaceCurrent(in doc: EditorDocument?) {
        guard let doc, let textView = doc.textView, let currentIndex, currentIndex < doc.findRanges.count else { return }
        let range = doc.findRanges[currentIndex]
        let replacementText: String
        if useRegex {
            let results = textView.search(for: SearchQuery(text: query, matchMethod: .regularExpression, isCaseSensitive: caseSensitive, range: range), replacingMatchesWith: replacement)
            replacementText = results.first?.replacementText ?? replacement
        } else {
            replacementText = replacement
        }
        textView.replace(range, withText: replacementText)
        search(in: doc, selectFirst: true)
    }

    func replaceAll(in doc: EditorDocument?) -> Int {
        guard let doc, let textView = doc.textView, !query.isEmpty else { return 0 }
        let results = textView.search(for: searchQuery, replacingMatchesWith: replacement)
        guard !results.isEmpty else { return 0 }
        let set = BatchReplaceSet(replacements: results.map { BatchReplaceSet.Replacement(range: $0.range, text: $0.replacementText) })
        textView.replaceText(in: set)
        search(in: doc, selectFirst: false)
        return results.count
    }

    func close(_ doc: EditorDocument?) {
        isVisible = false
        doc?.findRanges = []
        doc?.currentFindIndex = nil
        doc?.refreshHighlights()
        matchCount = 0
        currentIndex = nil
    }
}

/// Manages open documents (tabs), saving, formatting and running code.
@MainActor
@Observable
final class EditorModel {
    private(set) var documents: [EditorDocument] = []
    private(set) var activeID: UUID?
    let find = FindModel()
    var formatMessage: String?
    private(set) var lastRunOutput: Date?

    @ObservationIgnored private let settingsStore: SettingsStore
    @ObservationIgnored private let projectStore: ProjectStore
    @ObservationIgnored weak var app: AppModel?
    @ObservationIgnored private var autosaveTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var cachedConfig: EditorConfig?
    @ObservationIgnored private var memoryObserver: NSObjectProtocol?

    var settings: AppSettings { settingsStore.settings }

    init(settingsStore: SettingsStore, projectStore: ProjectStore) {
        self.settingsStore = settingsStore
        self.projectStore = projectStore
        memoryObserver = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleMemoryWarning() }
        }
    }

    var activeDocument: EditorDocument? { documents.first { $0.id == activeID } }

    func documents(in projectID: UUID) -> [EditorDocument] { documents.filter { $0.projectID == projectID } }

    // MARK: Configuration

    func config(accent: UIColor) -> EditorConfig {
        let s = settings
        let themeID: EditorThemeID = s.oledBlack && s.editorTheme.isDark ? .oled : s.editorTheme
        if let cached = cachedConfig, cached.settings == s, cached.themeID == themeID, cached.accent == accent { return cached }
        let theme: CodeTheme
        if let cached = cachedConfig, cached.themeKey == "\(themeID.rawValue)-\(s.fontFamily.rawValue)-\(s.fontSize)" {
            theme = cached.theme
        } else {
            theme = CodeTheme(id: themeID, family: s.fontFamily, size: CGFloat(s.fontSize))
        }
        let config = EditorConfig(settings: s, themeID: themeID, accent: accent, theme: theme)
        cachedConfig = config
        return config
    }

    var currentConfig: EditorConfig { config(accent: app?.accentUIColor ?? .systemBlue) }

    func applySettings() {
        let config = currentConfig
        for doc in documents { doc.apply(config: config) }
    }

    // MARK: Tabs

    @discardableResult
    func open(url: URL, project: ProjectMeta, root: URL) -> EditorDocument {
        let standardized = url.standardizedFileURL
        if let existing = documents.first(where: { $0.url.standardizedFileURL == standardized }) {
            activate(existing)
            return existing
        }
        let doc = EditorDocument(projectID: project.id, url: standardized, relativePath: FileService.relativePath(of: standardized, in: root))
        doc.owner = self
        documents.append(doc)
        activeID = doc.id
        Task { await doc.load(config: currentConfig) }
        return doc
    }

    func activate(_ doc: EditorDocument) {
        guard activeID != doc.id else { return }
        activeID = doc.id
        if !doc.isLoaded && doc.loadError == nil {
            Task { await doc.load(config: currentConfig) }
        } else {
            Task { await doc.reloadFromDiskIfChanged(config: currentConfig) }
        }
        if find.isVisible { find.search(in: doc, selectFirst: false) }
    }

    func close(_ doc: EditorDocument) async {
        if doc.isDirty { await save(doc) }
        autosaveTasks[doc.id]?.cancel()
        autosaveTasks[doc.id] = nil
        if find.isVisible { find.close(doc) }
        let index = documents.firstIndex { $0.id == doc.id }
        doc.unload()
        documents.removeAll { $0.id == doc.id }
        if activeID == doc.id {
            if let index, !documents.isEmpty {
                activeID = documents[min(index, documents.count - 1)].id
                if let a = activeDocument, !a.isLoaded { await a.load(config: currentConfig) }
            } else {
                activeID = nil
            }
        }
    }

    func closeAll(in projectID: UUID? = nil) async {
        for doc in documents where projectID == nil || doc.projectID == projectID {
            await close(doc)
        }
    }

    func closeOthers(_ keep: EditorDocument) async {
        for doc in documents where doc.id != keep.id && doc.projectID == keep.projectID { await close(doc) }
    }

    /// Called by the file explorer when files move, are renamed or deleted.
    func fileWasMoved(from old: URL, to new: URL, root: URL) {
        let oldPath = old.standardizedFileURL.path
        for doc in documents {
            let p = doc.url.standardizedFileURL.path
            if p == oldPath || p.hasPrefix(oldPath + "/") {
                let suffix = String(p.dropFirst(oldPath.count))
                let moved = URL(fileURLWithPath: new.standardizedFileURL.path + suffix)
                doc.didMove(to: moved, relativePath: FileService.relativePath(of: moved, in: root))
            }
        }
    }

    func fileWasDeleted(_ url: URL) {
        let path = url.standardizedFileURL.path
        for doc in documents where doc.url.path == path || doc.url.path.hasPrefix(path + "/") {
            doc.isDirty = false
            doc.unload()
            documents.removeAll { $0.id == doc.id }
            if activeID == doc.id { activeID = documents.last?.id }
        }
    }

    // MARK: Saving

    func documentDidChange(_ doc: EditorDocument) {
        guard settings.autoSave else { return }
        autosaveTasks[doc.id]?.cancel()
        let delay = settings.autoSaveDelay
        autosaveTasks[doc.id] = Task { [weak self, weak doc] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, let doc, doc.isDirty else { return }
            await self.save(doc, isAutosave: true)
        }
    }

    @discardableResult
    func save(_ doc: EditorDocument, isAutosave: Bool = false) async -> Bool {
        guard doc.isLoaded, !doc.isSaving else { return false }
        doc.isSaving = true
        defer { doc.isSaving = false }
        if settings.formatOnSave, !isAutosave, JSToolbox.prettierParser(for: doc.name) != nil {
            await format(doc, showErrors: false)
        }
        let text = doc.text
        let url = doc.url
        let encoding = doc.encoding
        let bom = doc.hasBOM
        do {
            try await IO.run { try TextFileCodec.write(text, to: url, encoding: encoding, bom: bom) }
            doc.diskModificationDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            doc.lastSaveError = nil
            // Only clear the flag if nothing changed while we were writing.
            if doc.text == text { doc.isDirty = false }
            projectStore.touch(doc.projectID)
            app?.preview.fileDidChange(projectID: doc.projectID, relativePath: doc.relativePath)
            doc.refreshIdentifiers(text: text)
            DebugLog.shared.log("Saved \(doc.relativePath) (\(text.utf8.count) bytes)")
            return true
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            doc.lastSaveError = message
            app?.presentError(title: "Save Failed", message: message)
            return false
        }
    }

    func saveAll() async {
        for doc in documents where doc.isDirty { await save(doc) }
    }

    func changeEncoding(_ doc: EditorDocument, to encoding: String.Encoding) async {
        doc.encoding = encoding
        doc.hasBOM = false
        doc.isDirty = true
        await save(doc)
    }

    func reopen(_ doc: EditorDocument, with encoding: String.Encoding) async {
        if doc.isDirty {
            app?.presentError(title: "Unsaved Changes", message: "Save or discard your changes before reopening the file with a different encoding.")
            return
        }
        doc.unload()
        await doc.load(config: currentConfig, forcedEncoding: encoding)
    }

    // MARK: Formatting

    /// Formats the selection when there is one, otherwise the whole document, using Prettier.
    func format(_ doc: EditorDocument, showErrors: Bool = true) async {
        guard let textView = doc.textView else { return }
        let selection = textView.selectedRange
        let s = settings
        do {
            if selection.length > 0, let fragment = textView.text(in: selection) {
                let lineStart = selection.location - (textView.textLocation(at: selection.location)?.column ?? 0)
                let firstLine = textView.text(in: NSRange(location: lineStart, length: selection.location - lineStart)) ?? ""
                let indent = TextEditing.leadingWhitespace(firstLine)
                var formatted = try await JSToolbox.shared.format(fragment, fileName: doc.name, tabWidth: s.tabSize, useTabs: !s.useSpaces)
                if formatted.hasSuffix("\n"), !fragment.hasSuffix("\n") { formatted.removeLast() }
                formatted = TextEditing.reindent(formatted, to: indent)
                if formatted != fragment {
                    textView.replace(selection, withText: formatted)
                    textView.selectedRange = NSRange(location: selection.location, length: (formatted as NSString).length)
                }
                formatMessage = "Formatted selection"
            } else {
                let original = doc.text
                let formatted = try await JSToolbox.shared.format(original, fileName: doc.name, tabWidth: s.tabSize, useTabs: !s.useSpaces)
                if formatted != original { doc.replaceAll(with: formatted) }
                formatMessage = formatted == original ? "Already formatted" : "Formatted with Prettier"
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            if showErrors {
                app?.presentError(title: "Format Failed", message: message)
            }
            formatMessage = nil
        }
    }

    /// Re-indents the document with the configured tab style (available for every language).
    func normalizeIndentation(_ doc: EditorDocument) {
        let original = doc.text
        let normalized = TextEditing.normalizeIndentation(original, tabSize: settings.tabSize, useSpaces: settings.useSpaces)
        if normalized != original { doc.replaceAll(with: normalized) }
        formatMessage = normalized == original ? "Indentation already consistent" : "Indentation normalised"
    }

    // MARK: Running

    func run(_ doc: EditorDocument, console: ConsoleStore) async {
        guard doc.language == .javascript || doc.language == .typescript else { return }
        var source = doc.text
        if doc.language == .typescript {
            do {
                source = try await JSToolbox.shared.transpileTypeScript(source, fileName: doc.name)
            } catch {
                console.add(.error, (error as? LocalizedError)?.errorDescription ?? "\(error)", origin: "runner")
                return
            }
        }
        console.add(.system, "▶︎ Running \(doc.relativePath) with JavaScriptCore", origin: "runner")
        let result = await JSRunner.run(source, fileName: doc.name)
        for message in result.messages {
            console.add(message.level, message.text, source: message.source, origin: "runner")
        }
        if let error = result.error {
            console.add(.error, error.message, source: error.line.map { "\(doc.relativePath):\($0)" }, details: error.stack, origin: "runner")
        }
        console.add(.system, String(format: "■ Finished in %.1f ms", result.duration * 1000), origin: "runner")
        lastRunOutput = .now
    }

    // MARK: Memory

    private func handleMemoryWarning() {
        DebugLog.shared.log("Memory warning: unloading inactive editor tabs", level: .warning)
        for doc in documents where doc.id != activeID && doc.isLoaded {
            if doc.isDirty {
                Task {
                    if await self.save(doc) { doc.unload() }
                }
            } else {
                doc.unload()
            }
        }
    }
}
