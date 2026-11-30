import XCTest
@testable import PocketCode

final class LanguageAndEditingTests: XCTestCase {
    func testLanguageDetection() {
        XCTAssertEqual(CodeLanguage.detect(fileName: "index.html"), .html)
        XCTAssertEqual(CodeLanguage.detect(fileName: "style.scss"), .css)
        XCTAssertEqual(CodeLanguage.detect(fileName: "app.tsx"), .typescript)
        XCTAssertEqual(CodeLanguage.detect(fileName: "main.py"), .python)
        XCTAssertEqual(CodeLanguage.detect(fileName: "Program.cs"), .csharp)
        XCTAssertEqual(CodeLanguage.detect(fileName: "query.SQL"), .sql)
        XCTAssertEqual(CodeLanguage.detect(fileName: "build.sh"), .shell)
        XCTAssertEqual(CodeLanguage.detect(fileName: "Makefile"), .shell)
        XCTAssertEqual(CodeLanguage.detect(fileName: "notes.unknown"), .plainText)
        XCTAssertEqual(CodeLanguage.python.execution, .editOnly)
        XCTAssertEqual(CodeLanguage.javascript.execution, .runnable)
    }

    func testNewlineIndentsAfterBrace() {
        let edit = TextEditing.newline(linePrefix: "  function f() {", following: "}", language: .javascript, indentUnit: "  ")
        XCTAssertEqual(edit.text, "\n    \n  ")
        XCTAssertEqual(edit.cursorOffset, 5)
    }

    func testNewlineKeepsIndentation() {
        let edit = TextEditing.newline(linePrefix: "    let x = 1;", following: "", language: .javascript, indentUnit: "  ")
        XCTAssertEqual(edit.text, "\n    ")
    }

    func testNewlinePythonColon() {
        let edit = TextEditing.newline(linePrefix: "def main():", following: "", language: .python, indentUnit: "    ")
        XCTAssertEqual(edit.text, "\n    ")
    }

    func testNewlineBetweenHTMLTags() {
        let edit = TextEditing.newline(linePrefix: "<div class=\"a\">", following: "</div>", language: .html, indentUnit: "  ")
        XCTAssertEqual(edit.text, "\n  \n")
        let void = TextEditing.newline(linePrefix: "<img src=\"x.png\">", following: "", language: .html, indentUnit: "  ")
        XCTAssertEqual(void.text, "\n")
    }

    func testOutdentOnClosingBrace() {
        XCTAssertEqual(TextEditing.outdentedIndentation(linePrefix: "    ", typed: "}", indentUnit: "  "), "  ")
        XCTAssertNil(TextEditing.outdentedIndentation(linePrefix: "  x", typed: "}", indentUnit: "  "))
        XCTAssertNil(TextEditing.outdentedIndentation(linePrefix: "  ", typed: "a", indentUnit: "  "))
    }

    func testBracketMatching() {
        let text = "function f(a) { return [1, (2)]; }" as NSString
        let open = text.range(of: "{").location
        let close = text.range(of: "}", options: .backwards).location
        let match = TextEditing.matchingBracket(in: text, at: open)
        XCTAssertEqual(match?.0, open)
        XCTAssertEqual(match?.1, close)
        let fromClose = TextEditing.matchingBracket(in: text, at: close + 1)
        XCTAssertEqual(fromClose?.0, open)
    }

    func testToggleLineComment() {
        let commented = TextEditing.toggleLineComment(lines: ["  let a = 1", "  let b = 2"], token: "//")
        XCTAssertEqual(commented, ["  // let a = 1", "  // let b = 2"])
        XCTAssertEqual(TextEditing.toggleLineComment(lines: commented, token: "//"), ["  let a = 1", "  let b = 2"])
    }

    func testNormalizeIndentation() {
        let input = "a\n\tb\n        c"
        XCTAssertEqual(TextEditing.normalizeIndentation(input, tabSize: 4, useSpaces: true), "a\n    b\n        c")
        XCTAssertEqual(TextEditing.normalizeIndentation(input, tabSize: 4, useSpaces: false), "a\n\tb\n\t\tc")
    }

    func testAutocompleteSuggestions() {
        let ids = TextEditing.identifiers(in: "const counterValue = 1; counterValue++; let count = 2;")
        XCTAssertTrue(ids.contains("counterValue"))
        let list = TextEditing.suggestions(prefix: "cou", keywords: ["console"], identifiers: ids)
        XCTAssertTrue(list.contains("counterValue"))
        XCTAssertTrue(list.contains("count"))
        XCTAssertEqual(TextEditing.currentWordPrefix("  let x = docum", language: .javascript), "docum")
        XCTAssertEqual(TextEditing.currentWordPrefix("  bac", language: .css), "bac")
    }
}
