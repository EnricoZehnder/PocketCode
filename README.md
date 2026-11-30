<p align="center">
  <img src="docs/banner.png" alt="PocketCode – a real code editor for iPhone" width="100%">
</p>

<p align="center">
  <a href="https://github.com/EnricoZehnder/PocketCode/releases/latest"><img src="https://img.shields.io/github/v/release/EnricoZehnder/PocketCode?style=flat-square&color=4f7cff&label=release" alt="Latest release"></a>
  <a href="https://github.com/EnricoZehnder/PocketCode/actions/workflows/ios.yml"><img src="https://img.shields.io/github/actions/workflow/status/EnricoZehnder/PocketCode/ios.yml?branch=main&style=flat-square&label=build" alt="Build status"></a>
  <img src="https://img.shields.io/badge/iOS-17%2B-000000?style=flat-square&logo=apple" alt="iOS 17+">
  <img src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/SwiftUI-native-0A84FF?style=flat-square" alt="SwiftUI">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/EnricoZehnder/PocketCode?style=flat-square&color=8b7cff" alt="MIT License"></a>
</p>

<p align="center">
  <b>Write HTML, CSS and JavaScript on your iPhone, tap the 👁 eye, and see your website come alive.</b><br>
  Syntax highlighting for 17 languages · live preview · developer console · Prettier · GitHub sync
</p>

<p align="center">
  <a href="https://github.com/EnricoZehnder/PocketCode/releases/latest"><b>⬇️ Download the latest IPA</b></a> ·
  <a href="#-installation">Install guide</a> ·
  <a href="#-features">Features</a> ·
  <a href="BUILD.md">Build from source</a>
</p>

<br>

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/editor.png" width="200" alt="Code editor"><br><sub><b>Code editor</b></sub></td>
    <td align="center"><img src="docs/screenshots/preview.png" width="200" alt="Live preview"><br><sub><b>Live preview</b></sub></td>
    <td align="center"><img src="docs/screenshots/split.png" width="200" alt="Split view"><br><sub><b>Split view</b></sub></td>
    <td align="center"><img src="docs/screenshots/console.png" width="200" alt="Console"><br><sub><b>Run JS & console</b></sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/home.png" width="200" alt="Home"><br><sub><b>Home</b></sub></td>
    <td align="center"><img src="docs/screenshots/projects.png" width="200" alt="Projects"><br><sub><b>Projects</b></sub></td>
    <td align="center"><img src="docs/screenshots/palette.png" width="200" alt="Command palette"><br><sub><b>Command palette</b></sub></td>
    <td align="center"><img src="docs/screenshots/settings.png" width="200" alt="Settings"><br><sub><b>Settings</b></sub></td>
  </tr>
</table>

## ✨ Why PocketCode?

Most "code editors" for iPhone are a text box with colours. PocketCode is a **native** developer tool built with SwiftUI and UIKit. It has a Tree-sitter–powered editor, a real WebKit preview of your project, a console, an element inspector, a formatter, and GitHub sync. Everything runs locally on your phone. No account, no server, no tracking.

## 🚀 Features

### 👁 Live preview, one tap away
- Tap the **eye** and PocketCode saves your work, finds your `index.html`, and renders the real site.
- Project-relative files just work: `style.css`, `js/app.js`, `assets/logo.png`, fonts and ES modules.
- **TypeScript** is compiled on the fly, **Markdown** renders as a formatted page, and **JSON** opens in a collapsible viewer.
- Fullscreen or **split view**, plus phone, tablet, laptop, desktop and custom viewports, portrait or landscape.
- **Live reload** on save. CSS changes are hot-swapped without reloading the page.
- Back/forward, screenshots, zoom, error overlay, and a choice of entry file.

### ⌨️ A real code editor
- Syntax highlighting for **HTML, CSS/SCSS, JavaScript/JSX, TypeScript/TSX, JSON, Markdown, Python, Swift, C, C++, C#, Java, PHP, SQL, XML, YAML and Shell**
- Line numbers, code folding, current-line highlight, bracket matching, page guide and invisible characters
- Smart auto-indent, auto-closing brackets and quotes, autocomplete
- Tabs with their own undo history, unsaved-change dots and auto save
- Find & replace with regex, go to line, toggle comment
- Live syntax errors for JavaScript, TypeScript and JSON
- Encoding detection (UTF-8, UTF-16, Latin-1, Windows-1252, …)
- A customisable **developer key row** above the keyboard: `⇥ { } ( ) [ ] < > ; : / " ' =` and arrow keys
- Hardware keyboard shortcuts: ⌘S, ⌘F, ⌘P, ⇧⌘P, ⌘R, ⌘/, …

### 🧰 Developer tools
- **Console** for `console.log`, warnings, errors with stack traces, unhandled promise rejections and broken links, with filtering and search
- **Element inspector**: tap any element to see its HTML, box size and computed CSS
- **Run JavaScript & TypeScript** directly on the device with JavaScriptCore
- **Prettier** formatting for HTML, CSS, JS, TS, JSON, Markdown and YAML, including format-on-save
- **Command palette** to run commands, open files, switch projects, and search across all files

### 📁 Projects & files
- 10 templates: Website, Portfolio, Landing Page, JS Playground, TypeScript Starter, Markdown Notes, JSON, Python, Blank and Custom
- Pin, archive, duplicate, rename, search and sort projects
- A VS Code–style explorer with nested folders, drag & drop, copy/cut/paste and file info
- ZIP import/export, linked folders from iCloud Drive, and automatic backups
- Your projects live in **Files › On My iPhone › PocketCode**

### 🐙 GitHub
- Sign in with a personal access token, stored securely in the iOS Keychain
- Import a repository, see what changed with line diffs, **commit & push**, and **pull** updates

### 🎨 Make it yours
7 editor themes · 8 accent colours · light, dark or OLED black · font, size and line height · tab width · interface density · Face ID lock · settings export and import

## 🧪 What runs on iPhone?

| Language | In PocketCode |
|---|---|
| HTML · CSS · SVG | ✅ Live preview |
| JavaScript | ✅ Live preview **and** ▶︎ run on device |
| TypeScript | ✅ Preview and run (types stripped, not checked) |
| Markdown · JSON | ✅ Rendered preview |
| Python · Swift · C · C++ · C# · Java · PHP · SQL · XML · YAML · Shell | ✏️ Full editing with syntax highlighting. iOS doesn't allow running these compilers on device. |

## 📲 Installation

PocketCode isn't on the App Store. Install it with **SideStore** or **AltStore** using your own free Apple ID.

1. Download **`PocketCode-x.y.z.ipa`** from the [latest release](https://github.com/EnricoZehnder/PocketCode/releases/latest) on your iPhone. It's saved to *Files › Downloads*.
2. Open **SideStore** (or AltStore), go to **My Apps**, tap **+**, and pick the IPA.
3. If iOS says *Untrusted Developer*, go to *Settings › General › VPN & Device Management* and trust your Apple ID.
4. With a free Apple ID, open SideStore once a week and tap **Refresh** to keep the app working.

Don't have SideStore yet? Follow the official guide at [sidestore.io](https://sidestore.io).

**Requirements:** iPhone with iOS 17 or later. Designed for iPhone 16 Pro, and works on every iPhone that runs iOS 17.

## 🛠 Build from source

```bash
git clone https://github.com/EnricoZehnder/PocketCode.git
cd PocketCode
open PocketCode.xcodeproj
```

Select your team under *Signing & Capabilities* and press **⌘R**. [BUILD.md](BUILD.md) covers signing, exporting an IPA, and the GitHub Actions pipeline. Every tagged release is built, tested and published automatically.

<details>
<summary><b>Project structure</b></summary>

```
PocketCode/
├── App/         App entry, tab bar, lock screen, shared state
├── Editor/      Editor screen, tabs, find & replace, themes, keyboard toolbar
├── Preview/     WebKit preview, pocketcode:// file server, console, inspector
├── Projects/    Project list, templates, file explorer
├── Services/    File I/O, encodings, ZIP, backups, Prettier & JS runtime
├── GitHub/      REST client, sync, diff, Keychain
├── Palette/     Command palette
├── Settings/    All settings screens
└── Resources/   App icon, bundled Prettier, Sucrase and marked
PocketCodeTests/ Unit tests + an end-to-end WebKit preview test
```
</details>

## 🔒 Privacy

PocketCode collects **no data**. There's no analytics, tracking or account. Your projects stay on your iPhone. The preview loads files through a private in-app URL scheme, so no local web server or open port is involved. The only network traffic is what you start yourself: GitHub sync, or web resources a previewed page loads.

## ⚠️ Known limitations

- Autocomplete is keyword- and identifier-based. There are no language servers.
- GitHub sync uses the GitHub API. It isn't a full git client, so there's no local history or branches.
- "Open in Safari" only works for web pages, because local project files stay inside the app.

## 🤝 Contributing

Issues and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) and the [changelog](CHANGELOG.md).

## 🙏 Acknowledgements

PocketCode stands on the shoulders of great open-source projects:
[Runestone](https://github.com/simonbs/Runestone) and [TreeSitterLanguages](https://github.com/simonbs/TreeSitterLanguages),
[Tree-sitter](https://tree-sitter.github.io), [ZIPFoundation](https://github.com/weichsel/ZIPFoundation),
[Prettier](https://prettier.io), [Sucrase](https://github.com/alangpierce/sucrase) and [marked](https://marked.js.org).

## 📄 License

PocketCode is released under the [MIT License](LICENSE).

<p align="center"><sub>Made with ❤️ for coding on the go.</sub></p>
