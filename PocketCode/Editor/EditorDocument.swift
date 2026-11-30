import Foundation
import Observation
import UIKit
@preconcurrency import Runestone

/// Holds a non-Sendable value while it crosses to/from a background task (used for Runestone's
/// `TextViewState`, which is safe to build off the main thread and then hand to the text view).
final class UncheckedBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

/// An open file in the editor. Owns its Runestone `TextView`, so every tab keeps its own undo
/// history, selection and scroll position, and the view isn't rebuilt on every keystroke.
@MainActor
@Observable
final class EditorDocument: Identifiable {
    let id = UUID()
    let projectID: UUID
    private(set) var url: URL
    private(set) var relativePath: String
    private(set) var language: CodeLanguage

    var encoding: String.Encoding = .utf8
    var hasBOM = false
    var lineEnding: LineEndingStyle = .lf
    var isDirty = false
    var isLoading = true
    var loadError: String?
    var syntaxIssue: SyntaxIssue?
    var cursorLine = 1
    var cursorColumn = 1
    var selectionLength = 0
    var suggestions: [String] = []
    var canUndo = false
    var canRedo = false
    var isSaving = false
    var lastSaveError: String?

    @ObservationIgnored weak var owner: EditorModel?
    @ObservationIgnored private(set) var textView: TextView?
    @ObservationIgnored private(set) var toolbar: KeyboardToolbar?
    @ObservationIgnored var diskModificationDate: Date?
    @ObservationIgnored var identifiers = Set<String>()
    @ObservationIgnored var findRanges: [NSRange] = []
    @ObservationIgnored var currentFindIndex: Int?
    @ObservationIgnored private var bracketRanges: [NSRange] = []
    @ObservationIgnored private var syntaxTask: Task<Void, Never>?
    @ObservationIgnored private var identifierTask: Task<Void, Never>?
    @ObservationIgnored private var appliedConfig: EditorConfig?
    /// Guards against re-entrant delegate calls while we apply our own edits.
    @ObservationIgnored private var isApplyingEdit = false

    var name: String { url.lastPathComponent }
    var isLoaded: Bool { textView != nil }

    init(projectID: UUID, url: URL, relativePath: String) {
        self.projectID = projectID
        self.url = url
        self.relativePath = relativePath
        self.language = CodeLanguage.detect(fileName: url.lastPathComponent)
    }

    func didMove(to newURL: URL, relativePath: String) {
        url = newURL
        self.relativePath = relativePath
        let newLanguage = CodeLanguage.detect(fileName: newURL.lastPathComponent)
        if newLanguage != language {
            language = newLanguage
            if let textView { applyLanguage(to: textView, text: nil) }
        }
    }

    // MARK: Loading

    /// Reads the file from disk and builds the syntax tree off the main thread.
    func load(config: EditorConfig, forcedEncoding: String.Encoding? = nil) async {
        isLoading = true
        loadError = nil
        let url = url
        let fallback = config.defaultEncoding
        do {
            let decoded: DecodedText = try await IO.run {
                if let forcedEncoding {
                    let data = try Data(contentsOf: url)
                    guard let s = String(data: data, encoding: forcedEncoding) else { throw FileError.undecodable(url.lastPathComponent) }
                    return DecodedText(text: s, encoding: forcedEncoding, hasBOM: false, lineEnding: LineEndingStyle.detect(in: s))
                }
                return try TextFileCodec.read(url: url, fallback: fallback)
            }
            encoding = decoded.encoding
            hasBOM = decoded.hasBOM
            lineEnding = decoded.lineEnding
            diskModificationDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            let theme = config.theme
            let tsLanguage = LanguageSupport.shared.language(for: language, fileName: url.lastPathComponent)
            let themeBox = UncheckedBox(theme)
            let languageBox = UncheckedBox(tsLanguage)
            let text = decoded.text
            let stateBox = await Task.detached(priority: .userInitiated) { () -> UncheckedBox<TextViewState> in
                if let lang = languageBox.value {
                    return UncheckedBox(TextViewState(text: text, theme: themeBox.value, language: lang, languageProvider: LanguageSupport.shared))
                }
                return UncheckedBox(TextViewState(text: text, theme: themeBox.value))
            }.value
            let view = makeTextView(config: config)
            view.setState(stateBox.value)
            textView = view
            isDirty = false
            isLoading = false
            updateUndoState()
            refreshIdentifiers(text: text)
            scheduleSyntaxCheck(text: text, immediate: true)
        } catch {
            isLoading = false
            loadError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// Frees the text view (e.g. on memory warnings). The caller must save dirty documents first.
    func unload() {
        textView?.editorDelegate = nil
        textView?.removeFromSuperview()
        textView = nil
        toolbar = nil
        appliedConfig = nil
    }

    private func makeTextView(config: EditorConfig) -> TextView {
        let view = TextView()
        view.editorDelegate = self
        view.alwaysBounceVertical = true
        view.contentInsetAdjustmentBehavior = .always
        view.keyboardDismissMode = .interactive
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.characterPairTrailingComponentDeletionMode = .immediatelyFollowingLeadingComponent
        view.gutterLeadingPadding = 10
        view.gutterTrailingPadding = 8
        view.textContainerInset = UIEdgeInsets(top: 10, left: 4, bottom: 10, right: 10)
        view.verticalOverscrollFactor = 0.4
        view.isFindInteractionEnabled = false
        let bar = KeyboardToolbar()
        bar.onKey = { [weak self] key in self?.handleToolbarKey(key) }
        bar.onSuggestion = { [weak self] word in self?.acceptSuggestion(word) }
        bar.onDismiss = { [weak view] in _ = view?.resignFirstResponder() }
        toolbar = bar
        apply(config: config, to: view)
        return view
    }

    func apply(config: EditorConfig) {
        guard let textView else { return }
        apply(config: config, to: textView)
    }

    private func apply(config: EditorConfig, to view: TextView) {
        guard appliedConfig != config else { return }
        let previous = appliedConfig
        appliedConfig = config
        let s = config.settings
        view.backgroundColor = UIColor(hex: config.themeID.palette.background)
        if previous?.themeKey != config.themeKey { view.theme = config.theme }
        view.showLineNumbers = s.showLineNumbers
        view.lineSelectionDisplayType = s.highlightCurrentLine ? .line : .disabled
        view.isLineWrappingEnabled = s.wordWrap
        view.indentStrategy = s.useSpaces ? .space(length: s.tabSize) : .tab(length: s.tabSize)
        view.lineHeightMultiplier = CGFloat(s.lineHeight)
        view.showTabs = s.showInvisibles
        view.showSpaces = s.showInvisibles
        view.showLineBreaks = s.showInvisibles
        view.showPageGuide = s.showPageGuide
        view.pageGuideColumn = s.pageGuideColumn
        view.isCodeFoldingEnabled = s.codeFolding
        view.isCodeFoldingHapticFeedbackEnabled = s.hapticFeedback
        var pairs: [CharacterPair] = []
        if s.autoCloseBrackets { pairs += [EditorCharacterPair("(", ")"), EditorCharacterPair("[", "]"), EditorCharacterPair("{", "}")] }
        if s.autoCloseQuotes { pairs += [EditorCharacterPair("\"", "\""), EditorCharacterPair("'", "'"), EditorCharacterPair("`", "`")] }
        view.characterPairs = pairs
        view.autocorrectionType = s.autoCorrection ? .yes : .no
        view.spellCheckingType = s.autoCorrection ? .yes : .no
        view.autocapitalizationType = s.autoCapitalization ? .sentences : .none
        view.keyboardAppearance = config.themeID.isDark ? .dark : .light
        view.insertionPointColor = config.accent
        view.selectionBarColor = config.accent
        view.selectionHighlightColor = config.accent.withAlphaComponent(0.3)
        toolbar?.configure(keys: s.toolbarKeys, haptics: s.hapticFeedback, dark: config.themeID.isDark, accent: config.accent)
        view.inputAccessoryView = s.showToolbar ? toolbar : nil
        if !s.autocomplete { suggestions = []; toolbar?.setSuggestions([]) }
        if !s.syntaxCheck { syntaxIssue = nil }
        if previous != nil { view.reloadInputViews() }
        refreshHighlights()
    }

    private func applyLanguage(to view: TextView, text: String?) {
        if let lang = LanguageSupport.shared.language(for: language, fileName: url.lastPathComponent) {
            view.setLanguageMode(TreeSitterLanguageMode(language: lang, languageProvider: LanguageSupport.shared))
        } else {
            view.setLanguageMode(PlainTextLanguageMode())
        }
    }

    // MARK: Text access

    /// The current text. Reading it copies the buffer, so it's only done when saving/formatting.
    var text: String { textView?.text ?? "" }

    func replaceAll(with newText: String) {
        guard let textView else { return }
        let length = (textView.text as NSString).length
        let selection = textView.selectedRange
        textView.replace(NSRange(location: 0, length: length), withText: newText)
        let newLength = (newText as NSString).length
        textView.selectedRange = NSRange(location: min(selection.location, newLength), length: 0)
    }

    func reloadFromDiskIfChanged(config: EditorConfig) async {
        guard !isDirty, textView != nil else { return }
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        guard let date, let known = diskModificationDate, date > known.addingTimeInterval(0.5) else { return }
        let selection = textView?.selectedRange
        unload()
        await load(config: config)
        if let selection, let textView {
            let len = (textView.text as NSString).length
            textView.selectedRange = NSRange(location: min(selection.location, len), length: 0)
        }
    }

    // MARK: Editing helpers

    private func linePrefix(at location: Int) -> String {
        guard let textView, let loc = textView.textLocation(at: location) else { return "" }
        let start = location - loc.column
        return textView.text(in: NSRange(location: max(0, start), length: loc.column)) ?? ""
    }

    private func following(at location: Int, count: Int) -> String {
        guard let textView else { return "" }
        var result = ""
        // Read up to `count` characters but stop at the end of the line.
        if let chunk = textView.text(in: NSRange(location: location, length: count)) {
            result = chunk
        } else {
            var n = count
            while n > 0, result.isEmpty {
                n -= 1
                if let c = textView.text(in: NSRange(location: location, length: n)) { result = c }
            }
        }
        if let nl = result.firstIndex(where: { $0 == "\n" || $0 == "\r" }) { result = String(result[..<nl]) }
        return result
    }

    func insertAtCursor(_ string: String) {
        textView?.insertText(string)
    }

    func handleToolbarKey(_ key: String) {
        guard let textView, let owner else { return }
        switch key {
        case "⇥":
            if textView.selectedRange.length > 0 { textView.shiftRight() } else { textView.insertText(owner.settings.indentUnit) }
        case "←": move(.left)
        case "→": move(.right)
        case "↑": move(.up)
        case "↓": move(.down)
        case "⌫": textView.deleteBackward()
        default: textView.insertText(key)
        }
    }

    private func move(_ direction: UITextLayoutDirection) {
        guard let textView, let range = textView.selectedTextRange else { return }
        let origin = (direction == .left || direction == .up) ? range.start : range.end
        if range.isEmpty || direction == .up || direction == .down {
            if let p = textView.position(from: origin, in: direction, offset: 1), let r = textView.textRange(from: p, to: p) {
                textView.selectedTextRange = r
            }
        } else if let r = textView.textRange(from: origin, to: origin) {
            textView.selectedTextRange = r
        }
    }

    func acceptSuggestion(_ word: String) {
        guard let textView else { return }
        let location = textView.selectedRange.location
        let prefix = TextEditing.currentWordPrefix(linePrefix(at: location), language: language)
        let length = (prefix as NSString).length
        textView.replace(NSRange(location: location - length, length: length), withText: word)
        let end = location - length + (word as NSString).length
        textView.selectedRange = NSRange(location: end, length: 0)
        suggestions = []
        toolbar?.setSuggestions([])
    }

    func toggleComment() {
        guard let textView, let startLoc = textView.textLocation(at: textView.selectedRange.location) else { return }
        let range = textView.selectedRange
        let endLoc = textView.textLocation(at: range.location + range.length) ?? startLoc
        let full = textView.text as NSString
        let lineStart = range.location - startLoc.column
        let endLineRange = full.lineRange(for: NSRange(location: range.location + range.length - (range.length > 0 && endLoc.column == 0 ? 1 : 0), length: 0))
        let block = NSRange(location: lineStart, length: NSMaxRange(endLineRange) - lineStart)
        var text = full.substring(with: block)
        var trailingNewline = ""
        if text.hasSuffix("\n") { text.removeLast(); trailingNewline = "\n" }
        let lines = text.components(separatedBy: "\n")
        let newText: String
        if let token = language.lineComment {
            newText = TextEditing.toggleLineComment(lines: lines, token: token).joined(separator: "\n")
        } else if let bc = language.blockComment {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix(bc.open) && trimmed.hasSuffix(bc.close) {
                var stripped = text
                if let r = stripped.range(of: bc.open) { stripped.removeSubrange(r); if stripped[r.lowerBound...].hasPrefix(" ") { stripped.remove(at: r.lowerBound) } }
                if let r = stripped.range(of: bc.close, options: .backwards) {
                    stripped.removeSubrange(r)
                    if r.lowerBound > stripped.startIndex, stripped[stripped.index(before: r.lowerBound)] == " " { stripped.remove(at: stripped.index(before: r.lowerBound)) }
                }
                newText = stripped
            } else {
                let indent = TextEditing.leadingWhitespace(text)
                newText = indent + bc.open + " " + text.dropFirst(indent.count) + " " + bc.close
            }
        } else {
            return
        }
        textView.replace(block, withText: newText + trailingNewline)
        textView.selectedRange = NSRange(location: block.location, length: (newText as NSString).length)
    }

    // MARK: Highlights (find results, bracket pairs, syntax errors)

    func refreshHighlights() {
        guard let textView, let config = appliedConfig else { return }
        let theme = config.theme
        var ranges: [HighlightedRange] = []
        for (i, r) in findRanges.enumerated() {
            let current = i == currentFindIndex
            ranges.append(HighlightedRange(range: r, color: current ? config.accent.withAlphaComponent(0.55) : theme.findMatchColor, cornerRadius: 3))
        }
        for r in bracketRanges {
            ranges.append(HighlightedRange(range: r, color: theme.bracketMatchColor, cornerRadius: 2))
        }
        if let issue = syntaxIssue, config.settings.syntaxCheck {
            let lineIndex = issue.line - 1
            if let start = textView.location(at: TextLocation(lineNumber: lineIndex, column: 0)) {
                let end = textView.location(at: TextLocation(lineNumber: lineIndex + 1, column: 0)).map { $0 - 1 } ?? (textView.text as NSString).length
                ranges.append(HighlightedRange(range: NSRange(location: start, length: max(1, end - start)), color: theme.errorLineColor, cornerRadius: 0))
            }
        }
        textView.highlightedRanges = ranges
    }

    private func updateBracketHighlight() {
        guard let textView, appliedConfig?.settings.highlightBrackets == true else {
            if !bracketRanges.isEmpty { bracketRanges = []; refreshHighlights() }
            return
        }
        let selection = textView.selectedRange
        var newRanges: [NSRange] = []
        if selection.length == 0 {
            // Only scan a window around the cursor to stay fast in huge files.
            let windowStart = max(0, selection.location - 20_000)
            if let chunk = textView.text(in: NSRange(location: windowStart, length: min(40_000, max(0, textLength(textView) - windowStart)))) {
                if let (a, b) = TextEditing.matchingBracket(in: chunk as NSString, at: selection.location - windowStart) {
                    newRanges = [NSRange(location: windowStart + a, length: 1), NSRange(location: windowStart + b, length: 1)]
                }
            }
        }
        if newRanges != bracketRanges {
            bracketRanges = newRanges
            refreshHighlights()
        }
    }

    private func textLength(_ view: TextView) -> Int {
        // Runestone has no public length accessor; the end-of-document offset gives it cheaply.
        view.offset(from: view.beginningOfDocument, to: view.endOfDocument)
    }

    // MARK: Syntax checking / identifiers

    func scheduleSyntaxCheck(text: String? = nil, immediate: Bool = false) {
        guard appliedConfig?.settings.syntaxCheck ?? true else { return }
        guard [.json, .javascript, .typescript].contains(language) else { return }
        syntaxTask?.cancel()
        syntaxTask = Task { [weak self] in
            if !immediate { try? await Task.sleep(for: .milliseconds(700)) }
            guard !Task.isCancelled, let self else { return }
            let source = text ?? self.text
            let name = self.name
            let issue = await JSToolbox.shared.checkSyntax(source, fileName: name)
            guard !Task.isCancelled else { return }
            if issue != self.syntaxIssue {
                self.syntaxIssue = issue
                self.refreshHighlights()
            }
        }
    }

    func refreshIdentifiers(text: String? = nil) {
        identifierTask?.cancel()
        let source = text ?? self.text
        identifierTask = Task { [weak self] in
            let ids = await IO.value { TextEditing.identifiers(in: source) }
            guard !Task.isCancelled else { return }
            self?.identifiers = ids
        }
    }

    private func updateSuggestions() {
        guard let textView, let config = appliedConfig, config.settings.autocomplete else { return }
        let location = textView.selectedRange.location
        let prefix = TextEditing.currentWordPrefix(linePrefix(at: location), language: language)
        let list = TextEditing.suggestions(prefix: prefix, keywords: language.keywords, identifiers: identifiers)
        if list != suggestions {
            suggestions = list
            toolbar?.setSuggestions(list)
        }
    }

    func updateUndoState() {
        canUndo = textView?.undoManager?.canUndo ?? false
        canRedo = textView?.undoManager?.canRedo ?? false
    }

    func updateCursor() {
        guard let textView else { return }
        let sel = textView.selectedRange
        selectionLength = sel.length
        if let loc = textView.textLocation(at: sel.location) {
            cursorLine = loc.lineNumber + 1
            cursorColumn = loc.column + 1
        }
    }
}

struct EditorCharacterPair: CharacterPair {
    let leading: String
    let trailing: String
    init(_ leading: String, _ trailing: String) {
        self.leading = leading
        self.trailing = trailing
    }
}

// MARK: - TextViewDelegate

extension EditorDocument: @preconcurrency TextViewDelegate {
    func textViewDidChange(_ textView: TextView) {
        if !isDirty { isDirty = true }
        updateUndoState()
        owner?.documentDidChange(self)
        updateSuggestions()
        if syntaxIssue != nil || [.json, .javascript, .typescript].contains(language) { scheduleSyntaxCheck() }
        if !findRanges.isEmpty { owner?.find.invalidate(for: self) }
    }

    func textViewDidChangeSelection(_ textView: TextView) {
        updateCursor()
        updateBracketHighlight()
        if !suggestions.isEmpty { updateSuggestions() }
    }

    func textViewDidBeginEditing(_ textView: TextView) {
        owner?.activate(self)
    }

    func textView(_ textView: TextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard let owner, !isApplyingEdit else { return true }
        isApplyingEdit = true
        defer { isApplyingEdit = false }
        let s = owner.settings
        if text == "\n" {
            if s.autoIndent {
                let prefix = linePrefix(at: range.location)
                let after = following(at: range.location + range.length, count: 8)
                let edit = TextEditing.newline(linePrefix: prefix, following: after, language: language, indentUnit: s.indentUnit)
                textView.replace(range, withText: edit.text)
                textView.selectedRange = NSRange(location: range.location + edit.cursorOffset, length: 0)
            } else {
                // Bypass Runestone's own indentation so the setting is honoured.
                textView.replace(range, withText: "\n")
                textView.selectedRange = NSRange(location: range.location + 1, length: 0)
            }
            return false
        }
        if s.autoIndent, range.length == 0,
           let outdent = TextEditing.outdentedIndentation(linePrefix: linePrefix(at: range.location), typed: text, indentUnit: s.indentUnit) {
            let prefix = linePrefix(at: range.location)
            let lineStart = range.location - (prefix as NSString).length
            textView.replace(NSRange(location: lineStart, length: (prefix as NSString).length), withText: outdent + text)
            textView.selectedRange = NSRange(location: lineStart + (outdent as NSString).length + (text as NSString).length, length: 0)
            return false
        }
        return true
    }

    func textView(_ textView: TextView, shouldInsert characterPair: CharacterPair, in range: NSRange) -> Bool {
        // Don't auto-close quotes when typing apostrophes inside words (e.g. "don't").
        if characterPair.leading == characterPair.trailing, range.location > 0,
           let prev = textView.text(in: NSRange(location: range.location - 1, length: 1))?.first,
           prev.isLetter || prev.isNumber {
            return false
        }
        return true
    }
}

/// Editor configuration derived from settings; compared to avoid needless reconfiguration.
struct EditorConfig: Equatable {
    var settings: AppSettings
    var themeID: EditorThemeID
    var accent: UIColor
    var theme: CodeTheme

    var themeKey: String { "\(themeID.rawValue)-\(settings.fontFamily.rawValue)-\(settings.fontSize)" }
    var defaultEncoding: String.Encoding { settings.defaultEncoding.encoding }

    static func == (a: EditorConfig, b: EditorConfig) -> Bool {
        a.settings == b.settings && a.themeID == b.themeID && a.accent == b.accent && a.theme === b.theme
    }
}
