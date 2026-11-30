import Foundation

/// Every language PocketCode understands for editing. Execution support is described separately
/// by `ExecutionSupport`, because editing a language on iOS is very different from running it.
enum CodeLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case html, css, javascript, typescript, json, markdown, python, swift, c, cpp, csharp, java, php, sql, xml, yaml, shell, plainText

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .html: "HTML"
        case .css: "CSS"
        case .javascript: "JavaScript"
        case .typescript: "TypeScript"
        case .json: "JSON"
        case .markdown: "Markdown"
        case .python: "Python"
        case .swift: "Swift"
        case .c: "C"
        case .cpp: "C++"
        case .csharp: "C#"
        case .java: "Java"
        case .php: "PHP"
        case .sql: "SQL"
        case .xml: "XML"
        case .yaml: "YAML"
        case .shell: "Shell"
        case .plainText: "Plain Text"
        }
    }

    /// Detects the language from a file name (extension or well known names).
    static func detect(fileName: String) -> CodeLanguage {
        let lower = fileName.lowercased()
        switch lower {
        case "makefile", "dockerfile": return .shell
        case ".bashrc", ".zshrc", ".profile", ".bash_profile": return .shell
        default: break
        }
        let ext = (lower as NSString).pathExtension
        switch ext {
        case "html", "htm", "xhtml": return .html
        case "css", "scss", "less": return .css
        case "js", "mjs", "cjs", "jsx": return .javascript
        case "ts", "mts", "cts", "tsx": return .typescript
        case "json", "jsonc", "webmanifest", "babelrc", "prettierrc", "eslintrc": return .json
        case "md", "markdown", "mdown", "mkd": return .markdown
        case "py", "pyw", "pyi": return .python
        case "swift": return .swift
        case "c", "h": return .c
        case "cpp", "cc", "cxx", "hpp", "hh", "hxx", "c++", "ino": return .cpp
        case "cs", "csx": return .csharp
        case "java": return .java
        case "php", "phtml": return .php
        case "sql", "psql", "mysql": return .sql
        case "xml", "svg", "plist", "xsd", "xsl", "xslt", "rss", "atom", "storyboard", "xib": return .xml
        case "yml", "yaml": return .yaml
        case "sh", "bash", "zsh", "command", "fish", "ksh": return .shell
        default: return .plainText
        }
    }

    /// Canonical extension used when creating a new file of this language.
    var defaultExtension: String {
        switch self {
        case .html: "html"
        case .css: "css"
        case .javascript: "js"
        case .typescript: "ts"
        case .json: "json"
        case .markdown: "md"
        case .python: "py"
        case .swift: "swift"
        case .c: "c"
        case .cpp: "cpp"
        case .csharp: "cs"
        case .java: "java"
        case .php: "php"
        case .sql: "sql"
        case .xml: "xml"
        case .yaml: "yml"
        case .shell: "sh"
        case .plainText: "txt"
        }
    }

    var symbolName: String {
        switch self {
        case .html, .xml: "chevron.left.forwardslash.chevron.right"
        case .css: "paintbrush"
        case .javascript, .typescript: "curlybraces"
        case .json: "curlybraces.square"
        case .markdown: "doc.richtext"
        case .python: "chevron.left.slash.chevron.right"
        case .swift: "swift"
        case .c, .cpp, .csharp, .java, .php: "c.square"
        case .sql: "cylinder.split.1x2"
        case .yaml: "list.bullet.indent"
        case .shell: "terminal"
        case .plainText: "doc.text"
        }
    }

    /// Single-line comment token, used for "Toggle comment".
    var lineComment: String? {
        switch self {
        case .javascript, .typescript, .swift, .c, .cpp, .csharp, .java, .php, .json: "//"
        case .python, .yaml, .shell: "#"
        case .sql: "--"
        case .css: nil
        case .html, .xml, .markdown, .plainText: nil
        }
    }

    var blockComment: (open: String, close: String)? {
        switch self {
        case .html, .xml, .markdown: ("<!--", "-->")
        case .css, .javascript, .typescript, .swift, .c, .cpp, .csharp, .java, .php, .sql: ("/*", "*/")
        default: nil
        }
    }

    /// Whether lines ending with ':' should increase indentation (Python, YAML).
    var indentsAfterColon: Bool { self == .python || self == .yaml }

    var execution: ExecutionSupport {
        switch self {
        case .html, .css: .preview
        case .javascript: .runnable
        case .typescript: .runnable
        case .markdown, .json: .preview
        case .xml: .preview
        default: .editOnly
        }
    }

    /// Reserved words used by the lightweight autocomplete.
    var keywords: [String] {
        switch self {
        case .javascript, .typescript:
            var k = ["async", "await", "break", "case", "catch", "class", "const", "constructor", "continue", "default", "delete", "do", "else", "export", "extends", "false", "finally", "for", "function", "if", "import", "in", "instanceof", "let", "new", "null", "return", "static", "super", "switch", "this", "throw", "true", "try", "typeof", "undefined", "var", "void", "while", "yield", "console", "document", "window", "querySelector", "querySelectorAll", "addEventListener", "getElementById", "localStorage", "JSON", "Promise", "Array", "Object", "Math", "setTimeout", "setInterval", "fetch"]
            if self == .typescript { k += ["interface", "type", "enum", "implements", "readonly", "private", "public", "protected", "abstract", "namespace", "declare", "keyof", "string", "number", "boolean", "unknown", "never", "any"] }
            return k
        case .html:
            return ["html", "head", "body", "title", "meta", "link", "script", "style", "div", "span", "section", "header", "footer", "main", "nav", "article", "aside", "button", "input", "label", "form", "img", "a", "ul", "ol", "li", "table", "thead", "tbody", "tr", "td", "th", "canvas", "template", "class", "href", "src", "alt", "type", "placeholder", "charset", "viewport", "content", "rel", "stylesheet"]
        case .css:
            return ["display", "flex", "grid", "position", "absolute", "relative", "fixed", "sticky", "color", "background", "background-color", "border", "border-radius", "margin", "padding", "width", "height", "max-width", "min-height", "font-family", "font-size", "font-weight", "line-height", "text-align", "justify-content", "align-items", "gap", "transition", "transform", "opacity", "box-shadow", "z-index", "overflow", "cursor", "important", "none", "auto", "inherit", "center", "solid", "hover", "media", "keyframes", "animation", "var"]
        case .python:
            return ["and", "as", "assert", "async", "await", "break", "class", "continue", "def", "del", "elif", "else", "except", "False", "finally", "for", "from", "global", "if", "import", "in", "is", "lambda", "None", "nonlocal", "not", "or", "pass", "raise", "return", "True", "try", "while", "with", "yield", "print", "range", "len", "self", "__init__", "dict", "list", "str", "int", "float"]
        case .swift:
            return ["actor", "associatedtype", "async", "await", "break", "case", "catch", "class", "continue", "default", "defer", "do", "else", "enum", "extension", "fallthrough", "false", "fileprivate", "for", "func", "guard", "if", "import", "in", "init", "inout", "internal", "let", "nil", "private", "protocol", "public", "return", "self", "Self", "some", "static", "struct", "switch", "throw", "throws", "true", "try", "var", "where", "while", "String", "Int", "Double", "Bool", "Array", "Dictionary", "View", "State", "Binding"]
        case .c, .cpp:
            var k = ["auto", "break", "case", "char", "const", "continue", "default", "do", "double", "else", "enum", "extern", "float", "for", "goto", "if", "include", "define", "int", "long", "return", "short", "signed", "sizeof", "static", "struct", "switch", "typedef", "union", "unsigned", "void", "volatile", "while", "printf", "malloc", "free", "NULL"]
            if self == .cpp { k += ["class", "namespace", "template", "typename", "public", "private", "protected", "virtual", "override", "nullptr", "std", "vector", "string", "cout", "endl", "new", "delete", "using", "constexpr"] }
            return k
        case .csharp:
            return ["abstract", "async", "await", "bool", "break", "case", "catch", "class", "const", "continue", "default", "do", "double", "else", "enum", "false", "finally", "for", "foreach", "if", "in", "int", "interface", "internal", "namespace", "new", "null", "object", "override", "private", "protected", "public", "readonly", "return", "static", "string", "struct", "switch", "this", "throw", "true", "try", "using", "var", "virtual", "void", "while", "Console", "WriteLine"]
        case .java:
            return ["abstract", "boolean", "break", "case", "catch", "class", "continue", "default", "do", "double", "else", "enum", "extends", "final", "finally", "float", "for", "if", "implements", "import", "instanceof", "int", "interface", "long", "new", "null", "package", "private", "protected", "public", "return", "static", "String", "super", "switch", "this", "throw", "throws", "true", "false", "try", "void", "while", "System", "println"]
        case .php:
            return ["echo", "function", "class", "public", "private", "protected", "return", "if", "else", "elseif", "foreach", "as", "while", "for", "array", "new", "null", "true", "false", "namespace", "use", "require", "include", "static", "this"]
        case .sql:
            return ["SELECT", "FROM", "WHERE", "INSERT", "INTO", "VALUES", "UPDATE", "SET", "DELETE", "CREATE", "TABLE", "ALTER", "DROP", "INDEX", "JOIN", "LEFT", "RIGHT", "INNER", "OUTER", "ON", "GROUP", "BY", "ORDER", "HAVING", "LIMIT", "AND", "OR", "NOT", "NULL", "PRIMARY", "KEY", "FOREIGN", "REFERENCES", "DISTINCT", "COUNT", "AS", "INTEGER", "TEXT", "VARCHAR"]
        case .shell:
            return ["if", "then", "else", "elif", "fi", "for", "while", "do", "done", "case", "esac", "function", "echo", "export", "local", "return", "exit", "cd", "ls", "grep", "sed", "awk", "cat"]
        case .yaml:
            return ["true", "false", "null", "name", "version", "on", "jobs", "steps", "run", "uses", "with"]
        case .json, .markdown, .xml, .plainText:
            return []
        }
    }
}

enum ExecutionSupport: Sendable {
    /// Rendered in the live preview (HTML/CSS/Markdown/JSON/XML).
    case preview
    /// Can be executed on-device with JavaScriptCore (JavaScript, TypeScript after transpiling).
    case runnable
    /// Syntax highlighting and editing only. iOS does not allow running these toolchains.
    case editOnly

    var label: String {
        switch self {
        case .preview: "Live preview"
        case .runnable: "Runs on device (JavaScriptCore)"
        case .editOnly: "Editing only"
        }
    }
}
