import Foundation

/// The ball the normalisation distance is quoted for.
/// Premium is the tour ball the flight model was tuned on.
public enum BallType: String, Codable, CaseIterable, Hashable, Sendable {
    case premium
    case range
    case limitedFlight

    public var label: String {
        switch self {
        case .premium: return "Premium"
        case .range: return "Range ball"
        case .limitedFlight: return "Limited flight"
        }
    }

    /// Applied to carry, roll, apex and the plan-view distances after the flight.
    public var distanceFactor: Double {
        switch self {
        case .premium: return 1
        case .range: return 0.92
        case .limitedFlight: return 0.72
        }
    }

    /// Range balls are assumed to spin less than a premium ball at the same launch.
    public var spinFactor: Double {
        switch self {
        case .premium: return 1
        case .range: return 0.88
        case .limitedFlight: return 0.65
        }
    }
}

extension FlightResult {
    /// Scales every distance, including the stored samples. Time and descent stay put.
    public func scaled(distanceFactor: Double) -> FlightResult {
        let factor = distanceFactor
        return FlightResult(
            carryYards: carryYards * factor,
            totalYards: totalYards * factor,
            rollYards: rollYards * factor,
            apexYards: apexYards * factor,
            descentAngleDeg: descentAngleDeg,
            flightTimeSeconds: flightTimeSeconds,
            offlineYards: offlineYards * factor,
            finishAlongTargetYards: finishAlongTargetYards * factor,
            finishOfflineYards: finishOfflineYards * factor,
            airDensity: airDensity,
            spinRpmUsed: spinRpmUsed,
            didLand: didLand,
            samples: samples.map { sample in
                FlightSample(
                    timeSeconds: sample.timeSeconds,
                    downrangeMetres: sample.downrangeMetres * factor,
                    heightMetres: sample.heightMetres * factor,
                    offlineMetres: sample.offlineMetres * factor,
                    alongTargetMetres: sample.alongTargetMetres * factor
                )
            }
        )
    }
}

/// TrackMan-style normalisation: sea level, 20°C, no wind, flat fairway,
/// then a ball-type correction. The measured shot is left untouched.
public enum Normalisation {
    public static func flight(
        ballSpeedMph: Double,
        verticalLaunchDeg: Double,
        horizontalLaunchDeg: Double = 0,
        spinRpm: Double,
        spinAxisDeg: Double = 0,
        ball: BallType
    ) -> FlightResult {
        let predicted = FlightModel.predict(
            ballSpeedMph: ballSpeedMph,
            verticalLaunchDeg: verticalLaunchDeg,
            horizontalLaunchDeg: horizontalLaunchDeg,
            spinRpm: max(0, spinRpm) * ball.spinFactor,
            spinAxisDeg: spinAxisDeg,
            environment: .reference
        )
        return predicted.scaled(distanceFactor: ball.distanceFactor)
    }
}
