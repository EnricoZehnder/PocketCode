import Foundation
import Observation

/// Owns the persisted `AppSettings`. Every change is written to UserDefaults immediately.
@MainActor
@Observable
final class SettingsStore {
    private static let key = "PocketCode.settings.v1"
    private let defaults: UserDefaults

    var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            persist()
            DebugLog.shared.isEnabled = settings.debugLogging
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key), let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
        DebugLog.shared.isEnabled = settings.debugLogging
    }

    private func persist() {
        do {
            let data = try JSONEncoder().encode(settings)
            defaults.set(data, forKey: Self.key)
        } catch {
            DebugLog.shared.log("Failed to persist settings: \(error.localizedDescription)", level: .error)
        }
    }

    func reset() {
        settings = AppSettings()
    }

    func exportData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(settings)
    }

    func importData(_ data: Data) throws {
        do {
            settings = try JSONDecoder().decode(AppSettings.self, from: data)
        } catch {
            throw SettingsImportError.invalid
        }
    }
}

enum SettingsImportError: LocalizedError {
    case invalid
    var errorDescription: String? { "The file isn't a valid PocketCode settings export." }
}
