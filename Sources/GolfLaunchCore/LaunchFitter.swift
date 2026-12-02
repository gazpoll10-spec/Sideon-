import Foundation

public struct WorldSample: Sendable, Equatable {
    public var time: Double
    /// x downrange in metres, y up in metres, relative to the ball at rest.
    public var point: Vec2
    public var radiusPx: Double?

    public init(time: Double, point: Vec2, radiusPx: Double? = nil) {
        self.time = time
        self.point = point
        self.radiusPx = radiusPx
    }
}

public struct LaunchEstimate: Sendable, Equatable {
    public var ballSpeedMps: Double
    public var ballSpeedMph: Double
    public var verticalLaunchDeg: Double
    /// Positive is right of the target. Nil when the size change is too noisy to trust.
    public var horizontalLaunchDeg: Double?
    public var directionConfidence: Double
    public var measurementConfidence: Double
    /// RMS miss of the straight-line fit, in metres.
    public var residualMetres: Double
    public var frameCount: Int

    public init(
        ballSpeedMps: Double,
        ballSpeedMph: Double,
        verticalLaunchDeg: Double,
        horizontalLaunchDeg: Double?,
        directionConfidence: Double,
        measurementConfidence: Double,
        residualMetres: Double,
        frameCount: Int
    ) {
        self.ballSpeedMps = ballSpeedMps
        self.ballSpeedMph = ballSpeedMph
        self.verticalLaunchDeg = verticalLaunchDeg
        self.horizontalLaunchDeg = horizontalLaunchDeg
        self.directionConfidence = directionConfidence
        self.measurementConfidence = measurementConfidence
        self.residualMetres = residualMetres
        self.frameCount = frameCount
    }
}

struct LineFit {
    var slope: Double
    var intercept: Double
    var rms: Double
}

func linearFit(xs: [Double], ys: [Double]) -> LineFit? {
    guard xs.count == ys.count, xs.count >= 2 else { return nil }
    let count = Double(xs.count)
    let meanX = xs.reduce(0, +) / count
    let meanY = ys.reduce(0, +) / count
    var sxx = 0.0
    var sxy = 0.0
    for index in xs.indices {
        let dx = xs[index] - meanX
        sxx += dx * dx
        sxy += dx * (ys[index] - meanY)
    }
    guard sxx > 1e-12 else { return nil }
    let slope = sxy / sxx
    let intercept = meanY - slope * meanX
    var residual = 0.0
    for index in xs.indices {
        let error = ys[index] - (intercept + slope * xs[index])
        residual += error * error
    }
    return LineFit(slope: slope, intercept: intercept, rms: (residual / count).squareRoot())
}

public enum MeasurementConfidence {
    /// Confidence in the camera fit of speed and vertical launch. It is capped under 1:
    /// one camera, a short track, and an estimated spin never justify certainty.
    /// The carry model has its own error on top of this, described in the app.
    public static func score(
        frameCount: Int,
        frameRate: Double,
        residualMetres: Double,
        addressFrames: Int
    ) -> Double {
        var confidence = 0.97
        switch frameCount {
        case ..<3: confidence *= 0.35
        case 3...4: confidence *= 0.72
        case 5...6: confidence *= 0.88
        default: break
        }
        if frameRate < 90 {
            confidence *= 0.75
        } else if frameRate < 180 {
            confidence *= 0.90
        }
        if addressFrames < 2 {
            confidence *= 0.80
        }
        if residualMetres > 0.002 {
            let penalty = min(0.75, (residualMetres - 0.002) * 25)
            confidence *= (1 - penalty)
        }
        return min(0.97, max(0.05, confidence))
    }
}

public enum LaunchFitter {
    /// Fits ball speed and launch from world-space samples that start at rest.
    /// The straight-line slope is the velocity at the middle of the window.
    /// Gravity, and a drag estimate from the base drag coefficient, are integrated
    /// back to the first sample so the reported speed is the launch speed.
    public static func fit(
        samples: [WorldSample],
        frameRate: Double,
        airDensity: Double,
        cameraDistanceMetres: Double,
        cameraSide: CameraSide,
        addressFrames: Int = 2
    ) -> LaunchEstimate? {
        guard samples.count >= 3 else { return nil }
        let times = samples.map(\.time)
        let span = (times.last ?? 0) - (times.first ?? 0)
        guard span > 1e-4 else { return nil }

        guard let fitX = linearFit(xs: times, ys: samples.map { $0.point.x }),
              let fitY = linearFit(xs: times, ys: samples.map { $0.point.y }) else {
            return nil
        }

        let mid = span / 2
        var velocityX = fitX.slope
        var velocityY = fitY.slope
        let speed = (velocityX * velocityX + velocityY * velocityY).squareRoot()
        guard speed > 0.5 else { return nil }

        // Drag opposes the mid-window velocity. Correcting back by `a * mid` recovers the launch.
        let dynamic = 0.5 * airDensity * GolfBall.crossSectionM2 / GolfBall.massKg
        let dragAccel = dynamic * FlightModel.Aero.cd0 * speed * speed
        let dragX = -dragAccel * velocityX / speed
        let dragY = -dragAccel * velocityY / speed
        velocityX -= dragX * mid
        velocityY -= (dragY - GolfBall.gravity) * mid

        let launchSpeed = (velocityX * velocityX + velocityY * velocityY).squareRoot()
        guard launchSpeed.isFinite, launchSpeed > 0.5 else { return nil }
        let launchDeg = atan2(velocityY, velocityX) * 180 / .pi
        let residual = (fitX.rms * fitX.rms + fitY.rms * fitY.rms).squareRoot()

        let direction = horizontalLaunch(
            samples: samples,
            planeSpeed: launchSpeed,
            cameraDistanceMetres: cameraDistanceMetres,
            cameraSide: cameraSide
        )

        var confidence = MeasurementConfidence.score(
            frameCount: samples.count,
            frameRate: frameRate,
            residualMetres: residual,
            addressFrames: addressFrames
        )
        let mph = Units.mph(metresPerSecond: launchSpeed)
        if mph < 20 || mph > 220 {
            confidence *= 0.55
        }

        return LaunchEstimate(
            ballSpeedMps: launchSpeed,
            ballSpeedMph: mph,
            verticalLaunchDeg: launchDeg,
            horizontalLaunchDeg: direction.degrees,
            directionConfidence: direction.confidence,
            measurementConfidence: confidence,
            residualMetres: residual,
            frameCount: samples.count
        )
    }

    private static func horizontalLaunch(
        samples: [WorldSample],
        planeSpeed: Double,
        cameraDistanceMetres: Double,
        cameraSide: CameraSide
    ) -> (degrees: Double?, confidence: Double) {
        let usable = samples.compactMap { sample -> (Double, Double)? in
            guard let radius = sample.radiusPx, radius > 1 else { return nil }
            return (sample.time, radius)
        }
        guard usable.count >= 4, planeSpeed > 1, cameraDistanceMetres > 0.2 else {
            return (nil, 0)
        }
        guard let fit = linearFit(xs: usable.map(\.0), ys: usable.map(\.1)) else {
            return (nil, 0)
        }
        let meanRadius = usable.map(\.1).reduce(0, +) / Double(usable.count)
        guard meanRadius > 1 else { return (nil, 0) }
        // r ∝ 1/Z, so a growing image means the ball is approaching the lens.
        let rangeRate = -cameraDistanceMetres * (fit.slope / meanRadius)
        let towardCamera = -rangeRate
        let phi = atan2(towardCamera, planeSpeed)
        var degrees = phi * 180 / .pi
        switch cameraSide {
        case .rightOfTarget:
            break
        case .leftOfTarget:
            degrees = -degrees
        }
        let relative = fit.rms / meanRadius
        var confidence = max(0, 1 - relative * 12)
        if usable.count < 5 { confidence *= 0.6 }
        if abs(degrees) > 20 {
            return (nil, 0)
        }
        if confidence < 0.45 {
            return (nil, confidence)
        }
        return (degrees, confidence)
    }
}
