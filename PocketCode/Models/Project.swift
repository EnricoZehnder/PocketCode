import Foundation

/// Metadata about a project. The project's files live in a folder on disk; this record is kept in
/// an index file so pinning, archiving and "recently opened" survive app launches.
struct ProjectMeta: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var name: String
    /// Folder name inside the projects root. Ignored for linked external folders.
    var folderName: String
    var template: ProjectTemplate
    var createdAt: Date
    var modifiedAt: Date
    var lastOpenedAt: Date?
    var isPinned: Bool = false
    var isArchived: Bool = false
    /// Relative path of the preview entry file (e.g. "index.html"). nil = auto-detect.
    var entryFile: String?
    /// Security-scoped bookmark for a folder that lives outside the app container.
    var externalBookmark: Data?
    var github: GitHubLink?

    var isExternal: Bool { externalBookmark != nil }

    init(id: UUID = UUID(), name: String, folderName: String, template: ProjectTemplate, createdAt: Date = .now, modifiedAt: Date = .now) {
        self.id = id
        self.name = name
        self.folderName = folderName
        self.template = template
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }
}

/// Link between a local project and a GitHub repository (REST API based sync).
struct GitHubLink: Codable, Hashable, Sendable {
    var owner: String
    var repo: String
    var branch: String
    /// Commit SHA that the local base snapshot corresponds to.
    var baseCommitSHA: String
    /// Path → git blob SHA of the files as they were at `baseCommitSHA`.
    var baseBlobs: [String: String]
    var lastSyncedAt: Date

    var fullName: String { "\(owner)/\(repo)" }
}

enum ProjectSort: String, CaseIterable, Identifiable, Codable, Sendable {
    case recent, name, created, modified
    var id: String { rawValue }
    var label: String {
        switch self {
        case .recent: "Recently Opened"
        case .name: "Name"
        case .created: "Date Created"
        case .modified: "Date Modified"
        }
    }
}

enum ProjectTemplate: String, CaseIterable, Identifiable, Codable, Sendable {
    case blank, website, portfolio, landingPage, jsPlayground, typeScript, markdownNotes, json, python, custom, imported, github

    var id: String { rawValue }

    /// Templates offered in the "New Project" sheet.
    static var creatable: [ProjectTemplate] { [.blank, .website, .portfolio, .landingPage, .jsPlayground, .typeScript, .markdownNotes, .json, .python, .custom] }

    var title: String {
        switch self {
        case .blank: "Blank Project"
        case .website: "HTML/CSS/JS Website"
        case .portfolio: "Portfolio Website"
        case .landingPage: "Landing Page"
        case .jsPlayground: "JavaScript Playground"
        case .typeScript: "TypeScript Starter"
        case .markdownNotes: "Markdown Notes"
        case .json: "JSON Project"
        case .python: "Python Scripts"
        case .custom: "Custom Template"
        case .imported: "Imported"
        case .github: "GitHub Repository"
        }
    }

    var subtitle: String {
        switch self {
        case .blank: "An empty folder with a README."
        case .website: "index.html, style.css, script.js and an assets folder."
        case .portfolio: "A responsive personal portfolio with projects grid and contact form."
        case .landingPage: "Hero, features, pricing and FAQ sections with smooth interactions."
        case .jsPlayground: "Run JavaScript on device and see console output instantly."
        case .typeScript: "TypeScript compiled on the fly for the live preview."
        case .markdownNotes: "Notes rendered as formatted HTML in the preview."
        case .json: "Structured data with a browsable JSON viewer preview."
        case .python: "Python sources with syntax highlighting. Editing only: iOS can't run Python."
        case .custom: "Start from any of your existing projects."
        case .imported: "Imported from a ZIP archive or folder."
        case .github: "Imported from GitHub."
        }
    }

    var symbol: String {
        switch self {
        case .blank: "doc"
        case .website: "globe"
        case .portfolio: "person.crop.square"
        case .landingPage: "rectangle.stack"
        case .jsPlayground: "play.rectangle"
        case .typeScript: "t.square"
        case .markdownNotes: "note.text"
        case .json: "curlybraces.square"
        case .python: "chevron.left.slash.chevron.right"
        case .custom: "square.on.square"
        case .imported: "square.and.arrow.down"
        case .github: "arrow.triangle.branch"
        }
    }
}
