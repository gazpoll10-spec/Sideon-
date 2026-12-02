import Foundation
import GolfLaunchCore

/// What the screens show. Raw numbers stay on the shot. Calibration and
/// normalisation are applied only here.
struct ShotFigures {
    var carryYards: Double
    var totalYards: Double
    var rollYards: Double
    var apexYards: Double
    var descentAngleDeg: Double
    var flightTimeSeconds: Double
    var offlineYards: Double
    var finishAlongTargetYards: Double
    var finishOfflineYards: Double
    var samples: [FlightSample]
    var normalised: Bool
    var calibrated: Bool
    var rawCarryYards: Double

    static func make(
        shot: ShotRecord,
        normalise: Bool,
        useCalibration: Bool,
        ball: BallType,
        correction: ClubCorrection
    ) -> ShotFigures {
        let raw = stored(shot)
        let applyCalibration = useCalibration && correction.isActive
        guard normalise || applyCalibration else { return raw }
        let horizontal = shot.horizontal ?? 0
        let axis = shot.directionResolved ? SpinAxisEstimator.estimatedDegrees(horizontalLaunchDeg: horizontal) : 0
        let speed = shot.ballSpeedMph * (applyCalibration ? correction.ballSpeedMultiplier : 1)
        let launch = shot.verticalLaunchDeg * (applyCalibration ? correction.launchMultiplier : 1)
        let predicted: FlightResult
        if normalise {
            predicted = Normalisation.flight(
                ballSpeedMph: speed,
                verticalLaunchDeg: launch,
                horizontalLaunchDeg: horizontal,
                spinRpm: shot.estimatedSpinRpm,
                spinAxisDeg: axis,
                ball: ball
            )
        } else {
            predicted = FlightModel.predict(
                ballSpeedMph: speed,
                verticalLaunchDeg: launch,
                horizontalLaunchDeg: horizontal,
                spinRpm: shot.estimatedSpinRpm,
                spinAxisDeg: axis,
                environment: shot.environment
            )
        }
        let scaled = applyCalibration ? predicted.scaled(distanceFactor: correction.carryMultiplier) : predicted
        return ShotFigures(
            carryYards: scaled.carryYards,
            totalYards: scaled.totalYards,
            rollYards: scaled.rollYards,
            apexYards: scaled.apexYards,
            descentAngleDeg: scaled.descentAngleDeg,
            flightTimeSeconds: scaled.flightTimeSeconds,
            offlineYards: scaled.offlineYards,
            finishAlongTargetYards: scaled.finishAlongTargetYards,
            finishOfflineYards: scaled.finishOfflineYards,
            samples: scaled.samples,
            normalised: normalise,
            calibrated: applyCalibration,
            rawCarryYards: shot.carryYards
        )
    }

    private static func stored(_ shot: ShotRecord) -> ShotFigures {
        let samples = shot.trajectory
        let landing = samples.last
        let along = landing?.alongTargetMetres ?? Units.metres(yards: shot.carryYards)
        let offline = landing?.offlineMetres ?? Units.metres(yards: shot.offlineYards)
        let heading = atan2(offline, max(along, 0.001))
        let roll = Units.metres(yards: shot.rollYards)
        return ShotFigures(
            carryYards: shot.carryYards,
            totalYards: shot.totalYards,
            rollYards: shot.rollYards,
            apexYards: shot.apexYards,
            descentAngleDeg: shot.descentAngleDeg,
            flightTimeSeconds: shot.flightTimeSeconds,
            offlineYards: shot.offlineYards,
            finishAlongTargetYards: Units.yards(metres: along + roll * cos(heading)),
            finishOfflineYards: Units.yards(metres: offline + roll * sin(heading)),
            samples: samples,
            normalised: false,
            calibrated: false,
            rawCarryYards: shot.carryYards
        )
    }
}

extension ShotRecord {
    var environment: GolfLaunchCore.Environment {
        GolfLaunchCore.Environment(
            temperatureC: temperatureC,
            altitudeMetres: altitudeMetres,
            relativeHumidity: relativeHumidity,
            windAlongTargetMps: windMps,
            firmness: firmness
        )
    }

    var tracking: ShotLog? {
        get {
            guard !trackingJSON.isEmpty else { return nil }
            return try? JSONDecoder().decode(ShotLog.self, from: trackingJSON)
        }
        set {
            trackingJSON = (try? JSONEncoder().encode(newValue)) ?? Data()
        }
    }
}
