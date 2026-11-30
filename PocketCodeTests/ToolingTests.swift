import XCTest
@testable import PocketCode

final class ToolingTests: XCTestCase {
    func testPrettierFormatsJavaScript() async throws {
        let out = try await JSToolbox.shared.format("function f( a ){return a+1}", fileName: "a.js", tabWidth: 2, useTabs: false)
        XCTAssertEqual(out, "function f(a) {\n  return a + 1;\n}\n")
    }

    func testPrettierFormatsCSSHTMLAndJSON() async throws {
        let css = try await JSToolbox.shared.format("a{color:red;margin:0}", fileName: "s.css", tabWidth: 4, useTabs: false)
        XCTAssertEqual(css, "a {\n    color: red;\n    margin: 0;\n}\n")
        let json = try await JSToolbox.shared.format(#"{"a":1,"b":[1,2]}"#, fileName: "d.json", tabWidth: 2, useTabs: false)
        XCTAssertEqual(json, "{ \"a\": 1, \"b\": [1, 2] }\n")
        let html = try await JSToolbox.shared.format("<div><p>hi</p><span>x</span></div>", fileName: "i.html", tabWidth: 2, useTabs: false)
        XCTAssertTrue(html.contains("\n  <p>hi</p>\n"), html)
    }

    func testPrettierReportsSyntaxErrors() async {
        do {
            _ = try await JSToolbox.shared.format("function (", fileName: "a.js", tabWidth: 2, useTabs: false)
            XCTFail("expected a syntax error")
        } catch let error as FormatterError {
            if case .syntax = error {} else { XCTFail("\(error)") }
        } catch { XCTFail("\(error)") }
    }

    func testUnsupportedLanguageIsHonest() async {
        do {
            _ = try await JSToolbox.shared.format("print(1)", fileName: "a.py", tabWidth: 4, useTabs: false)
            XCTFail("Python formatting isn't supported")
        } catch let error as FormatterError {
            XCTAssertEqual(error, .unsupported("Python"))
        } catch { XCTFail("\(error)") }
    }

    func testTypeScriptTranspile() async throws {
        let js = try await JSToolbox.shared.transpileTypeScript("const x: number = 1; interface A { a: string }", fileName: "a.ts")
        XCTAssertFalse(js.contains(": number"))
        XCTAssertFalse(js.contains("interface"))
    }

    func testSyntaxChecks() async {
        let jsIssue = await JSToolbox.shared.checkSyntax("let a = 1;\nlet b = ;\n", fileName: "a.js")
        XCTAssertEqual(jsIssue?.line, 2)
        let ok = await JSToolbox.shared.checkSyntax("const a = () => 1;", fileName: "a.js")
        XCTAssertNil(ok)
        let jsonIssue = await JSToolbox.shared.checkSyntax("{\n  \"a\": 1,\n}", fileName: "a.json")
        XCTAssertNotNil(jsonIssue)
    }

    func testStrictJSONValidator() {
        XCTAssertNil(JSToolbox.checkJSON(#"{"a": [1, 2.5e3, -0.1, true, null, "x\n\u00e9"], "b": {}}"#))
        XCTAssertEqual(JSToolbox.checkJSON("{\n  \"a\": 1,\n}")?.line, 3)
        XCTAssertEqual(JSToolbox.checkJSON("[1, 2,]")?.line, 1)
        XCTAssertNotNil(JSToolbox.checkJSON("{'a': 1}"))
        XCTAssertNotNil(JSToolbox.checkJSON("[01]"))
        XCTAssertNotNil(JSToolbox.checkJSON(#"{"a": 1} x"#))
        XCTAssertNil(JSToolbox.checkJSON("   "))
    }

    func testJSRunnerCapturesConsoleAndErrors() async {
        let result = await JSRunner.run("console.log('a', 1, {b: 2}); setTimeout(() => console.warn('later'), 10); console.info([1,2].map(x => x * 2))", fileName: "t.js")
        XCTAssertNil(result.error)
        XCTAssertEqual(result.messages.map(\.level), [.log, .info, .warn])
        XCTAssertTrue(result.messages[0].text.hasPrefix("a 1"))
        let failing = await JSRunner.run("let x = 1;\nnull.foo;", fileName: "t.js")
        XCTAssertNotNil(failing.error)
        XCTAssertEqual(failing.error?.line, 2)
    }
}
