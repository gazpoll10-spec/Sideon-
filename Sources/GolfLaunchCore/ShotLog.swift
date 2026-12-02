import Foundation

/// One detection from the tracker, in the analysed image.
public struct LoggedDetection: Codable, Equatable, Sendable {
    public var time: Double
    public var pixelX: Double?
    public var pixelY: Double?
    public var radius: Double?

    public init(time: Double, pixelX: Double? = nil, pixelY: Double? = nil, radius: Double? = nil) {
        self.time = time
        self.pixelX = pixelX
        self.pixelY = pixelY
        self.radius = radius
    }
}

/// Raw tracking kept with a shot so it can be exported and compared later.
public struct ShotLog: Codable, Equatable, Sendable {
    public var framesPerSecond: Double
    public var calibration: Calibration
    public var detections: [LoggedDetection]
    public var ballSpeedMph: Double
    public var verticalLaunchDeg: Double
    public var horizontalLaunchDeg: Double?
    public var estimatedSpinRpm: Double
    public var spinAxisDeg: Double
    public var residualMetres: Double
    public var framesUsed: Int

    public init(
        framesPerSecond: Double,
        calibration: Calibration,
        detections: [LoggedDetection],
        ballSpeedMph: Double,
        verticalLaunchDeg: Double,
        horizontalLaunchDeg: Double?,
        estimatedSpinRpm: Double,
        spinAxisDeg: Double,
        residualMetres: Double,
        framesUsed: Int
    ) {
        self.framesPerSecond = framesPerSecond
        self.calibration = calibration
        self.detections = detections
        self.ballSpeedMph = ballSpeedMph
        self.verticalLaunchDeg = verticalLaunchDeg
        self.horizontalLaunchDeg = horizontalLaunchDeg
        self.estimatedSpinRpm = estimatedSpinRpm
        self.spinAxisDeg = spinAxisDeg
        self.residualMetres = residualMetres
        self.framesUsed = framesUsed
    }

    public static func from(track: TrackResult, calibration: Calibration, framesPerSecond: Double, shot: MeasuredShot) -> ShotLog {
        var detections = [
            LoggedDetection(time: track.restTime, pixelX: track.restPixel.x, pixelY: track.restPixel.y, radius: track.restRadius)
        ]
        detections += track.flight.map {
            LoggedDetection(time: $0.time, pixelX: $0.pixel.x, pixelY: $0.pixel.y, radius: $0.radius)
        }
        let axis = shot.horizontalLaunchDeg.map { SpinAxisEstimator.estimatedDegrees(horizontalLaunchDeg: $0) } ?? 0
        return ShotLog(
            framesPerSecond: framesPerSecond,
            calibration: calibration,
            detections: detections,
            ballSpeedMph: shot.ballSpeedMph,
            verticalLaunchDeg: shot.verticalLaunchDeg,
            horizontalLaunchDeg: shot.horizontalLaunchDeg,
            estimatedSpinRpm: shot.estimatedSpinRpm,
            spinAxisDeg: axis,
            residualMetres: shot.residualMetres,
            framesUsed: shot.framesUsed
        )
    }
}
