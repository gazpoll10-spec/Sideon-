import Foundation
import GolfLaunchCore

enum CorrectionStore {
    static let key = "sideon.clubCorrections"

    static func load() -> [String: ClubCorrection] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: ClubCorrection].self, from: data) else {
            return [:]
        }
        return decoded
    }

    static func correction(for club: Club) -> ClubCorrection {
        load()[club.rawValue] ?? .identity
    }

    static func save(_ correction: ClubCorrection, for club: Club) {
        var all = load()
        all[club.rawValue] = correction
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: key)
        }
        touch()
    }

    static func reset(_ club: Club) {
        var all = load()
        all.removeValue(forKey: club.rawValue)
        if let data = try? JSONEncoder().encode(all) {
            UserDefaults.standard.set(data, forKey: key)
        }
        touch()
    }

    static func resetAll() {
        UserDefaults.standard.removeObject(forKey: key)
        touch()
    }

    private static func touch() {
        let revision = UserDefaults.standard.integer(forKey: "sideon.correctionRevision")
        UserDefaults.standard.set(revision + 1, forKey: "sideon.correctionRevision")
    }
}
