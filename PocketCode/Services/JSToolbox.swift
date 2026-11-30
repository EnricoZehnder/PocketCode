import Foundation
import JavaScriptCore

enum FormatterError: LocalizedError, Equatable {
    case unsupported(String)
    case syntax(String)
    case engine(String)

    var errorDescription: String? {
        switch self {
        case .unsupported(let lang): "Formatting isn't available for \(lang). PocketCode formats HTML, CSS, SCSS, Less, JavaScript, TypeScript, JSON, Markdown and YAML using Prettier."
        case .syntax(let message): "Couldn't format because the code has a syntax error:\n\(message)"
        case .engine(let message): "The formatter failed: \(message)"
        }
    }
}

struct SyntaxIssue: Equatable, Sendable {
    /// 1-based line number.
    var line: Int
    var column: Int?
    var message: String
}

/// Hosts the bundled JavaScript tooling (Prettier for formatting, Sucrase for TypeScript) inside
/// JavaScriptCore. Being an actor serialises all access to the JS contexts.
actor JSToolbox {
    static let shared = JSToolbox()

    private var prettier: JSContext?
    private var sucrase: JSContext?
    private let vm: JSVirtualMachine = JSVirtualMachine()!

    // MARK: Prettier

    static func prettierParser(for fileName: String) -> String? {
        switch (fileName as NSString).pathExtension.lowercased() {
        case "html", "htm", "xhtml": "html"
        case "vue": "vue"
        case "css": "css"
        case "scss": "scss"
        case "less": "less"
        case "js", "mjs", "cjs", "jsx": "babel"
        case "ts", "mts", "cts", "tsx": "typescript"
        case "json", "jsonc", "webmanifest", "babelrc", "prettierrc", "eslintrc": "json"
        case "md", "markdown": "markdown"
        case "yml", "yaml": "yaml"
        default: nil
        }
    }

    private func prettierContext() throws -> JSContext {
        if let prettier { return prettier }
        guard let ctx = JSContext(virtualMachine: vm) else { throw FormatterError.engine("Couldn't create a JavaScript context.") }
        ctx.evaluateScript("var self = this;")
        for name in ["prettier-standalone", "prettier-babel", "prettier-estree", "prettier-html", "prettier-postcss", "prettier-typescript", "prettier-markdown", "prettier-yaml"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "js"),
                  let source = try? String(contentsOf: url, encoding: .utf8) else {
                throw FormatterError.engine("Missing bundled resource \(name).js")
            }
            ctx.exception = nil
            ctx.evaluateScript(source, withSourceURL: url)
            if let exception = ctx.exception {
                throw FormatterError.engine("Loading \(name): \(exception)")
            }
        }
        ctx.evaluateScript("""
        function __pcFormat(code, options) {
          globalThis.__pcResult = null; globalThis.__pcError = null;
          options.plugins = Object.values(prettierPlugins);
          prettier.format(code, options).then(
            function (r) { globalThis.__pcResult = r; },
            function (e) { globalThis.__pcError = String(e && e.message ? e.message : e); }
          );
        }
        """)
        prettier = ctx
        return ctx
    }

    func format(_ code: String, fileName: String, tabWidth: Int, useTabs: Bool, printWidth: Int = 80) throws -> String {
        guard let parser = Self.prettierParser(for: fileName) else {
            throw FormatterError.unsupported(CodeLanguage.detect(fileName: fileName).displayName)
        }
        let ctx = try prettierContext()
        ctx.exception = nil
        let options: [String: Any] = ["parser": parser, "tabWidth": tabWidth, "useTabs": useTabs, "printWidth": printWidth, "filepath": fileName]
        ctx.objectForKeyedSubscript("__pcFormat")?.call(withArguments: [code, options])
        // JavaScriptCore drains the microtask queue when the call returns, so the promise has settled.
        if let exception = ctx.exception { throw FormatterError.engine(exception.toString() ?? "Unknown error") }
        if let error = ctx.objectForKeyedSubscript("__pcError"), !error.isNull, !error.isUndefined {
            throw FormatterError.syntax(error.toString() ?? "")
        }
        guard let result = ctx.objectForKeyedSubscript("__pcResult"), result.isString, let string = result.toString() else {
            throw FormatterError.engine("The formatter didn't return a result.")
        }
        return string
    }

    // MARK: TypeScript (Sucrase)

    private func sucraseContext() throws -> JSContext {
        if let sucrase { return sucrase }
        guard let ctx = JSContext(virtualMachine: vm),
              let url = Bundle.main.url(forResource: "sucrase.bundle", withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8) else {
            throw FormatterError.engine("Missing bundled TypeScript transpiler.")
        }
        ctx.evaluateScript(source, withSourceURL: url)
        if let exception = ctx.exception { throw FormatterError.engine("Loading Sucrase: \(exception)") }
        sucrase = ctx
        return ctx
    }

    /// Strips TypeScript types (no type checking), producing modern JavaScript.
    func transpileTypeScript(_ code: String, fileName: String) throws -> String {
        let ctx = try sucraseContext()
        ctx.exception = nil
        let fn = ctx.objectForKeyedSubscript("PocketSucrase")?.objectForKeyedSubscript("transform")
        let result = fn?.call(withArguments: [code, fileName])
        if let exception = ctx.exception {
            throw FormatterError.syntax(exception.toString() ?? "TypeScript error")
        }
        guard let output = result?.toString() else { throw FormatterError.engine("TypeScript transpiler returned nothing.") }
        return output
    }

    // MARK: Syntax checking

    func checkSyntax(_ code: String, fileName: String) -> SyntaxIssue? {
        let language = CodeLanguage.detect(fileName: fileName)
        switch language {
        case .json:
            return Self.checkJSON(code)
        case .javascript:
            if Self.looksLikeModule(code) { return checkWithSucrase(code, fileName: fileName.replacingOccurrences(of: ".js", with: ".jsx")) }
            return Self.checkJavaScript(code, vm: vm)
        case .typescript:
            return checkWithSucrase(code, fileName: fileName)
        default:
            return nil
        }
    }

    private func checkWithSucrase(_ code: String, fileName: String) -> SyntaxIssue? {
        do {
            _ = try transpileTypeScript(code, fileName: fileName)
            return nil
        } catch let FormatterError.syntax(message) {
            return Self.issue(fromLocatedMessage: message)
        } catch {
            return nil
        }
    }

    static func looksLikeModule(_ code: String) -> Bool {
        code.range(of: #"(?m)^\s*(import\s|import\(|export\s)"#, options: .regularExpression) != nil
    }

    static func checkJavaScript(_ code: String, vm: JSVirtualMachine) -> SyntaxIssue? {
        guard let ctx = JSContext(virtualMachine: vm) else { return nil }
        let script = JSStringCreateWithCFString(code as CFString)
        defer { JSStringRelease(script) }
        var exception: JSValueRef?
        let ok = JSCheckScriptSyntax(ctx.jsGlobalContextRef, script, nil, 1, &exception)
        if ok { return nil }
        guard let exception, let value = JSValue(jsValueRef: exception, in: ctx) else {
            return SyntaxIssue(line: 1, column: nil, message: "Syntax error")
        }
        let line = value.objectForKeyedSubscript("line")?.toInt32() ?? 1
        let message = value.objectForKeyedSubscript("message")?.toString() ?? value.toString() ?? "Syntax error"
        return SyntaxIssue(line: Int(max(1, line)), column: nil, message: message)
    }

    /// Strict RFC 8259 validation (Foundation's parser tolerates e.g. trailing commas).
    static func checkJSON(_ code: String) -> SyntaxIssue? {
        var validator = StrictJSONValidator(Array(code.utf8))
        return validator.validate()
    }

    /// Parses messages such as "Unexpected token (3:14)".
    static func issue(fromLocatedMessage message: String) -> SyntaxIssue {
        if let m = message.range(of: #"\((\d+):(\d+)\)"#, options: .regularExpression) {
            let nums = message[m].split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            if nums.count == 2 { return SyntaxIssue(line: nums[0], column: nums[1] + 1, message: message) }
        }
        return SyntaxIssue(line: 1, column: nil, message: message)
    }
}

/// Minimal strict JSON validator that reports the line/column of the first error.
struct StrictJSONValidator {
    private let bytes: [UInt8]
    private var i = 0

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    struct Failure: Error { let offset: Int; let message: String }

    mutating func validate() -> SyntaxIssue? {
        do {
            skipWhitespace()
            if i >= bytes.count { return nil }
            try value(depth: 0)
            skipWhitespace()
            if i < bytes.count { throw Failure(offset: i, message: "Unexpected content after the JSON value") }
            return nil
        } catch let f as Failure {
            var line = 1, column = 1
            for b in bytes.prefix(f.offset) { if b == 10 { line += 1; column = 1 } else if b & 0xC0 != 0x80 { column += 1 } }
            return SyntaxIssue(line: line, column: column, message: "\(f.message) (line \(line), column \(column))")
        } catch {
            return nil
        }
    }

    private mutating func skipWhitespace() {
        while i < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[i]) { i += 1 }
    }

    private func describe(_ offset: Int) -> String {
        guard offset < bytes.count else { return "end of file" }
        return "“\(String(decoding: [bytes[offset]], as: UTF8.self))”"
    }

    private mutating func value(depth: Int) throws {
        guard depth < 512 else { throw Failure(offset: i, message: "Nesting is too deep") }
        skipWhitespace()
        guard i < bytes.count else { throw Failure(offset: i, message: "Unexpected end of file, expected a value") }
        switch bytes[i] {
        case UInt8(ascii: "{"):
            i += 1; skipWhitespace()
            if i < bytes.count, bytes[i] == UInt8(ascii: "}") { i += 1; return }
            while true {
                skipWhitespace()
                guard i < bytes.count, bytes[i] == UInt8(ascii: "\"") else {
                    throw Failure(offset: i, message: "Expected a property name in double quotes but found \(describe(i))")
                }
                try string()
                skipWhitespace()
                guard i < bytes.count, bytes[i] == UInt8(ascii: ":") else { throw Failure(offset: i, message: "Expected “:” but found \(describe(i))") }
                i += 1
                try value(depth: depth + 1)
                skipWhitespace()
                guard i < bytes.count else { throw Failure(offset: i, message: "Unterminated object") }
                if bytes[i] == UInt8(ascii: ",") { i += 1; continue }
                if bytes[i] == UInt8(ascii: "}") { i += 1; return }
                throw Failure(offset: i, message: "Expected “,” or “}” but found \(describe(i))")
            }
        case UInt8(ascii: "["):
            i += 1; skipWhitespace()
            if i < bytes.count, bytes[i] == UInt8(ascii: "]") { i += 1; return }
            while true {
                try value(depth: depth + 1)
                skipWhitespace()
                guard i < bytes.count else { throw Failure(offset: i, message: "Unterminated array") }
                if bytes[i] == UInt8(ascii: ",") {
                    i += 1; skipWhitespace()
                    if i < bytes.count, bytes[i] == UInt8(ascii: "]") { throw Failure(offset: i, message: "Trailing comma in array") }
                    continue
                }
                if bytes[i] == UInt8(ascii: "]") { i += 1; return }
                throw Failure(offset: i, message: "Expected “,” or “]” but found \(describe(i))")
            }
        case UInt8(ascii: "\""):
            try string()
        case UInt8(ascii: "t"): try literal("true")
        case UInt8(ascii: "f"): try literal("false")
        case UInt8(ascii: "n"): try literal("null")
        case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"):
            try number()
        case UInt8(ascii: "}"), UInt8(ascii: "]"):
            throw Failure(offset: i, message: "Trailing comma or missing value before \(describe(i))")
        default:
            throw Failure(offset: i, message: "Unexpected \(describe(i))")
        }
    }

    private mutating func literal(_ word: String) throws {
        let w = Array(word.utf8)
        guard i + w.count <= bytes.count, Array(bytes[i..<(i + w.count)]) == w else {
            throw Failure(offset: i, message: "Invalid literal, expected \(word)")
        }
        i += w.count
    }

    private mutating func string() throws {
        let start = i
        i += 1
        while i < bytes.count {
            let b = bytes[i]
            if b == UInt8(ascii: "\"") { i += 1; return }
            if b < 0x20 { throw Failure(offset: i, message: "Control character in string (use \\n for new lines)") }
            if b == UInt8(ascii: "\\") {
                i += 1
                guard i < bytes.count else { break }
                switch bytes[i] {
                case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"), UInt8(ascii: "b"), UInt8(ascii: "f"),
                     UInt8(ascii: "n"), UInt8(ascii: "r"), UInt8(ascii: "t"):
                    i += 1
                case UInt8(ascii: "u"):
                    let hex = bytes.dropFirst(i + 1).prefix(4)
                    guard hex.count == 4, hex.allSatisfy({ ($0 >= 48 && $0 <= 57) || ($0 | 0x20 >= 97 && $0 | 0x20 <= 102) }) else {
                        throw Failure(offset: i, message: "Invalid \\u escape")
                    }
                    i += 5
                default:
                    throw Failure(offset: i, message: "Invalid escape sequence")
                }
                continue
            }
            i += 1
        }
        throw Failure(offset: start, message: "Unterminated string")
    }

    private mutating func number() throws {
        let start = i
        func digits() -> Int { let s = i; while i < bytes.count, bytes[i] >= 48, bytes[i] <= 57 { i += 1 }; return i - s }
        if bytes[i] == UInt8(ascii: "-") { i += 1 }
        guard i < bytes.count else { throw Failure(offset: start, message: "Invalid number") }
        if bytes[i] == UInt8(ascii: "0") {
            i += 1
            if i < bytes.count, bytes[i] >= 48, bytes[i] <= 57 { throw Failure(offset: start, message: "Numbers can't have leading zeros") }
        } else if digits() == 0 {
            throw Failure(offset: start, message: "Invalid number")
        }
        if i < bytes.count, bytes[i] == UInt8(ascii: ".") {
            i += 1
            if digits() == 0 { throw Failure(offset: i, message: "Expected digits after the decimal point") }
        }
        if i < bytes.count, bytes[i] | 0x20 == UInt8(ascii: "e") {
            i += 1
            if i < bytes.count, bytes[i] == UInt8(ascii: "+") || bytes[i] == UInt8(ascii: "-") { i += 1 }
            if digits() == 0 { throw Failure(offset: i, message: "Expected digits in the exponent") }
        }
    }
}
