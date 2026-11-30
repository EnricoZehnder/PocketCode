import Foundation
import os

/// In-app debug log. When debug logging is enabled in Settings, messages are kept in memory
/// (viewable and exportable under Settings › Advanced) and mirrored to the unified system log.
final class DebugLog: @unchecked Sendable {
    static let shared = DebugLog()

    enum Level: String, Sendable { case debug, info, warning, error }

    struct Entry: Identifiable, Sendable {
        let id = UUID()
        let date: Date
        let level: Level
        let message: String
    }

    private let lock = NSLock()
    private var _entries: [Entry] = []
    private var _enabled = false
    private let logger = Logger(subsystem: "com.enrixo.pocketcode", category: "app")

    var isEnabled: Bool {
        get { lock.withLock { _enabled } }
        set { lock.withLock { _enabled = newValue } }
    }

    var entries: [Entry] { lock.withLock { _entries } }

    func log(_ message: String, level: Level = .info) {
        // Errors and warnings always reach the system log; everything is kept in-app only when enabled.
        switch level {
        case .error: logger.error("\(message, privacy: .public)")
        case .warning: logger.warning("\(message, privacy: .public)")
        case .info, .debug: if isEnabled { logger.debug("\(message, privacy: .public)") }
        }
        guard isEnabled || level == .error else { return }
        lock.withLock {
            _entries.append(Entry(date: .now, level: level, message: message))
            if _entries.count > 2000 { _entries.removeFirst(_entries.count - 2000) }
        }
    }

    func clear() { lock.withLock { _entries.removeAll() } }

    func exportText() -> String {
        let f = ISO8601DateFormatter()
        return entries.map { "\(f.string(from: $0.date)) [\($0.level.rawValue.uppercased())] \($0.message)" }.joined(separator: "\n")
    }
}
