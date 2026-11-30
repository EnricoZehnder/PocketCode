import Foundation

/// All persisted user preferences. Stored as JSON in UserDefaults, exportable/importable as a file.
/// Every field here is wired to real behaviour somewhere in the app.
struct AppSettings: Codable, Equatable, Sendable {
    // MARK: Appearance
    var colorScheme: AppColorScheme = .dark
    var oledBlack: Bool = false
    var accent: AccentChoice = .blue
    var editorTheme: EditorThemeID = .midnight
    var density: InterfaceDensity = .regular
    var reduceAnimations: Bool = false
    var cornerRadius: Double = 12

    // MARK: Editor
    var fontFamily: EditorFontFamily = .sfMono
    var fontSize: Double = 13
    var lineHeight: Double = 1.25
    var tabSize: Int = 2
    var useSpaces: Bool = true
    var autoIndent: Bool = true
    var autoCloseBrackets: Bool = true
    var autoCloseQuotes: Bool = true
    var wordWrap: Bool = false
    var showLineNumbers: Bool = true
    var highlightCurrentLine: Bool = true
    var highlightBrackets: Bool = true
    var codeFolding: Bool = true
    var autocomplete: Bool = true
    var autoSave: Bool = true
    var autoSaveDelay: Double = 1.0
    var showInvisibles: Bool = false
    var showPageGuide: Bool = false
    var pageGuideColumn: Int = 80
    var formatOnSave: Bool = false
    var syntaxCheck: Bool = true

    // MARK: Preview
    var autoRefresh: Bool = true
    var refreshDelay: Double = 0.4
    var defaultViewport: ViewportPreset = .fitScreen
    var defaultOrientation: ViewportOrientation = .portrait
    var javaScriptEnabled: Bool = true
    var consoleLogging: Bool = true
    var previewZoom: Double = 1.0
    var cacheBehavior: PreviewCacheBehavior = .alwaysFresh
    var errorOverlay: Bool = true
    var showViewportSize: Bool = true
    var hotReloadCSS: Bool = true
    var preserveScrollOnReload: Bool = true

    // MARK: Files & Projects
    var projectsLocation: ProjectsLocation = .documents
    var autoBackup: Bool = true
    var backupsToKeep: Int = 5
    var recentProjectLimit: Int = 8
    var confirmBeforeDelete: Bool = true
    var defaultEncoding: TextEncodingChoice = .utf8
    var defaultNewFileExtension: String = "html"
    var exportFormat: ExportFormat = .zip
    var includeHiddenFilesInExport: Bool = false
    var showHiddenFiles: Bool = false

    // MARK: Keyboard
    var toolbarKeys: [String] = AppSettings.defaultToolbarKeys
    var showToolbar: Bool = true
    var hapticFeedback: Bool = true
    var autoCapitalization: Bool = false
    var autoCorrection: Bool = false
    var hardwareShortcuts: Bool = true

    // MARK: Privacy
    var biometricLock: Bool = false
    var lockGracePeriod: Double = 0

    // MARK: Advanced
    var debugLogging: Bool = false
    var consoleMaxEntries: Int = 1000
    var consolePreserveOnReload: Bool = false
    var consoleShowTimestamps: Bool = true

    static let defaultToolbarKeys = ["⇥", "{", "}", "(", ")", "[", "]", "<", ">", ";", ":", "/", "\"", "'", "=", "←", "→", "↑", "↓"]
    static let availableToolbarKeys = ["⇥", "{", "}", "(", ")", "[", "]", "<", ">", ";", ":", "/", "\\", "\"", "'", "`", "=", "+", "-", "*", "&", "|", "!", "?", "#", "$", "%", "_", ".", ",", "←", "→", "↑", "↓", "⌫"]

    init() {}

    /// Decoding tolerates missing keys so settings exported by older versions still import.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ key: CodingKeys, _ current: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? current }
        colorScheme = v(.colorScheme, colorScheme)
        oledBlack = v(.oledBlack, oledBlack)
        accent = v(.accent, accent)
        editorTheme = v(.editorTheme, editorTheme)
        density = v(.density, density)
        reduceAnimations = v(.reduceAnimations, reduceAnimations)
        cornerRadius = v(.cornerRadius, cornerRadius)
        fontFamily = v(.fontFamily, fontFamily)
        fontSize = v(.fontSize, fontSize)
        lineHeight = v(.lineHeight, lineHeight)
        tabSize = v(.tabSize, tabSize)
        useSpaces = v(.useSpaces, useSpaces)
        autoIndent = v(.autoIndent, autoIndent)
        autoCloseBrackets = v(.autoCloseBrackets, autoCloseBrackets)
        autoCloseQuotes = v(.autoCloseQuotes, autoCloseQuotes)
        wordWrap = v(.wordWrap, wordWrap)
        showLineNumbers = v(.showLineNumbers, showLineNumbers)
        highlightCurrentLine = v(.highlightCurrentLine, highlightCurrentLine)
        highlightBrackets = v(.highlightBrackets, highlightBrackets)
        codeFolding = v(.codeFolding, codeFolding)
        autocomplete = v(.autocomplete, autocomplete)
        autoSave = v(.autoSave, autoSave)
        autoSaveDelay = v(.autoSaveDelay, autoSaveDelay)
        showInvisibles = v(.showInvisibles, showInvisibles)
        showPageGuide = v(.showPageGuide, showPageGuide)
        pageGuideColumn = v(.pageGuideColumn, pageGuideColumn)
        formatOnSave = v(.formatOnSave, formatOnSave)
        syntaxCheck = v(.syntaxCheck, syntaxCheck)
        autoRefresh = v(.autoRefresh, autoRefresh)
        refreshDelay = v(.refreshDelay, refreshDelay)
        defaultViewport = v(.defaultViewport, defaultViewport)
        defaultOrientation = v(.defaultOrientation, defaultOrientation)
        javaScriptEnabled = v(.javaScriptEnabled, javaScriptEnabled)
        consoleLogging = v(.consoleLogging, consoleLogging)
        previewZoom = v(.previewZoom, previewZoom)
        cacheBehavior = v(.cacheBehavior, cacheBehavior)
        errorOverlay = v(.errorOverlay, errorOverlay)
        showViewportSize = v(.showViewportSize, showViewportSize)
        hotReloadCSS = v(.hotReloadCSS, hotReloadCSS)
        preserveScrollOnReload = v(.preserveScrollOnReload, preserveScrollOnReload)
        projectsLocation = v(.projectsLocation, projectsLocation)
        autoBackup = v(.autoBackup, autoBackup)
        backupsToKeep = v(.backupsToKeep, backupsToKeep)
        recentProjectLimit = v(.recentProjectLimit, recentProjectLimit)
        confirmBeforeDelete = v(.confirmBeforeDelete, confirmBeforeDelete)
        defaultEncoding = v(.defaultEncoding, defaultEncoding)
        defaultNewFileExtension = v(.defaultNewFileExtension, defaultNewFileExtension)
        exportFormat = v(.exportFormat, exportFormat)
        includeHiddenFilesInExport = v(.includeHiddenFilesInExport, includeHiddenFilesInExport)
        showHiddenFiles = v(.showHiddenFiles, showHiddenFiles)
        toolbarKeys = v(.toolbarKeys, toolbarKeys)
        showToolbar = v(.showToolbar, showToolbar)
        hapticFeedback = v(.hapticFeedback, hapticFeedback)
        autoCapitalization = v(.autoCapitalization, autoCapitalization)
        autoCorrection = v(.autoCorrection, autoCorrection)
        hardwareShortcuts = v(.hardwareShortcuts, hardwareShortcuts)
        biometricLock = v(.biometricLock, biometricLock)
        lockGracePeriod = v(.lockGracePeriod, lockGracePeriod)
        debugLogging = v(.debugLogging, debugLogging)
        consoleMaxEntries = v(.consoleMaxEntries, consoleMaxEntries)
        consolePreserveOnReload = v(.consolePreserveOnReload, consolePreserveOnReload)
        consoleShowTimestamps = v(.consoleShowTimestamps, consoleShowTimestamps)
    }

    var indentUnit: String { useSpaces ? String(repeating: " ", count: max(1, tabSize)) : "\t" }
}

enum AppColorScheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case system, dark, light
    var id: String { rawValue }
    var label: String { switch self { case .system: "Follow System"; case .dark: "Dark"; case .light: "Light" } }
}

enum AccentChoice: String, Codable, CaseIterable, Identifiable, Sendable {
    case blue, indigo, purple, teal, green, orange, pink, graphite
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum InterfaceDensity: String, Codable, CaseIterable, Identifiable, Sendable {
    case compact, regular, comfortable
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var rowPadding: Double { switch self { case .compact: 4; case .regular: 8; case .comfortable: 12 } }
    var spacing: Double { switch self { case .compact: 8; case .regular: 12; case .comfortable: 16 } }
}

enum EditorFontFamily: String, Codable, CaseIterable, Identifiable, Sendable {
    case sfMono, menlo, courier
    var id: String { rawValue }
    var label: String {
        switch self {
        case .sfMono: "SF Mono"
        case .menlo: "Menlo"
        case .courier: "Courier New"
        }
    }
}

enum ViewportPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case fitScreen, iPhone, iPhoneMax, iPadMini, iPad, laptop, desktop, custom
    var id: String { rawValue }
    var label: String {
        switch self {
        case .fitScreen: "Fit Screen"
        case .iPhone: "iPhone (393×852)"
        case .iPhoneMax: "iPhone Max (440×956)"
        case .iPadMini: "Tablet S (744×1133)"
        case .iPad: "Tablet (820×1180)"
        case .laptop: "Laptop (1280×800)"
        case .desktop: "Desktop (1440×900)"
        case .custom: "Custom"
        }
    }
    var shortLabel: String {
        switch self {
        case .fitScreen: "Fit"
        case .iPhone: "iPhone"
        case .iPhoneMax: "iPhone Max"
        case .iPadMini: "Tablet S"
        case .iPad: "Tablet"
        case .laptop: "Laptop"
        case .desktop: "Desktop"
        case .custom: "Custom"
        }
    }
    var symbol: String {
        switch self {
        case .fitScreen: "arrow.up.left.and.arrow.down.right"
        case .iPhone, .iPhoneMax: "iphone"
        case .iPadMini, .iPad: "ipad"
        case .laptop: "laptopcomputer"
        case .desktop: "desktopcomputer"
        case .custom: "slider.horizontal.3"
        }
    }
    /// Portrait CSS pixel size. nil = use the available space.
    var size: CGSize? {
        switch self {
        case .fitScreen, .custom: nil
        case .iPhone: CGSize(width: 393, height: 852)
        case .iPhoneMax: CGSize(width: 440, height: 956)
        case .iPadMini: CGSize(width: 744, height: 1133)
        case .iPad: CGSize(width: 820, height: 1180)
        case .laptop: CGSize(width: 800, height: 1280)
        case .desktop: CGSize(width: 900, height: 1440)
        }
    }
    /// Desktop-class viewports request desktop content mode from WebKit.
    var isDesktopClass: Bool { self == .laptop || self == .desktop }
    /// Desktop presets are naturally landscape.
    var naturallyLandscape: Bool { isDesktopClass }
}

enum ViewportOrientation: String, Codable, CaseIterable, Identifiable, Sendable {
    case portrait, landscape
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum PreviewCacheBehavior: String, Codable, CaseIterable, Identifiable, Sendable {
    case alwaysFresh, allowCaching
    var id: String { rawValue }
    var label: String { self == .alwaysFresh ? "Always Fresh (no-store)" : "Allow Caching" }
}

enum ProjectsLocation: String, Codable, CaseIterable, Identifiable, Sendable {
    case documents, appPrivate
    var id: String { rawValue }
    var label: String { self == .documents ? "On My iPhone › PocketCode" : "App-Private Storage" }
    var detail: String {
        self == .documents
            ? "Projects are visible and editable in the Files app."
            : "Projects are hidden from the Files app and only accessible inside PocketCode."
    }
}

enum TextEncodingChoice: String, Codable, CaseIterable, Identifiable, Sendable {
    case utf8, utf16, isoLatin1, windows1252, ascii, macRoman
    var id: String { rawValue }
    var label: String {
        switch self {
        case .utf8: "UTF-8"
        case .utf16: "UTF-16"
        case .isoLatin1: "ISO Latin 1"
        case .windows1252: "Windows-1252"
        case .ascii: "ASCII"
        case .macRoman: "Mac Roman"
        }
    }
    var encoding: String.Encoding {
        switch self {
        case .utf8: .utf8
        case .utf16: .utf16
        case .isoLatin1: .isoLatin1
        case .windows1252: .windowsCP1252
        case .ascii: .ascii
        case .macRoman: .macOSRoman
        }
    }
    init?(encoding: String.Encoding) {
        guard let match = Self.allCases.first(where: { $0.encoding == encoding }) else { return nil }
        self = match
    }
}

enum ExportFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case zip, folder
    var id: String { rawValue }
    var label: String { self == .zip ? "ZIP Archive" : "Folder" }
}
