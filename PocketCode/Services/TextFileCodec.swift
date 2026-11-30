import Foundation

/// Result of decoding a text file from disk.
struct DecodedText: Sendable {
    var text: String
    var encoding: String.Encoding
    var hasBOM: Bool
    var lineEnding: LineEndingStyle
}

enum LineEndingStyle: String, Sendable, CaseIterable {
    case lf = "LF", crlf = "CRLF", cr = "CR"

    var characters: String {
        switch self {
        case .lf: "\n"
        case .crlf: "\r\n"
        case .cr: "\r"
        }
    }

    static func detect(in text: String) -> LineEndingStyle {
        // Inspect only the beginning; mixed line endings are normalised to the first style seen.
        let sample = text.utf8.prefix(64 * 1024)
        var previousCR = false
        for byte in sample {
            if byte == 0x0A { return previousCR ? .crlf : .lf }
            if previousCR { return .cr }
            previousCR = byte == 0x0D
        }
        return previousCR ? .cr : .lf
    }
}

/// Detects text encodings, rejects binary files and converts text back to bytes when saving.
enum TextFileCodec {
    static func isProbablyBinary(_ data: Data) -> Bool {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return false } // UTF-16 BOM
        let sample = data.prefix(8192)
        if sample.isEmpty { return false }
        var control = 0
        for byte in sample {
            if byte == 0 { return true }
            if byte < 0x09 || (byte > 0x0D && byte < 0x20) { control += 1 }
        }
        return Double(control) / Double(sample.count) > 0.1
    }

    static func decode(_ data: Data, fileName: String, fallback: String.Encoding) throws -> DecodedText {
        if data.isEmpty { return DecodedText(text: "", encoding: .utf8, hasBOM: false, lineEnding: .lf) }
        if isProbablyBinary(data) { throw FileError.binaryFile(fileName) }

        // Byte order marks are authoritative.
        if data.starts(with: [0xEF, 0xBB, 0xBF]), let s = String(data: data.dropFirst(3), encoding: .utf8) {
            return make(s, .utf8, bom: true)
        }
        if data.starts(with: [0xFF, 0xFE]), let s = String(data: data.dropFirst(2), encoding: .utf16LittleEndian) {
            return make(s, .utf16LittleEndian, bom: true)
        }
        if data.starts(with: [0xFE, 0xFF]), let s = String(data: data.dropFirst(2), encoding: .utf16BigEndian) {
            return make(s, .utf16BigEndian, bom: true)
        }
        // Strict UTF-8 is by far the most common encoding for source code.
        if let s = String(data: data, encoding: .utf8) { return make(s, .utf8, bom: false) }

        // Let Foundation guess, preferring the user's default encoding.
        var converted: NSString?
        var lossy: ObjCBool = false
        let raw = NSString.stringEncoding(for: data,
                                          encodingOptions: [.suggestedEncodingsKey: [fallback.rawValue, String.Encoding.windowsCP1252.rawValue, String.Encoding.isoLatin1.rawValue],
                                                            .allowLossyKey: false],
                                          convertedString: &converted, usedLossyConversion: &lossy)
        if raw != 0, let converted, !lossy.boolValue {
            return make(converted as String, String.Encoding(rawValue: raw), bom: false)
        }
        if let s = String(data: data, encoding: fallback) { return make(s, fallback, bom: false) }
        // Windows-1252 maps nearly every byte, making it the last resort before giving up.
        if let s = String(data: data, encoding: .windowsCP1252) { return make(s, .windowsCP1252, bom: false) }
        throw FileError.undecodable(fileName)
    }

    private static func make(_ s: String, _ e: String.Encoding, bom: Bool) -> DecodedText {
        DecodedText(text: s, encoding: e, hasBOM: bom, lineEnding: LineEndingStyle.detect(in: s))
    }

    static func encode(_ text: String, encoding: String.Encoding, bom: Bool, fileName: String) throws -> Data {
        guard var data = text.data(using: encoding, allowLossyConversion: false) else {
            throw FileError.writeFailed(fileName, "Some characters can't be represented in \(encodingName(encoding)). Change the file encoding to UTF-8.")
        }
        if bom {
            switch encoding {
            case .utf8: data.insert(contentsOf: [0xEF, 0xBB, 0xBF], at: 0)
            case .utf16LittleEndian: data.insert(contentsOf: [0xFF, 0xFE], at: 0)
            case .utf16BigEndian: data.insert(contentsOf: [0xFE, 0xFF], at: 0)
            default: break
            }
        }
        return data
    }

    static func read(url: URL, fallback: String.Encoding) throws -> DecodedText {
        guard FileManager.default.fileExists(atPath: url.path) else { throw FileError.notFound(url.lastPathComponent) }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return try decode(data, fileName: url.lastPathComponent, fallback: fallback)
    }

    static func write(_ text: String, to url: URL, encoding: String.Encoding, bom: Bool) throws {
        let data = try encode(text, encoding: encoding, bom: bom, fileName: url.lastPathComponent)
        do {
            try data.write(to: url, options: .atomic)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError {
            throw FileError.insufficientStorage
        } catch {
            throw FileError.writeFailed(url.lastPathComponent, error.localizedDescription)
        }
    }

    static func encodingName(_ e: String.Encoding) -> String {
        switch e {
        case .utf8: "UTF-8"
        case .utf16, .utf16LittleEndian, .utf16BigEndian: "UTF-16"
        case .isoLatin1: "ISO Latin 1"
        case .windowsCP1252: "Windows-1252"
        case .ascii: "ASCII"
        case .macOSRoman: "Mac Roman"
        case .shiftJIS: "Shift JIS"
        case .japaneseEUC: "EUC-JP"
        default: String.localizedName(of: e)
        }
    }
}
