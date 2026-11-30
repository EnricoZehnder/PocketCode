import XCTest
@testable import PocketCode

final class FileAndCodecTests: XCTestCase {
    func testUTF8AndBOM() throws {
        let plain = try TextFileCodec.decode(Data("héllo\n".utf8), fileName: "a.txt", fallback: .utf8)
        XCTAssertEqual(plain.text, "héllo\n")
        XCTAssertEqual(plain.encoding, .utf8)
        XCTAssertFalse(plain.hasBOM)

        let bom = try TextFileCodec.decode(Data([0xEF, 0xBB, 0xBF]) + Data("x".utf8), fileName: "b.txt", fallback: .utf8)
        XCTAssertEqual(bom.text, "x")
        XCTAssertTrue(bom.hasBOM)
        let roundTrip = try TextFileCodec.encode(bom.text, encoding: bom.encoding, bom: true, fileName: "b.txt")
        XCTAssertEqual(Array(roundTrip.prefix(3)), [0xEF, 0xBB, 0xBF])
    }

    func testLegacyEncodingDetection() throws {
        let latin = "café crème".data(using: .isoLatin1)!
        let decoded = try TextFileCodec.decode(latin, fileName: "c.txt", fallback: .isoLatin1)
        XCTAssertEqual(decoded.text, "café crème")
        XCTAssertNotEqual(decoded.encoding, .utf8)
    }

    func testBinaryRejected() {
        XCTAssertThrowsError(try TextFileCodec.decode(Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0x01]), fileName: "x.png", fallback: .utf8)) { error in
            XCTAssertEqual(error as? FileError, .binaryFile("x.png"))
        }
    }

    func testLineEndingDetection() {
        XCTAssertEqual(LineEndingStyle.detect(in: "a\r\nb"), .crlf)
        XCTAssertEqual(LineEndingStyle.detect(in: "a\nb"), .lf)
        XCTAssertEqual(LineEndingStyle.detect(in: "a\rb"), .cr)
    }

    func testFileOperations() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = try FileService.createFile(named: "a.js", in: dir, contents: "x")
        XCTAssertThrowsError(try FileService.createFile(named: "a.js", in: dir))
        XCTAssertThrowsError(try FileService.createFile(named: "bad/name", in: dir))
        let folder = try FileService.createFolder(named: "src", in: dir)
        let copy = try FileService.duplicate(file)
        XCTAssertEqual(copy.lastPathComponent, "a copy.js")
        let moved = try FileService.move(copy, into: folder)
        XCTAssertTrue(FileManager.default.fileExists(atPath: moved.path))
        XCTAssertThrowsError(try FileService.move(folder, into: folder)) { XCTAssertEqual($0 as? FileError, .moveIntoSelf) }
        let renamed = try FileService.rename(file, to: "b.js")
        XCTAssertEqual(renamed.lastPathComponent, "b.js")
        let listing = try FileService.list(directory: dir, showHidden: false)
        XCTAssertEqual(listing.first?.name, "src", "folders sort first")
        XCTAssertEqual(FileService.mimeType(for: URL(fileURLWithPath: "/x/a.css")), "text/css")
    }

    func testGitBlobSHA() {
        // `printf 'hello\n' | git hash-object --stdin`
        XCTAssertEqual(GitHubClient.gitBlobSHA(Data("hello\n".utf8)), "ce013625030ba8dba906f756967f9e9ca394464a")
    }

    func testLineDiff() {
        let lines = LineDiff.diff(old: "a\nb\nc", new: "a\nB\nc\nd")
        XCTAssertEqual(lines, [.same("a", old: 1, new: 1), .removed("b", old: 2), .added("B", new: 2), .same("c", old: 3, new: 3), .added("d", new: 4)])
        XCTAssertEqual(LineDiff.hunks(lines).count, 1)
    }

    func testSettingsDecodingIsTolerant() throws {
        var s = AppSettings()
        s.fontSize = 17
        s.editorTheme = .paper
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: data), s)
        let partial = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"fontSize": 20, "unknownKey": 1}"#.utf8))
        XCTAssertEqual(partial.fontSize, 20)
        XCTAssertEqual(partial.tabSize, AppSettings().tabSize)
    }
}
