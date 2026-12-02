import Foundation
import GolfLaunchCore
import SwiftData

@Model
final class ShotRecord {
    var id: UUID
    var createdAt: Date
    var clubRaw: String
    var ballSpeedMph: Double
    var verticalLaunchDeg: Double
    var horizontalLaunchDeg: Double
    var directionResolved: Bool
    var directionConfidence: Double
    var measurementConfidence: Double
    var estimatedSpinRpm: Double
    var impliedClubSpeedMph: Double
    var assumedSmashFactor: Double
    var carryYards: Double
    var totalYards: Double
    var rollYards: Double
    var apexYards: Double
    var descentAngleDeg: Double
    var flightTimeSeconds: Double
    var offlineYards: Double
    var temperatureC: Double
    var altitudeMetres: Double
    var relativeHumidity: Double
    var windMps: Double
    var firmnessRaw: String
    var sourceRaw: String
    var frameRate: Double
    var framesUsed: Int
    var trajectoryData: Data
    var trackingJSON: Data = Data()
    var clipFileName: String = ""
    var actualCarryYards: Double?
    var actualOfflineYards: Double?
    var cameraViewRaw: String = CameraPlacement.sideOn.rawValue
    var impactFrameIndex: Int = 0
    var replayFrameCount: Int = 0
    var impactTimeSeconds: Double = 0
    var replayLineJSON: Data = Data()

    init(
        id: UUID = UUID(),
        createdAt: Date = .now,
        clubRaw: String,
        ballSpeedMph: Double,
        verticalLaunchDeg: Double,
        horizontalLaunchDeg: Double,
        directionResolved: Bool,
        directionConfidence: Double,
        measurementConfidence: Double,
        estimatedSpinRpm: Double,
        impliedClubSpeedMph: Double,
        assumedSmashFactor: Double,
        carryYards: Double,
        totalYards: Double,
        rollYards: Double,
        apexYards: Double,
        descentAngleDeg: Double,
        flightTimeSeconds: Double,
        offlineYards: Double,
        temperatureC: Double,
        altitudeMetres: Double,
        relativeHumidity: Double,
        windMps: Double,
        firmnessRaw: String,
        sourceRaw: String,
        frameRate: Double,
        framesUsed: Int,
        trajectoryData: Data,
        trackingJSON: Data = Data(),
        clipFileName: String = "",
        actualCarryYards: Double? = nil,
        actualOfflineYards: Double? = nil,
        cameraViewRaw: String = CameraPlacement.sideOn.rawValue,
        impactFrameIndex: Int = 0,
        replayFrameCount: Int = 0,
        impactTimeSeconds: Double = 0,
        replayLineJSON: Data = Data()
    ) {
        self.id = id
        self.createdAt = createdAt
        self.clubRaw = clubRaw
        self.ballSpeedMph = ballSpeedMph
        self.verticalLaunchDeg = verticalLaunchDeg
        self.horizontalLaunchDeg = horizontalLaunchDeg
        self.directionResolved = directionResolved
        self.directionConfidence = directionConfidence
        self.measurementConfidence = measurementConfidence
        self.estimatedSpinRpm = estimatedSpinRpm
        self.impliedClubSpeedMph = impliedClubSpeedMph
        self.assumedSmashFactor = assumedSmashFactor
        self.carryYards = carryYards
        self.totalYards = totalYards
        self.rollYards = rollYards
        self.apexYards = apexYards
        self.descentAngleDeg = descentAngleDeg
        self.flightTimeSeconds = flightTimeSeconds
        self.offlineYards = offlineYards
        self.temperatureC = temperatureC
        self.altitudeMetres = altitudeMetres
        self.relativeHumidity = relativeHumidity
        self.windMps = windMps
        self.firmnessRaw = firmnessRaw
        self.sourceRaw = sourceRaw
        self.frameRate = frameRate
        self.framesUsed = framesUsed
        self.trajectoryData = trajectoryData
        self.trackingJSON = trackingJSON
        self.clipFileName = clipFileName
        self.actualCarryYards = actualCarryYards
        self.actualOfflineYards = actualOfflineYards
        self.cameraViewRaw = cameraViewRaw
        self.impactFrameIndex = impactFrameIndex
        self.replayFrameCount = replayFrameCount
        self.impactTimeSeconds = impactTimeSeconds
        self.replayLineJSON = replayLineJSON
    }

    convenience init(
        shot: MeasuredShot,
        source: ShotSource,
        frameRate: Double,
        conditions: Environment,
        log: ShotLog? = nil,
        clipFileName: String = ""
    ) {
        let data = (try? JSONEncoder().encode(shot.flight.samples)) ?? Data()
        let tracking = log.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        self.init(
            clubRaw: shot.club.rawValue,
            ballSpeedMph: shot.ballSpeedMph,
            verticalLaunchDeg: shot.verticalLaunchDeg,
            horizontalLaunchDeg: shot.horizontalLaunchDeg ?? 0,
            directionResolved: shot.horizontalLaunchDeg != nil,
            directionConfidence: shot.directionConfidence,
            measurementConfidence: shot.measurementConfidence,
            estimatedSpinRpm: shot.estimatedSpinRpm,
            impliedClubSpeedMph: shot.impliedClubSpeedMph,
            assumedSmashFactor: shot.assumedSmashFactor,
            carryYards: shot.flight.carryYards,
            totalYards: shot.flight.totalYards,
            rollYards: shot.flight.rollYards,
            apexYards: shot.flight.apexYards,
            descentAngleDeg: shot.flight.descentAngleDeg,
            flightTimeSeconds: shot.flight.flightTimeSeconds,
            offlineYards: shot.flight.offlineYards,
            temperatureC: conditions.temperatureC,
            altitudeMetres: conditions.altitudeMetres,
            relativeHumidity: conditions.relativeHumidity,
            windMps: conditions.windAlongTargetMps,
            firmnessRaw: conditions.firmness.rawValue,
            sourceRaw: source.rawValue,
            frameRate: frameRate,
            framesUsed: shot.framesUsed,
            trajectoryData: data,
            trackingJSON: tracking,
            clipFileName: clipFileName
        )
    }

    var club: Club { Club(rawValue: clubRaw) ?? .driver }
    var source: ShotSource { ShotSource(rawValue: sourceRaw) ?? .live }
    var firmness: FairwayFirmness { FairwayFirmness(rawValue: firmnessRaw) ?? .normal }

    var trajectory: [FlightSample] {
        (try? JSONDecoder().decode([FlightSample].self, from: trajectoryData)) ?? []
    }

    var horizontal: Double? {
        directionResolved ? horizontalLaunchDeg : nil
    }

    var cameraPlacement: CameraPlacement {
        CameraPlacement(rawValue: cameraViewRaw) ?? .sideOn
    }

    var replayLine: ReplayLine? {
        get {
            guard !replayLineJSON.isEmpty else { return nil }
            return try? JSONDecoder().decode(ReplayLine.self, from: replayLineJSON)
        }
        set {
            replayLineJSON = newValue.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        }
    }
}

struct ReplayLine: Codable, Equatable {
    var x1: Double
    var y1: Double
    var x2: Double
    var y2: Double
}
