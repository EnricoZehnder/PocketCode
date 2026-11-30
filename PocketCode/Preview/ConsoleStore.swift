import Foundation
import Observation

enum ConsoleLevel: String, CaseIterable, Identifiable, Codable, Sendable {
    case log, info, warn, error, debug, system
    var id: String { rawValue }
    var label: String {
        switch self {
        case .log: "Log"
        case .info: "Info"
        case .warn: "Warnings"
        case .error: "Errors"
        case .debug: "Debug"
        case .system: "PocketCode"
        }
    }
    var symbol: String {
        switch self {
        case .log: "text.alignleft"
        case .info: "info.circle"
        case .warn: "exclamationmark.triangle"
        case .error: "xmark.octagon"
        case .debug: "ant"
        case .system: "gearshape"
        }
    }
}

struct ConsoleEntry: Identifiable, Equatable, Sendable {
    let id = UUID()
    let date: Date
    let level: ConsoleLevel
    let message: String
    /// Source location (file:line:column) when known.
    let source: String?
    /// Stack trace or additional details for errors.
    let details: String?
    /// Origin: "preview" or "runner".
    let origin: String
}

/// Messages captured from the preview's WKWebView (via a script message bridge) and from the
/// on-device JavaScript runner.
@MainActor
@Observable
final class ConsoleStore {
    private(set) var entries: [ConsoleEntry] = []
    var enabledLevels: Set<ConsoleLevel> = Set(ConsoleLevel.allCases)
    var searchText = ""
    var maxEntries = 1000
    /// Increments whenever an error arrives; used to badge the console button.
    private(set) var unseenErrors = 0

    func add(_ level: ConsoleLevel, _ message: String, source: String? = nil, details: String? = nil, origin: String = "preview") {
        entries.append(ConsoleEntry(date: .now, level: level, message: message, source: source, details: details, origin: origin))
        if entries.count > maxEntries { entries.removeFirst(entries.count - maxEntries) }
        if level == .error { unseenErrors += 1 }
    }

    func clear() {
        entries.removeAll()
        unseenErrors = 0
    }

    func markSeen() { unseenErrors = 0 }

    var filtered: [ConsoleEntry] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        return entries.filter { entry in
            enabledLevels.contains(entry.level) &&
                (query.isEmpty || entry.message.localizedCaseInsensitiveContains(query) || (entry.source?.localizedCaseInsensitiveContains(query) ?? false))
        }
    }

    func count(of level: ConsoleLevel) -> Int { entries.lazy.filter { $0.level == level }.count }

    func exportText(_ list: [ConsoleEntry]? = nil) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return (list ?? filtered).map { e in
            var line = "[\(formatter.string(from: e.date))] [\(e.level.rawValue.uppercased())] \(e.message)"
            if let s = e.source { line += "  (\(s))" }
            if let d = e.details, !d.isEmpty { line += "\n\(d)" }
            return line
        }.joined(separator: "\n")
    }
}
