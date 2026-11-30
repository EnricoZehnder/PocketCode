import Foundation

/// Pure text-editing helpers (no UIKit) used by the editor. Kept separate so they are unit tested.
enum TextEditing {
    static let openers: [Character: Character] = ["(": ")", "[": "]", "{": "}"]
    static let closers: [Character: Character] = [")": "(", "]": "[", "}": "{"]
    static let voidHTMLElements: Set<String> = ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr", "!doctype"]

    struct NewlineEdit: Equatable {
        /// Text to insert in place of the selection.
        var text: String
        /// Cursor offset (UTF-16) from the start of the inserted text.
        var cursorOffset: Int
    }

    static func leadingWhitespace(_ line: Substring) -> String {
        String(line.prefix { $0 == " " || $0 == "\t" })
    }

    static func leadingWhitespace(_ line: String) -> String { leadingWhitespace(line[...]) }

    /// Computes what to insert when Return is pressed.
    /// - Parameters:
    ///   - linePrefix: text from the start of the current line up to the cursor.
    ///   - following: a few characters after the cursor (on the same line).
    static func newline(linePrefix: String, following: String, language: CodeLanguage, indentUnit: String) -> NewlineEdit {
        let base = leadingWhitespace(linePrefix)
        let trimmed = linePrefix.trimmingCharacters(in: .whitespaces)
        let last = trimmed.last
        let nextNonSpace = following.first { $0 != " " && $0 != "\t" }

        var increase = false
        var closerFollows = false
        if let last, let closer = openers[last] {
            increase = true
            closerFollows = nextNonSpace == closer
        } else if language.indentsAfterColon, last == ":" {
            increase = true
        } else if language == .html || language == .xml || language == .markdown || language == .php {
            if let tag = openTagName(endingLine: trimmed), !voidHTMLElements.contains(tag.lowercased()) {
                increase = true
                closerFollows = following.trimmingCharacters(in: .whitespaces).hasPrefix("</")
            }
        }

        if increase && closerFollows {
            let first = "\n" + base + indentUnit
            return NewlineEdit(text: first + "\n" + base, cursorOffset: first.utf16.count)
        }
        if increase {
            let text = "\n" + base + indentUnit
            return NewlineEdit(text: text, cursorOffset: text.utf16.count)
        }
        let text = "\n" + base
        return NewlineEdit(text: text, cursorOffset: text.utf16.count)
    }

    /// If `line` ends with an opening tag like `<div class="x">`, returns "div".
    static func openTagName(endingLine line: String) -> String? {
        guard line.hasSuffix(">"), !line.hasSuffix("/>"), !line.hasSuffix("-->"), !line.hasSuffix("?>") else { return nil }
        guard let open = line.range(of: "<", options: .backwards) else { return nil }
        let inner = line[line.index(after: open.lowerBound)...]
        if inner.hasPrefix("/") || inner.hasPrefix("!--") { return nil }
        let name = inner.prefix { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "!" || $0 == ":" }
        return name.isEmpty ? nil : String(name)
    }

    /// When a closing bracket is typed on a whitespace-only line, returns the outdented indentation.
    static func outdentedIndentation(linePrefix: String, typed: String, indentUnit: String) -> String? {
        guard typed.count == 1, let ch = typed.first, closers[ch] != nil else { return nil }
        guard !linePrefix.isEmpty, linePrefix.allSatisfy({ $0 == " " || $0 == "\t" }) else { return nil }
        if linePrefix.hasSuffix(indentUnit) { return String(linePrefix.dropLast(indentUnit.count)) }
        if linePrefix.hasSuffix("\t") { return String(linePrefix.dropLast()) }
        let spaces = min(linePrefix.count, indentUnit.count)
        return String(linePrefix.dropLast(spaces))
    }

    /// Finds the bracket matching the one at or just before `location` within `text`.
    /// Returns the UTF-16 offsets of both brackets.
    static func matchingBracket(in text: NSString, at location: Int, maxScan: Int = 20_000) -> (Int, Int)? {
        let length = text.length
        func char(_ i: Int) -> Character? {
            guard i >= 0, i < length else { return nil }
            guard let scalar = UnicodeScalar(text.character(at: i)) else { return nil }
            return Character(scalar)
        }
        var candidates: [Int] = []
        if location > 0 { candidates.append(location - 1) }
        if location < length { candidates.append(location) }
        for i in candidates {
            guard let c = char(i) else { continue }
            if let close = openers[c] {
                var depth = 0
                var j = i
                let end = min(length, i + maxScan)
                while j < end {
                    if let d = char(j) {
                        if d == c { depth += 1 } else if d == close { depth -= 1; if depth == 0 { return (i, j) } }
                    }
                    j += 1
                }
            } else if let open = closers[c] {
                var depth = 0
                var j = i
                let end = max(0, i - maxScan)
                while j >= end {
                    if let d = char(j) {
                        if d == c { depth += 1 } else if d == open { depth -= 1; if depth == 0 { return (j, i) } }
                    }
                    j -= 1
                }
            }
        }
        return nil
    }

    /// Identifier characters for autocomplete.
    static func isIdentifierChar(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "_" || c == "$" || c == "-"
    }

    /// The identifier being typed at the end of `linePrefix`.
    static func currentWordPrefix(_ linePrefix: String, language: CodeLanguage) -> String {
        let allowHyphen = language == .css || language == .html
        var word = ""
        for c in linePrefix.reversed() {
            if c.isLetter || c.isNumber || c == "_" || c == "$" || (allowHyphen && c == "-") { word.insert(c, at: word.startIndex) } else { break }
        }
        if let first = word.first, first.isNumber { return "" }
        return word
    }

    /// Collects identifiers from source text for autocomplete.
    static func identifiers(in text: String, limit: Int = 4000) -> Set<String> {
        var result = Set<String>()
        var current = ""
        for c in text {
            if c.isLetter || c.isNumber || c == "_" || c == "$" || c == "-" {
                current.append(c)
            } else {
                if current.count >= 3, current.count <= 40, !(current.first?.isNumber ?? true), !current.hasPrefix("-") { result.insert(current) }
                current = ""
                if result.count >= limit { break }
            }
        }
        if current.count >= 3, !(current.first?.isNumber ?? true) { result.insert(current) }
        return result
    }

    static func suggestions(prefix: String, keywords: [String], identifiers: Set<String>, limit: Int = 8) -> [String] {
        guard prefix.count >= 2 else { return [] }
        let lower = prefix.lowercased()
        var seen = Set<String>()
        var out: [String] = []
        for word in keywords + identifiers.sorted() {
            guard word != prefix, word.lowercased().hasPrefix(lower), seen.insert(word).inserted else { continue }
            out.append(word)
            if out.count >= limit { break }
        }
        // Prefer case-sensitive matches and shorter words.
        return out.sorted { a, b in
            let pa = a.hasPrefix(prefix), pb = b.hasPrefix(prefix)
            if pa != pb { return pa }
            return a.count < b.count
        }
    }

    /// Toggles line comments for the given lines. Returns the new text for those lines.
    static func toggleLineComment(lines: [String], token: String) -> [String] {
        let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let allCommented = !nonEmpty.isEmpty && nonEmpty.allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix(token) }
        let minIndent = nonEmpty.map { leadingWhitespace($0).count }.min() ?? 0
        return lines.map { line in
            if line.trimmingCharacters(in: .whitespaces).isEmpty { return line }
            if allCommented {
                guard let r = line.range(of: token) else { return line }
                var result = line
                result.removeSubrange(r)
                if result[r.lowerBound...].hasPrefix(" ") { result.remove(at: r.lowerBound) }
                return result
            }
            let idx = line.index(line.startIndex, offsetBy: minIndent)
            return String(line[..<idx]) + token + " " + String(line[idx...])
        }
    }

    /// Re-indents a formatted fragment so it sits at `indent` (used for "format selection").
    static func reindent(_ text: String, to indent: String) -> String {
        let lines = text.components(separatedBy: "\n")
        return lines.enumerated().map { i, line in
            if line.isEmpty { return line }
            return i == 0 ? line : indent + line
        }.joined(separator: "\n")
    }

    /// Converts leading indentation of every line to the configured style.
    static func normalizeIndentation(_ text: String, tabSize: Int, useSpaces: Bool) -> String {
        let unit = useSpaces ? String(repeating: " ", count: tabSize) : "\t"
        return text.components(separatedBy: "\n").map { line in
            let ws = leadingWhitespace(line)
            guard !ws.isEmpty else { return line }
            var width = 0
            for c in ws { width += c == "\t" ? tabSize : 1 }
            let levels = width / max(1, tabSize)
            let remainder = width % max(1, tabSize)
            let indent = String(repeating: unit, count: levels) + String(repeating: " ", count: remainder)
            return indent + line.dropFirst(ws.count)
        }.joined(separator: "\n")
    }
}
