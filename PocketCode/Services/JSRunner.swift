import Foundation
import JavaScriptCore

/// Runs JavaScript on device with JavaScriptCore. There is no DOM here (use the preview for
/// browser code); `console`, timers and the full ECMAScript standard library are available.
enum JSRunner {
    struct Message: Sendable {
        var level: ConsoleLevel
        var text: String
        var source: String?
    }

    struct RunError: Sendable {
        var message: String
        var line: Int?
        var stack: String?
    }

    struct Result: Sendable {
        var messages: [Message]
        var error: RunError?
        var duration: TimeInterval
    }

    /// Collects console output; only touched on the runner's thread.
    private final class Collector: @unchecked Sendable {
        var messages: [Message] = []
        var timers: [(id: Int, delay: Double, order: Int, fn: JSValue, args: [Any])] = []
        var cancelled = Set<Int>()
        var nextTimer = 1
    }

    static func run(_ source: String, fileName: String, timeout: TimeInterval = 10) async -> Result {
        await Task.detached(priority: .userInitiated) {
            runSync(source, fileName: fileName, timeout: timeout)
        }.value
    }

    static func runSync(_ source: String, fileName: String, timeout: TimeInterval = 10) -> Result {
        let collector = Collector()
        let start = Date()
        guard let ctx = JSContext() else {
            return Result(messages: [], error: RunError(message: "Couldn't create a JavaScript context."), duration: 0)
        }

        let log: @convention(block) (String, JSValue) -> Void = { level, args in
            let parts = (args.toArray() ?? []).map { describe($0) }
            collector.messages.append(Message(level: ConsoleLevel(rawValue: level) ?? .log, text: parts.joined(separator: " ")))
        }
        ctx.setObject(log, forKeyedSubscript: "__pcLog" as NSString)

        let setTimer: @convention(block) (JSValue, Double, JSValue) -> Int = { fn, delay, args in
            let id = collector.nextTimer
            collector.nextTimer += 1
            collector.timers.append((id, delay.isNaN ? 0 : delay, id, fn, args.toArray() ?? []))
            return id
        }
        ctx.setObject(setTimer, forKeyedSubscript: "__pcSetTimer" as NSString)
        let clearTimer: @convention(block) (Int) -> Void = { id in collector.cancelled.insert(id) }
        ctx.setObject(clearTimer, forKeyedSubscript: "__pcClearTimer" as NSString)

        ctx.evaluateScript("""
        var console = {};
        ["log", "info", "warn", "error", "debug"].forEach(function (l) {
          console[l] = function () { __pcLog(l, Array.prototype.slice.call(arguments)); };
        });
        console.table = function (d) { __pcLog("log", [d]); };
        console.assert = function (c) { if (!c) __pcLog("error", ["Assertion failed:"].concat(Array.prototype.slice.call(arguments, 1))); };
        console.clear = function () {};
        var setTimeout = function (fn, ms) { return __pcSetTimer(fn, ms || 0, Array.prototype.slice.call(arguments, 2)); };
        var setInterval = function (fn, ms) { console.warn("setInterval runs once in the PocketCode runner"); return setTimeout(fn, ms); };
        var clearTimeout = function (id) { __pcClearTimer(id); };
        var clearInterval = clearTimeout;
        var queueMicrotask = function (fn) { Promise.resolve().then(fn); };
        """)

        var runError: RunError?
        ctx.exceptionHandler = { _, exception in
            guard runError == nil, let exception else { return }
            runError = RunError(message: exception.toString() ?? "Error",
                                line: exception.objectForKeyedSubscript("line")?.toNumber()?.intValue,
                                stack: exception.objectForKeyedSubscript("stack")?.toString())
        }
        ctx.evaluateScript(source, withSourceURL: URL(fileURLWithPath: fileName))

        // Fire timers in order of delay (simulated time, no real waiting) until the queue is empty.
        var iterations = 0
        while runError == nil, !collector.timers.isEmpty, iterations < 10_000, Date().timeIntervalSince(start) < timeout {
            iterations += 1
            collector.timers.sort { $0.delay == $1.delay ? $0.order < $1.order : $0.delay < $1.delay }
            let timer = collector.timers.removeFirst()
            if collector.cancelled.contains(timer.id) { continue }
            timer.fn.call(withArguments: timer.args)
        }
        if iterations >= 10_000 || Date().timeIntervalSince(start) >= timeout {
            collector.messages.append(Message(level: .warn, text: "Stopped: too many timers or the script ran longer than \(Int(timeout))s."))
        }
        return Result(messages: collector.messages, error: runError, duration: Date().timeIntervalSince(start))
    }

    static func describe(_ value: Any) -> String {
        switch value {
        case let s as String: return s
        case let n as NSNumber:
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
            return n.stringValue
        case is NSNull: return "null"
        case let d as Date: return ISO8601DateFormatter().string(from: d)
        default:
            if JSONSerialization.isValidJSONObject(value),
               let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]),
               let s = String(data: data, encoding: .utf8) {
                return s
            }
            return String(describing: value)
        }
    }
}
