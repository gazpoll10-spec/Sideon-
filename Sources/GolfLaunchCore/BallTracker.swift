import Foundation

public struct TrackSample: Sendable, Equatable {
    public var time: Double
    public var pixel: Vec2
    public var radius: Double

    public init(time: Double, pixel: Vec2, radius: Double) {
        self.time = time
        self.pixel = pixel
        self.radius = radius
    }
}

public struct TrackResult: Sendable, Equatable {
    public var restPixel: Vec2
    public var restRadius: Double
    /// Time of the last frame in which the ball was still at rest.
    public var restTime: Double
    public var addressFrames: Int
    /// Detections after the ball left. Does not include the rest position.
    public var flight: [TrackSample]

    public init(
        restPixel: Vec2,
        restRadius: Double,
        restTime: Double,
        addressFrames: Int,
        flight: [TrackSample]
    ) {
        self.restPixel = restPixel
        self.restRadius = restRadius
        self.restTime = restTime
        self.addressFrames = addressFrames
        self.flight = flight
    }
}

public struct TrackerOptions: Sendable {
    public var flightDirection: FlightDirection
    public var seed: Vec2?
    /// Used when automatic detection cannot see the ball. A detected ball near this centre still wins.
    public var forcedBall: DetectedBall?
    public var minimumFlightFrames: Int
    public var differenceThreshold: Int

    public init(
        flightDirection: FlightDirection,
        seed: Vec2? = nil,
        forcedBall: DetectedBall? = nil,
        minimumFlightFrames: Int = 3,
        differenceThreshold: Int = 28
    ) {
        self.flightDirection = flightDirection
        self.seed = seed
        self.forcedBall = forcedBall
        self.minimumFlightFrames = minimumFlightFrames
        self.differenceThreshold = differenceThreshold
    }
}

public enum AnalysisError: String, Error, Equatable, Sendable {
    case ballNotFound
    case noImpact
    case tooFewFrames
    case fitFailed
    case unrealistic
}

public enum BallTracker {
    /// Tracks a bright ball filmed by a static camera.
    /// Frame 0 is the background. The ball must sit still, then leave.
    public static func track(
        frames: [GrayImage],
        times: [Double],
        options: TrackerOptions
    ) -> Result<TrackResult, AnalysisError> {
        guard frames.count == times.count, frames.count >= 4 else {
            return .failure(.tooFewFrames)
        }
        let width = frames[0].width
        let height = frames[0].height
        guard frames.allSatisfy({ $0.width == width && $0.height == height }) else {
            return .failure(.tooFewFrames)
        }
        let seed = options.forcedBall?.center ?? options.seed
        let ball: DetectedBall
        if let detected = BallDetector.findBall(in: frames[0], seed: seed) {
            ball = detected
        } else if let forced = options.forcedBall {
            ball = forced
        } else {
            return .failure(.ballNotFound)
        }

        let background = frames[0]
        let rest = ball.center
        let radius = ball.radius
        var addressFrames = 1
        var lastAddressTime = times[0]
        var flight: [TrackSample] = []
        var filter: KalmanFilter2D?
        var misses = 0
        var sawImpact = false

        for index in 1..<frames.count {
            guard let mask = BallDetector.brightDifferenceMask(
                current: frames[index],
                background: background,
                threshold: options.differenceThreshold
            ) else {
                return .failure(.tooFewFrames)
            }
            let blobs = BallDetector.connectedComponents(
                mask: mask,
                width: width,
                height: height,
                minArea: max(8, Int(0.35 * .pi * radius * radius))
            )
            let candidates = blobs.filter { blob in
                !blob.touchesBorder(width: width, height: height)
                    && BallDetector.ballScore(blob, expectedRadius: radius) > 0
            }

            if !sawImpact {
                let departed = candidates.filter {
                    inLaunchCone(blob: $0, rest: rest, radius: radius, direction: options.flightDirection)
                }
                if let chosen = departed.max(by: { BallDetector.ballScore($0, expectedRadius: radius) < BallDetector.ballScore($1, expectedRadius: radius) }) {
                    let point = TrackSample(time: times[index], pixel: chosen.centroid, radius: chosen.equivalentRadius)
                    let dt = point.time - lastAddressTime
                    let velocity: Vec2
                    if dt > 1e-5 {
                        velocity = (point.pixel - rest) / dt
                    } else {
                        velocity = .zero
                    }
                    filter = KalmanFilter2D(
                        position: point.pixel,
                        velocity: velocity,
                        positionSigma: radius,
                        velocitySigma: max(20, velocity.length)
                    )
                    flight.append(point)
                    sawImpact = true
                    misses = 0
                } else {
                    addressFrames += 1
                    lastAddressTime = times[index]
                }
                continue
            }

            guard var kalman = filter else { break }
            let dt = times[index] - flight[flight.count - 1].time
            kalman.predict(dt: dt, accelerationSigma: radius * 40)
            let predicted = kalman.position
            let gate = max(radius * 3.5, kalman.velocity.length * max(dt, 0) * 0.8 + radius * 2)
            let nearby = candidates.filter { ($0.centroid - predicted).length <= gate }
            if let chosen = nearby.max(by: { score($0, predicted: predicted, radius: radius) < score($1, predicted: predicted, radius: radius) }) {
                kalman.update(measurement: chosen.centroid, measurementSigma: max(0.8, radius * 0.15))
                flight.append(TrackSample(time: times[index], pixel: chosen.centroid, radius: chosen.equivalentRadius))
                filter = kalman
                misses = 0
            } else {
                filter = kalman
                misses += 1
                if misses >= 2 { break }
            }
        }

        guard sawImpact else { return .failure(.noImpact) }
        guard flight.count >= options.minimumFlightFrames else { return .failure(.tooFewFrames) }
        return .success(TrackResult(
            restPixel: rest,
            restRadius: radius,
            restTime: lastAddressTime,
            addressFrames: addressFrames,
            flight: flight
        ))
    }

    private static func inLaunchCone(blob: ImageBlob, rest: Vec2, radius: Double, direction: FlightDirection) -> Bool {
        let delta = blob.centroid - rest
        let forward = direction == .imageRight ? delta.x : -delta.x
        if forward < radius * 0.75 { return false }
        if abs(delta.y) > 0.55 * forward + radius * 3 { return false }
        return true
    }

    private static func score(_ blob: ImageBlob, predicted: Vec2, radius: Double) -> Double {
        let shape = BallDetector.ballScore(blob, expectedRadius: radius)
        let distance = (blob.centroid - predicted).length
        return shape * exp(-distance / max(radius * 4, 1))
    }
}
