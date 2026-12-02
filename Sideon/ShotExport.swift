import Foundation
import GolfLaunchCore

struct SavedClip {
    var url: URL
    var impactIndex: Int
    var frameCount: Int
    var impactTime: Double
}

enum ShotExport {
    struct Payload: Codable {
        var exportedAt: Date
        var shots: [Row]
    }

    struct Row: Codable {
        var id: UUID
        var createdAt: Date
        var club: String
        var ballSpeedMph: Double
        var verticalLaunchDeg: Double
        var horizontalLaunchDeg: Double?
        var spinRpm: Double
        var carryYards: Double
        var totalYards: Double
        var offlineYards: Double
        var actualCarryYards: Double?
        var actualOfflineYards: Double?
        var temperatureC: Double
        var altitudeMetres: Double
        var windMps: Double
        var framesPerSecond: Double
        var tracking: ShotLog?
        var clipFileName: String?
    }

    static func row(_ shot: ShotRecord) -> Row {
        Row(
            id: shot.id,
            createdAt: shot.createdAt,
            club: shot.club.rawValue,
            ballSpeedMph: shot.ballSpeedMph,
            verticalLaunchDeg: shot.verticalLaunchDeg,
            horizontalLaunchDeg: shot.horizontal,
            spinRpm: shot.estimatedSpinRpm,
            carryYards: shot.carryYards,
            totalYards: shot.totalYards,
            offlineYards: shot.offlineYards,
            actualCarryYards: shot.actualCarryYards,
            actualOfflineYards: shot.actualOfflineYards,
            temperatureC: shot.temperatureC,
            altitudeMetres: shot.altitudeMetres,
            windMps: shot.windMps,
            framesPerSecond: shot.frameRate,
            tracking: shot.tracking,
            clipFileName: shot.clipFileName.isEmpty ? nil : shot.clipFileName
        )
    }

    static func json(shots: [ShotRecord]) throws -> URL {
        let payload = Payload(exportedAt: Date(), shots: shots.map(row))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(payload)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Sideon-shots.json")
        try data.write(to: url)
        return url
    }

    static func csv(shots: [ShotRecord]) throws -> URL {
        var lines = ["createdAt,club,ballSpeedMph,launchDeg,directionDeg,spinRpm,carryYards,totalYards,offlineYards,actualCarryYards,actualOfflineYards,fps,detectionCount"]
        let formatter = ISO8601DateFormatter()
        for shot in shots.sorted(by: { $0.createdAt < $1.createdAt }) {
            let direction = shot.horizontal.map { String($0) } ?? ""
            let actualCarry = shot.actualCarryYards.map { String($0) } ?? ""
            let actualOffline = shot.actualOfflineYards.map { String($0) } ?? ""
            let detections = shot.tracking?.detections.count ?? 0
            lines.append([
                formatter.string(from: shot.createdAt),
                shot.club.rawValue,
                String(shot.ballSpeedMph),
                String(shot.verticalLaunchDeg),
                direction,
                String(shot.estimatedSpinRpm),
                String(shot.carryYards),
                String(shot.totalYards),
                String(shot.offlineYards),
                actualCarry,
                actualOffline,
                String(shot.frameRate),
                String(detections)
            ].joined(separator: ","))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Sideon-shots.csv")
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func storeClip(from source: URL, id: UUID) -> String? {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SideonClips", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let name = "\(id.uuidString).mov"
            let destination = directory.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: source, to: destination)
            return name
        } catch {
            return nil
        }
    }
}
