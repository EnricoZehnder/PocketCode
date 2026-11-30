import Foundation
@preconcurrency import Runestone
import TreeSitterBashRunestone
import TreeSitterCPPRunestone
import TreeSitterCRunestone
import TreeSitterCSSRunestone
import TreeSitterCSharpRunestone
import TreeSitterHTMLRunestone
import TreeSitterJSONRunestone
import TreeSitterJavaRunestone
import TreeSitterJavaScriptRunestone
import TreeSitterMarkdownInlineRunestone
import TreeSitterMarkdownRunestone
import TreeSitterPHPRunestone
import TreeSitterPythonRunestone
import TreeSitterSCSSRunestone
import TreeSitterSQLRunestone
import TreeSitterSwiftRunestone
import TreeSitterTSXRunestone
import TreeSitterTypeScriptRunestone
import TreeSitterXMLRunestone
import TreeSitterYAMLRunestone

/// Maps PocketCode languages to Tree-sitter grammars (via TreeSitterLanguages) and resolves
/// injected languages, e.g. `<script>` and `<style>` inside HTML or inline Markdown.
final class LanguageSupport: TreeSitterLanguageProvider, @unchecked Sendable {
    static let shared = LanguageSupport()

    private let lock = NSLock()
    private var cache: [String: TreeSitterLanguage] = [:]

    private func cached(_ key: String, _ make: () -> TreeSitterLanguage) -> TreeSitterLanguage {
        lock.lock(); defer { lock.unlock() }
        if let language = cache[key] { return language }
        let language = make()
        cache[key] = language
        return language
    }

    func language(for language: CodeLanguage, fileName: String) -> TreeSitterLanguage? {
        let ext = (fileName as NSString).pathExtension.lowercased()
        switch language {
        case .html: return named("html")
        case .css: return ext == "scss" ? named("scss") : named("css")
        case .javascript: return ext == "jsx" ? named("jsx") : named("javascript")
        case .typescript: return ext == "tsx" ? named("tsx") : named("typescript")
        case .json: return named("json")
        case .markdown: return named("markdown")
        case .python: return named("python")
        case .swift: return named("swift")
        case .c: return named("c")
        case .cpp: return named("cpp")
        case .csharp: return named("c_sharp")
        case .java: return named("java")
        case .php: return named("php")
        case .sql: return named("sql")
        case .xml: return named("xml")
        case .yaml: return named("yaml")
        case .shell: return named("bash")
        case .plainText: return nil
        }
    }

    private func named(_ name: String) -> TreeSitterLanguage? {
        switch name {
        case "html": return cached(name) { .html }
        case "css": return cached(name) { .css }
        case "scss": return cached(name) { .scss }
        case "javascript", "js": return cached("javascript") { .javaScript }
        case "jsx": return cached(name) { .jsx }
        case "typescript", "ts": return cached("typescript") { .typeScript }
        case "tsx": return cached(name) { .tsx }
        case "json": return cached(name) { .json }
        case "markdown": return cached(name) { .markdown }
        case "markdown_inline": return cached(name) { .markdownInline }
        case "python": return cached(name) { .python }
        case "swift": return cached(name) { .swift }
        case "c": return cached(name) { .c }
        case "cpp": return cached(name) { .cpp }
        case "c_sharp", "csharp": return cached("c_sharp") { .cSharp }
        case "java": return cached(name) { .java }
        case "php": return cached(name) { .php }
        case "sql": return cached(name) { .sql }
        case "xml": return cached(name) { .xml }
        case "yaml": return cached(name) { .yaml }
        case "bash", "sh", "shell": return cached("bash") { .bash }
        default: return nil
        }
    }

    func treeSitterLanguage(named languageName: String) -> TreeSitterLanguage? {
        named(languageName.lowercased())
    }
}
