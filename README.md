# PocketCode

**A native code editor for iPhone with live website preview, developer console, project manager and GitHub sync.**

PocketCode is written in Swift 6 with SwiftUI and UIKit. It is not a web app inside a web view: the
editor is [Runestone](https://github.com/simonbs/Runestone) (UIKit, Tree-sitter), and WebKit is only
used to render *your* project in the preview.

<p align="center"><img src="PocketCode/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="160" alt="PocketCode icon"></p>

## Features

### Code editor
- Tree-sitter syntax highlighting for **HTML, CSS/SCSS, JavaScript/JSX, TypeScript/TSX, JSON, Markdown, Python, Swift, C, C++, C#, Java, PHP, SQL, XML, YAML and Shell**
- Line numbers, current-line highlight, matching-bracket highlight, **code folding**, page guide, invisible characters
- Smart auto-indent (braces, Python/YAML colons, HTML tags), outdent on closing brace, auto-closing brackets and quotes
- Multiple tabs, each with its own undo history; unsaved-change dots; auto save with a configurable delay
- Find, find & replace (case, whole word, regex with `$1` groups), go to line, toggle comment
- Word wrap, font family and size, line height, tab width, spaces or tabs
- Autocomplete from language keywords and identifiers in the file
- Encoding detection (UTF-8/16 with BOM, Latin-1, Windows-1252, …), reopen or save with another encoding, line-ending detection
- Live syntax-error indicators for JavaScript (JavaScriptCore), TypeScript (Sucrase parser) and JSON
- Customisable developer key row above the keyboard (Tab, `{ } ( ) [ ] < > ; : / " ' =`, arrow keys with auto-repeat)
- Hardware keyboard shortcuts (⌘S, ⌘F, ⌘G, ⌘L, ⌘P, ⇧⌘P, ⌘R, ⇧⌘F, ⌘/, ⌘W, …)

### Live preview: the eye button 👁
- Tap the **eye** in the editor toolbar. PocketCode saves your edits, finds the project's entry point (`index.html`, `public/index.html`, a configured entry, …) and renders it in WebKit.
- Files load through a private `pocketcode://` URL scheme handler, so `<link href="style.css">`, `<script src="js/app.js">`, `<img src="assets/logo.png">`, fonts and ES modules all resolve relative to the project. No network server is started, and path traversal outside the project is refused.
- TypeScript files (`<script type="module" src="main.ts">`) are type-stripped on the fly with Sucrase.
- Markdown renders as HTML (marked), JSON gets a collapsible viewer, and SVG/XML display directly.
- Fullscreen preview tab or **split view** (below the editor in portrait, beside it in landscape)
- Viewports: fit, iPhone, iPhone Max, tablets, laptop, desktop (desktop content mode), custom size, portrait/landscape, zoom
- Live reload when files are saved, debounced. CSS-only changes are hot-swapped without a reload, and scroll position is kept.
- Back/forward, refresh, auto-refresh toggle, screenshot, entry-file picker, clear website data, error overlay

### Developer console and inspector
- Captures `console.log/info/warn/error/debug/table/assert`, uncaught errors with stack traces, unhandled promise rejections and broken resource links
- Timestamps, level filter, search, copy, share, clear
- **Element inspector**: tap any element to see its CSS path, box, classes, `outerHTML` and computed styles. This is a lightweight inspector, not the full Safari Web Inspector (the preview is marked `isInspectable`, so you can attach Safari on a Mac for that).

### Running code on device
| Language | Support |
|---|---|
| HTML, CSS, SVG | Live preview |
| JavaScript | Live preview **and** ▶︎ Run with JavaScriptCore (console, timers) |
| TypeScript | Preview and Run, after type stripping (no type checking) |
| Markdown, JSON | Rendered preview |
| Python, Swift, C, C++, C#, Java, PHP, SQL, XML, YAML, Shell | **Editing only.** iOS doesn't allow shipping these toolchains |

### Projects and files
- Templates with real, linked files: Blank, HTML/CSS/JS Website, Portfolio, Landing Page, JavaScript Playground, TypeScript Starter, Markdown Notes, JSON, Python Scripts, Custom (copy any project)
- Create, rename, duplicate, delete, archive, pin, search, sort, recent projects
- Import ZIP, import a folder (copy), or **link an external folder** (security-scoped bookmark, e.g. iCloud Drive). Export a project as ZIP.
- VS Code-style explorer: nested folders, new file or folder, rename, delete, duplicate, copy/cut/paste, drag & drop to move, search, sort, import files, ZIP import/export, file info, "set as preview entry"
- Projects live in *Files › On My iPhone › PocketCode › Projects* (or in private app storage, your choice)
- Automatic ZIP backups with restore

### Command palette
⇧⌘P or the ⌘ button opens the palette. Type to run commands, open files, switch projects (`@`), search text in all files (`#`), change themes, format, preview and more. Recently used commands are remembered.

### Formatting
Uses the real **Prettier 3** (bundled, running in JavaScriptCore) for HTML, CSS/SCSS/Less, JavaScript, TypeScript, JSON, Markdown and YAML: format the document, format a selection, or format on save. Other languages get *Normalize Indentation* only. PocketCode doesn't pretend to format them.

### GitHub (REST API sync)
- Sign in with a personal access token, or with OAuth device flow using your own OAuth App client ID. Tokens are stored in the Keychain on this device only; nothing is hard-coded.
- Browse repositories, import a branch as a project, view changed files and line diffs, **commit & push** (Git Data API), **pull** (local edits are kept, and conflicting remote versions are saved as `.remote`)
- This is a scoped GitHub sync, not a full git client: there is no local history, branching or merging.

### Settings
Appearance (dark/light/system, OLED black, accent colour, 7 editor themes, density, corner radius, reduce animations) · Editor · Preview · Keyboard (reorder or add toolbar keys) · Files & Projects (storage location, backups, encodings, export options) · Privacy (Face ID/passcode lock, clear recents, caches and temp files) · Advanced (diagnostics, debug log, console options, export/import/reset settings, version). Every setting is wired to real behaviour and persists across launches.

## Architecture

```
PocketCode/
├── App/         PocketCodeApp (entry, tab bar, lock screen), AppModel (shared state)
├── Models/      AppSettings, CodeLanguage, ProjectMeta/templates
├── Services/    ProjectStore, FileService, TextFileCodec, ZipService, BackupService,
│                TemplateFactory, JSToolbox (Prettier/Sucrase/syntax check), JSRunner, DebugLog
├── Editor/      EditorModel (tabs, save, format, find), EditorDocument (Runestone TextView owner),
│                LanguageSupport, EditorThemes, KeyboardToolbar, TextEditing (pure logic), EditorScreen
├── Preview/     PreviewController (WKWebView, live reload), PreviewServer (scheme handler, router,
│                entry resolver), PreviewScripts (console/inspector bridge), PreviewScreen, ConsoleView
├── Projects/    ProjectsView, NewProjectSheet, FileExplorerView
├── Palette/     CommandPaletteView
├── GitHub/      GitHubClient (REST), GitHubModel (sync), Keychain, GitHubViews
├── Settings/    SettingsView and sub-pages
└── Resources/   Assets (icon, launch logo), JS (Prettier, Sucrase, marked)
PocketCodeTests/ unit tests + WebKit preview integration test
```

Performance notes:
- Each tab owns its `TextView`. Switching tabs swaps views, and typing never rebuilds SwiftUI hierarchies.
- Files are parsed into Tree-sitter state off the main thread. All disk I/O runs in detached tasks.
- Bracket matching scans a ±20k-character window, and autocomplete and syntax checks are debounced.
- On memory warnings, inactive tabs are saved and unloaded.

## Building and installing

See **[BUILD.md](BUILD.md)** for opening the project in Xcode, signing, exporting an IPA and
installing with SideStore or AltStore. Every push builds an unsigned IPA on GitHub Actions.

## Known limitations

- No language servers: autocomplete is keyword- and identifier-based, not semantic.
- No minimap (impractical at phone width).
- The preview's "Open in Safari" and "Copy URL" only apply when the preview has navigated to an http(s) page. Local project files are served inside the app and aren't reachable from Safari.
- Video seeking via HTTP range requests isn't implemented in the scheme handler. Media files load whole.
- GitHub sync works through the REST API, so very large repositories (tree truncated by GitHub) aren't supported.

## License

PocketCode source: MIT. Bundled third-party code keeps its own licenses (see `PocketCode/Resources/JS/LICENSE-*` and the Swift packages).
