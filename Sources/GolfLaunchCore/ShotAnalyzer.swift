import Foundation

/// One measured shot: camera fit, estimated spin, implied club speed, and the flight model.
public struct MeasuredShot: Sendable, Equatable {
    public var club: Club
    public var ballSpeedMph: Double
    public var verticalLaunchDeg: Double
    public var horizontalLaunchDeg: Double?
    public var directionConfidence: Double
    public var measurementConfidence: Double
    /// From the club and the launch. Not measured off the ball.
    public var estimatedSpinRpm: Double
    /// Ball speed divided by a typical centre-strike smash factor. The clubhead was not tracked.
    public var impliedClubSpeedMph: Double
    public var assumedSmashFactor: Double
    public var flight: FlightResult
    public var framesUsed: Int
    public var residualMetres: Double
    public var addressFrames: Int

    public init(
        club: Club,
        ballSpeedMph: Double,
        verticalLaunchDeg: Double,
        horizontalLaunchDeg: Double?,
        directionConfidence: Double,
        measurementConfidence: Double,
        estimatedSpinRpm: Double,
        impliedClubSpeedMph: Double,
        assumedSmashFactor: Double,
        flight: FlightResult,
        framesUsed: Int,
        residualMetres: Double,
        addressFrames: Int
    ) {
        self.club = club
        self.ballSpeedMph = ballSpeedMph
        self.verticalLaunchDeg = verticalLaunchDeg
        self.horizontalLaunchDeg = horizontalLaunchDeg
        self.directionConfidence = directionConfidence
        self.measurementConfidence = measurementConfidence
        self.estimatedSpinRpm = estimatedSpinRpm
        self.impliedClubSpeedMph = impliedClubSpeedMph
        self.assumedSmashFactor = assumedSmashFactor
        self.flight = flight
        self.framesUsed = framesUsed
        self.residualMetres = residualMetres
        self.addressFrames = addressFrames
    }
}

public enum ShotAnalyzer {
    public static func analyze(
        track: TrackResult,
        calibration: Calibration,
        club: Club,
        environment: Environment,
        frameRate: Double
    ) -> Result<MeasuredShot, AnalysisError> {
        var samples = [
            WorldSample(time: track.restTime, point: .zero, radiusPx: track.restRadius)
        ]
        for point in track.flight {
            let world = calibration.worldDisplacement(from: track.restPixel, to: point.pixel)
            samples.append(WorldSample(time: point.time, point: world, radiusPx: point.radius))
        }
        guard let estimate = LaunchFitter.fit(
            samples: samples,
            frameRate: frameRate,
            airDensity: environment.airDensity,
            cameraDistanceMetres: calibration.cameraDistanceMetres,
            cameraSide: calibration.cameraSide,
            addressFrames: track.addressFrames
        ) else {
            return .failure(.fitFailed)
        }
        if estimate.ballSpeedMph < 5 || estimate.ballSpeedMph > 280 || !estimate.ballSpeedMph.isFinite {
            return .failure(.unrealistic)
        }
        return .success(measure(
            estimate: estimate,
            club: club,
            environment: environment,
            addressFrames: track.addressFrames
        ))
    }

    public static func measure(
        estimate: LaunchEstimate,
        club: Club,
        environment: Environment,
        addressFrames: Int
    ) -> MeasuredShot {
        let spin = SpinEstimator.backspinRpm(
            club: club,
            ballSpeedMph: estimate.ballSpeedMph,
            launchDeg: estimate.verticalLaunchDeg
        )
        let horizontal = estimate.horizontalLaunchDeg ?? 0
        let flight = FlightModel.predict(
            ballSpeedMph: estimate.ballSpeedMph,
            verticalLaunchDeg: estimate.verticalLaunchDeg,
            horizontalLaunchDeg: horizontal,
            spinRpm: spin,
            spinAxisDeg: estimate.horizontalLaunchDeg == nil
                ? 0
                : SpinAxisEstimator.estimatedDegrees(horizontalLaunchDeg: horizontal),
            environment: environment
        )
        var confidence = estimate.measurementConfidence
        if !flight.didLand { confidence *= 0.5 }
        return MeasuredShot(
            club: club,
            ballSpeedMph: estimate.ballSpeedMph,
            verticalLaunchDeg: estimate.verticalLaunchDeg,
            horizontalLaunchDeg: estimate.horizontalLaunchDeg,
            directionConfidence: estimate.directionConfidence,
            measurementConfidence: min(0.97, confidence),
            estimatedSpinRpm: spin,
            impliedClubSpeedMph: SpinEstimator.impliedClubSpeedMph(
                ballSpeedMph: estimate.ballSpeedMph,
                club: club
            ),
            assumedSmashFactor: club.assumedSmashFactor,
            flight: flight,
            framesUsed: estimate.frameCount,
            residualMetres: estimate.residualMetres,
            addressFrames: addressFrames
        )
    }
}
