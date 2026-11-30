import SwiftUI
import UIKit
@preconcurrency import Runestone

enum EditorThemeID: String, Codable, CaseIterable, Identifiable, Sendable {
    case midnight, graphite, fjord, ember, oled, daylight, paper
    var id: String { rawValue }
    var label: String {
        switch self {
        case .midnight: "Midnight"
        case .graphite: "Graphite"
        case .fjord: "Fjord"
        case .ember: "Ember"
        case .oled: "True Black"
        case .daylight: "Daylight"
        case .paper: "Paper"
        }
    }
    var isDark: Bool { !(self == .daylight || self == .paper) }
    var palette: EditorPalette { EditorPalette.palette(for: self) }
}

/// Colours for the code editor. Hex values are chosen for WCAG-friendly contrast on each background.
struct EditorPalette: Sendable {
    var background: UInt32
    var foreground: UInt32
    var gutter: UInt32
    var lineNumber: UInt32
    var currentLine: UInt32
    var currentLineNumber: UInt32
    var invisible: UInt32
    var keyword: UInt32
    var string: UInt32
    var comment: UInt32
    var number: UInt32
    var function: UInt32
    var type: UInt32
    var property: UInt32
    var tag: UInt32
    var attribute: UInt32
    var operatorColor: UInt32
    var punctuation: UInt32
    var constant: UInt32
    var variableBuiltin: UInt32
    var bracketMatch: UInt32
    var findMatch: UInt32

    static func palette(for id: EditorThemeID) -> EditorPalette {
        switch id {
        case .midnight:
            EditorPalette(background: 0x0D1117, foreground: 0xD6DEEB, gutter: 0x0D1117, lineNumber: 0x4B5568, currentLine: 0x161D29,
                          currentLineNumber: 0xC9D1E3, invisible: 0x2E3646, keyword: 0xC792EA, string: 0xA5D6A7, comment: 0x6A7891,
                          number: 0xF78C6C, function: 0x82AAFF, type: 0xFFCB6B, property: 0x80CBC4, tag: 0x7FB4FF, attribute: 0xFFCB8B,
                          operatorColor: 0x89DDFF, punctuation: 0x8D97AD, constant: 0xFF9E80, variableBuiltin: 0xF07178,
                          bracketMatch: 0x3B4A6B, findMatch: 0x5A4A1E)
        case .graphite:
            EditorPalette(background: 0x1C1C1E, foreground: 0xE5E5E7, gutter: 0x1C1C1E, lineNumber: 0x5C5C62, currentLine: 0x26262A,
                          currentLineNumber: 0xD0D0D4, invisible: 0x3A3A3E, keyword: 0xFF7AB2, string: 0xFF8170, comment: 0x7F8C98,
                          number: 0xD9C97C, function: 0x67B7A4, type: 0x5DD8FF, property: 0xA167E6, tag: 0x5DD8FF, attribute: 0xD0A8FF,
                          operatorColor: 0xE5E5E7, punctuation: 0xA1A1A6, constant: 0xD9C97C, variableBuiltin: 0xFF7AB2,
                          bracketMatch: 0x3E4A5E, findMatch: 0x5C4D1A)
        case .fjord:
            EditorPalette(background: 0x232831, foreground: 0xD8DEE9, gutter: 0x232831, lineNumber: 0x4C566A, currentLine: 0x2C3340,
                          currentLineNumber: 0xD8DEE9, invisible: 0x3B4252, keyword: 0x81A1C1, string: 0xA3BE8C, comment: 0x7B88A1,
                          number: 0xB48EAD, function: 0x88C0D0, type: 0x8FBCBB, property: 0xD8DEE9, tag: 0x81A1C1, attribute: 0x8FBCBB,
                          operatorColor: 0x81A1C1, punctuation: 0xA0A9BA, constant: 0xB48EAD, variableBuiltin: 0x81A1C1,
                          bracketMatch: 0x434C5E, findMatch: 0x5E5A3A)
        case .ember:
            EditorPalette(background: 0x1A1512, foreground: 0xEBDBC7, gutter: 0x1A1512, lineNumber: 0x5E5047, currentLine: 0x241D19,
                          currentLineNumber: 0xEBDBC7, invisible: 0x3A302A, keyword: 0xFB7F5A, string: 0xB8BB26, comment: 0x8A7B6E,
                          number: 0xD3869B, function: 0xFABD2F, type: 0x83A598, property: 0x8EC07C, tag: 0xFB7F5A, attribute: 0xFABD2F,
                          operatorColor: 0xFE8019, punctuation: 0xA89984, constant: 0xD3869B, variableBuiltin: 0xFB4934,
                          bracketMatch: 0x4A3A30, findMatch: 0x5C4A10)
        case .oled:
            EditorPalette(background: 0x000000, foreground: 0xE3E6EB, gutter: 0x000000, lineNumber: 0x41454D, currentLine: 0x0E1014,
                          currentLineNumber: 0xE3E6EB, invisible: 0x2A2D33, keyword: 0xB69CFF, string: 0x9FE29B, comment: 0x6B7280,
                          number: 0xFFA270, function: 0x7CC4FF, type: 0xFFD479, property: 0x79E0D2, tag: 0x7CC4FF, attribute: 0xFFD479,
                          operatorColor: 0x9AD9FF, punctuation: 0x8A909C, constant: 0xFFA270, variableBuiltin: 0xFF7B8B,
                          bracketMatch: 0x2B3450, findMatch: 0x4D4114)
        case .daylight:
            EditorPalette(background: 0xFFFFFF, foreground: 0x1F2328, gutter: 0xFFFFFF, lineNumber: 0x9AA1AB, currentLine: 0xF3F6FA,
                          currentLineNumber: 0x1F2328, invisible: 0xD0D7DE, keyword: 0xCF222E, string: 0x0A3069, comment: 0x6E7781,
                          number: 0x0550AE, function: 0x8250DF, type: 0x953800, property: 0x0550AE, tag: 0x116329, attribute: 0x0550AE,
                          operatorColor: 0xCF222E, punctuation: 0x57606A, constant: 0x0550AE, variableBuiltin: 0x953800,
                          bracketMatch: 0xD8E4F8, findMatch: 0xFFF1A8)
        case .paper:
            EditorPalette(background: 0xFBF8F1, foreground: 0x3B3A36, gutter: 0xFBF8F1, lineNumber: 0xA8A294, currentLine: 0xF2EDE1,
                          currentLineNumber: 0x3B3A36, invisible: 0xDDD6C6, keyword: 0x8B3FA8, string: 0x4D7A2A, comment: 0x8F8A7C,
                          number: 0xB35C00, function: 0x2F64B5, type: 0xA0522D, property: 0x2C7A7A, tag: 0x2F64B5, attribute: 0xA0522D,
                          operatorColor: 0x8B3FA8, punctuation: 0x6F6A5E, constant: 0xB35C00, variableBuiltin: 0xC0392B,
                          bracketMatch: 0xE4DCC6, findMatch: 0xF7E08A)
        }
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

enum EditorFonts {
    static func font(_ family: EditorFontFamily, size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        switch family {
        case .sfMono: return UIFont.monospacedSystemFont(ofSize: size, weight: weight)
        case .menlo: return UIFont(name: weight == .bold ? "Menlo-Bold" : "Menlo-Regular", size: size) ?? .monospacedSystemFont(ofSize: size, weight: weight)
        case .courier: return UIFont(name: weight == .bold ? "CourierNewPS-BoldMT" : "CourierNewPSMT", size: size) ?? .monospacedSystemFont(ofSize: size, weight: weight)
        }
    }
}

/// Runestone theme built from an `EditorPalette`. Tree-sitter capture names (e.g. "keyword.function",
/// "string.special") are mapped by prefix.
final class CodeTheme: Runestone.Theme {
    let palette: EditorPalette
    let font: UIFont
    let textColor: UIColor
    let gutterBackgroundColor: UIColor
    let gutterHairlineColor: UIColor
    let gutterHairlineWidth: CGFloat = 0.5
    let lineNumberColor: UIColor
    let lineNumberFont: UIFont
    let selectedLineBackgroundColor: UIColor
    let selectedLinesLineNumberColor: UIColor
    let selectedLinesGutterBackgroundColor: UIColor
    let invisibleCharactersColor: UIColor
    let pageGuideHairlineColor: UIColor
    let pageGuideHairlineWidth: CGFloat = 1
    let pageGuideBackgroundColor: UIColor
    let markedTextBackgroundColor: UIColor
    let markedTextBackgroundCornerRadius: CGFloat = 4
    let bracketMatchColor: UIColor
    let findMatchColor: UIColor
    let errorLineColor: UIColor

    init(id: EditorThemeID, family: EditorFontFamily, size: CGFloat) {
        let p = id.palette
        palette = p
        font = EditorFonts.font(family, size: size)
        textColor = UIColor(hex: p.foreground)
        gutterBackgroundColor = UIColor(hex: p.gutter)
        gutterHairlineColor = UIColor(hex: p.invisible, alpha: 0.6)
        lineNumberColor = UIColor(hex: p.lineNumber)
        lineNumberFont = EditorFonts.font(family, size: max(9, size - 2))
        selectedLineBackgroundColor = UIColor(hex: p.currentLine)
        selectedLinesLineNumberColor = UIColor(hex: p.currentLineNumber)
        selectedLinesGutterBackgroundColor = UIColor(hex: p.currentLine)
        invisibleCharactersColor = UIColor(hex: p.invisible)
        pageGuideHairlineColor = UIColor(hex: p.invisible)
        pageGuideBackgroundColor = UIColor(hex: p.currentLine, alpha: 0.4)
        markedTextBackgroundColor = UIColor(hex: p.bracketMatch)
        bracketMatchColor = UIColor(hex: p.bracketMatch)
        findMatchColor = UIColor(hex: p.findMatch)
        errorLineColor = UIColor(red: 0.9, green: 0.25, blue: 0.3, alpha: id.isDark ? 0.22 : 0.15)
    }

    func textColor(for highlightName: String) -> UIColor? {
        guard let hex = Self.hex(for: highlightName, palette: palette) else { return nil }
        return UIColor(hex: hex)
    }

    func fontTraits(for highlightName: String) -> FontTraits {
        if highlightName.hasPrefix("comment") || highlightName.hasPrefix("text.emphasis") || highlightName.hasPrefix("markup.italic") { return .italic }
        if highlightName.hasPrefix("text.title") || highlightName.hasPrefix("text.strong") || highlightName.hasPrefix("markup.heading") || highlightName.hasPrefix("markup.bold") { return .bold }
        return []
    }

    static func hex(for name: String, palette p: EditorPalette) -> UInt32? {
        func has(_ prefix: String) -> Bool { name == prefix || name.hasPrefix(prefix + ".") }
        if has("comment") { return p.comment }
        if has("variable.builtin") || has("variable.language") { return p.variableBuiltin }
        if has("keyword") || has("include") || has("conditional") || has("repeat") || has("exception") || has("storageclass") { return p.keyword }
        if has("string.special") || has("escape") || has("string.escape") || has("string.regex") { return p.constant }
        if has("string") || has("character") || has("text.literal") || has("markup.raw") { return p.string }
        if has("number") || has("float") || has("constant.numeric") { return p.number }
        if has("boolean") || has("constant.builtin") || has("constant") { return p.constant }
        if has("function") || has("method") || has("constructor") { return p.function }
        if has("type") || has("namespace") || has("module") { return p.type }
        if has("tag") { return p.tag }
        if has("attribute") || has("label") || has("decorator") { return p.attribute }
        if has("property") || has("field") || has("variable.member") || has("variable.other.member") { return p.property }
        if has("variable.parameter") || has("parameter") { return p.variableBuiltin }
        if has("operator") { return p.operatorColor }
        if has("punctuation") { return p.punctuation }
        if has("text.title") || has("markup.heading") { return p.keyword }
        if has("text.uri") || has("text.reference") || has("markup.link") { return p.function }
        if has("embedded") { return p.foreground }
        return nil
    }
}
