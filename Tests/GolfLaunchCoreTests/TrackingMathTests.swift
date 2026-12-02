import XCTest
@testable import GolfLaunchCore

final class TrackingMathTests: XCTestCase {
    func testBallDiameterAndReferenceCalibration() {
        let fromBall = Calibration.fromBallDiameter(
            diameterPixels: 20,
            cameraDistanceMetres: 2.5,
            flightDirection: .imageRight,
            cameraSide: .rightOfTarget
        )
        XCTAssertEqual(fromBall?.metresPerPixel ?? 0, GolfBall.diameterMetres / 20, accuracy: 1e-12)
        XCTAssertNil(Calibration.fromBallDiameter(
            diameterPixels: 0.5,
            cameraDistanceMetres: 2.5,
            flightDirection: .imageRight,
            cameraSide: .rightOfTarget
        ))

        let fromStick = Calibration.fromReferenceLength(
            pixelLength: 100,
            metres: 0.5,
            cameraDistanceMetres: 2.5,
            flightDirection: .imageLeft,
            cameraSide: .leftOfTarget
        )
        XCTAssertEqual(fromStick?.metresPerPixel ?? 0, 0.005, accuracy: 1e-12)
        XCTAssertNil(Calibration.fromReferenceLength(
            pixelLength: 10,
            metres: 0,
            cameraDistanceMetres: 2.5,
            flightDirection: .imageRight,
            cameraSide: .rightOfTarget
        ))
    }

    func testImageYDownBecomesWorldUp() {
        let calibration = Calibration.fromBallDiameter(
            diameterPixels: 40,
            cameraDistanceMetres: 2.5,
            flightDirection: .imageRight,
            cameraSide: .rightOfTarget
        )!
        let rest = Vec2(100, 200)
        // Ten pixels right and ten pixels up in the image (image y decreases upward).
        let world = calibration.worldDisplacement(from: rest, to: Vec2(110, 190))
        let metres = 10 * calibration.metresPerPixel
        XCTAssertEqual(world.x, metres, accuracy: 1e-12)
        XCTAssertEqual(world.y, metres, accuracy: 1e-12)

        var left = calibration
        left.flightDirection = .imageLeft
        let worldLeft = left.worldDisplacement(from: rest, to: Vec2(90, 190))
        XCTAssertEqual(worldLeft.x, metres, accuracy: 1e-12)
        XCTAssertEqual(worldLeft.y, metres, accuracy: 1e-12)
    }

    func testImpactIgnoresASingleSpike() {
        var positions = [Vec2](repeating: Vec2(40, 80), count: 6)
        positions.append(Vec2(55, 80))
        positions.append(contentsOf: [Vec2](repeating: Vec2(40, 80), count: 4))
        XCTAssertNil(ImpactDetector.detect(positions: positions, restRadius: 12))
    }

    func testImpactFindsTheFirstSustainedDeparture() {
        var positions: [Vec2] = []
        for index in 0..<8 {
            let jitter = (index % 2 == 0) ? 0.2 : -0.15
            positions.append(Vec2(100 + jitter, 80))
        }
        positions.append(Vec2(108, 78))
        positions.append(Vec2(120, 74))
        positions.append(Vec2(136, 69))
        let impact = ImpactDetector.detect(positions: positions, restRadius: 10)
        XCTAssertEqual(impact, 8)
    }

    func testVacuumFitRecoversLaunch() {
        let speed = 50.0
        let angle = 15.0 * Double.pi / 180
        let vx = speed * cos(angle)
        let vy = speed * sin(angle)
        let gravity = GolfBall.gravity
        var samples: [WorldSample] = []
        for index in 0..<8 {
            let time = Double(index) / 240
            let x = vx * time
            let y = vy * time - 0.5 * gravity * time * time
            samples.append(WorldSample(time: time, point: Vec2(x, y), radiusPx: 16))
        }
        let fit = LaunchFitter.fit(
            samples: samples,
            frameRate: 240,
            airDensity: 0,
            cameraDistanceMetres: 2.5,
            cameraSide: .rightOfTarget,
            addressFrames: 4
        )
        XCTAssertNotNil(fit)
        XCTAssertEqual(fit?.ballSpeedMps ?? 0, speed, accuracy: 0.4)
        XCTAssertEqual(fit?.verticalLaunchDeg ?? 0, 15, accuracy: 0.35)
        XCTAssertLessThan(fit?.residualMetres ?? 1, 0.01)
    }

    func testGrowingBallResolvesAPush() {
        // In-plane motion is 60 m/s horizontally. Radius growth matches 5 m/s toward the camera.
        let plane = 60.0
        var samples: [WorldSample] = []
        for index in 0..<8 {
            let time = Double(index) / 200
            let radius = 20 + 40 * time
            samples.append(WorldSample(time: time, point: Vec2(plane * time, 0), radiusPx: radius))
        }
        let right = LaunchFitter.fit(
            samples: samples,
            frameRate: 200,
            airDensity: 0,
            cameraDistanceMetres: 2.5,
            cameraSide: .rightOfTarget,
            addressFrames: 3
        )
        // Gravity correction on a flat track invents a small upward component, so the
        // in-plane speed is a touch over 60. The angle we asked the radius to encode is atan(5/60).
        XCTAssertNotNil(right?.horizontalLaunchDeg)
        XCTAssertEqual(right?.horizontalLaunchDeg ?? 0, atan2(5, plane) * 180 / .pi, accuracy: 1.2)
        XCTAssertGreaterThan(right?.directionConfidence ?? 0, 0.45)

        let left = LaunchFitter.fit(
            samples: samples,
            frameRate: 200,
            airDensity: 0,
            cameraDistanceMetres: 2.5,
            cameraSide: .leftOfTarget,
            addressFrames: 3
        )
        XCTAssertLessThan(left?.horizontalLaunchDeg ?? 0, 0)
    }

    func testNoisyRadiusDoesNotInventADirection() {
        var samples: [WorldSample] = []
        let radii = [14.0, 18.0, 11.0, 20.0, 9.0, 17.0]
        for (index, radius) in radii.enumerated() {
            let time = Double(index) / 240
            samples.append(WorldSample(time: time, point: Vec2(40 * time, 6 * time), radiusPx: radius))
        }
        let fit = LaunchFitter.fit(
            samples: samples,
            frameRate: 240,
            airDensity: 0,
            cameraDistanceMetres: 2.5,
            cameraSide: .rightOfTarget
        )
        XCTAssertNil(fit?.horizontalLaunchDeg)
    }

    func testConfidenceRisesWithFramesAndFallsWithResidual() {
        let clean = MeasurementConfidence.score(frameCount: 8, frameRate: 240, residualMetres: 0.001, addressFrames: 5)
        let short = MeasurementConfidence.score(frameCount: 3, frameRate: 240, residualMetres: 0.001, addressFrames: 5)
        let slow = MeasurementConfidence.score(frameCount: 8, frameRate: 60, residualMetres: 0.001, addressFrames: 5)
        let messy = MeasurementConfidence.score(frameCount: 8, frameRate: 240, residualMetres: 0.02, addressFrames: 5)
        XCTAssertGreaterThan(clean, short)
        XCTAssertGreaterThan(clean, slow)
        XCTAssertGreaterThan(clean, messy)
        XCTAssertLessThan(clean, 1)
        XCTAssertGreaterThan(clean, 0.9)
    }

    func testKalmanPredictsConstantVelocity() {
        var filter = KalmanFilter2D(
            position: Vec2(0, 0),
            velocity: Vec2(10, -2),
            positionSigma: 1,
            velocitySigma: 1
        )
        for _ in 0..<10 {
            filter.predict(dt: 0.1, accelerationSigma: 0)
        }
        XCTAssertEqual(filter.position.x, 10, accuracy: 1e-9)
        XCTAssertEqual(filter.position.y, -2, accuracy: 1e-9)
        XCTAssertEqual(filter.velocity.x, 10, accuracy: 1e-9)
        XCTAssertEqual(filter.velocity.y, -2, accuracy: 1e-9)
    }

    func testKalmanUpdateSnapsToAPreciseMeasurement() {
        var filter = KalmanFilter2D(
            position: .zero,
            velocity: .zero,
            positionSigma: 10,
            velocitySigma: 1
        )
        filter.update(measurement: Vec2(5, -2), measurementSigma: 0.01)
        XCTAssertEqual(filter.position.x, 5, accuracy: 0.05)
        XCTAssertEqual(filter.position.y, -2, accuracy: 0.05)
    }

    func testKalmanTracksANoisyLine() {
        var filter = KalmanFilter2D(
            position: .zero,
            velocity: Vec2(0.5, 1.5),
            positionSigma: 2,
            velocitySigma: 2
        )
        var seed: UInt64 = 1
        func noise() -> Double {
            seed = seed &* 6364136223846793005 &+ 1
            let unit = Double((seed >> 33) % 1000) / 999.0
            return (unit - 0.5) * 0.1
        }
        let step = 0.05
        for index in 1...40 {
            let time = Double(index) * step
            filter.predict(dt: step, accelerationSigma: 0.5)
            let measurement = Vec2(0.5 * time + noise(), 1.5 * time + noise())
            filter.update(measurement: measurement, measurementSigma: 0.08)
        }
        XCTAssertEqual(filter.velocity.x, 0.5, accuracy: 0.15)
        XCTAssertEqual(filter.velocity.y, 1.5, accuracy: 0.15)
    }

    func testSpinEstimatorAndImpliedClubSpeed() {
        let stock = SpinEstimator.backspinRpm(club: .driver, ballSpeedMph: 167, launchDeg: 10.9)
        XCTAssertEqual(stock, 2700, accuracy: 1)
        let harder = SpinEstimator.backspinRpm(club: .driver, ballSpeedMph: 180, launchDeg: 10.9)
        XCTAssertGreaterThan(harder, stock)
        let higher = SpinEstimator.backspinRpm(club: .driver, ballSpeedMph: 167, launchDeg: 16)
        XCTAssertGreaterThan(higher, stock)
        let absurd = SpinEstimator.backspinRpm(club: .driver, ballSpeedMph: 167, launchDeg: 45)
        XCTAssertLessThanOrEqual(absurd, Club.driver.spinRangeRpm.upperBound)

        let seven = SpinEstimator.backspinRpm(club: .iron7, ballSpeedMph: 120, launchDeg: 16.3)
        XCTAssertEqual(seven, 7100, accuracy: 1)

        let clubSpeed = SpinEstimator.impliedClubSpeedMph(ballSpeedMph: 167, club: .driver)
        XCTAssertEqual(clubSpeed, 167 / 1.48, accuracy: 0.01)
        XCTAssertEqual(Club.driver.assumedSmashFactor, 1.48, accuracy: 0.001)
    }

    func testSyntheticTrackFeedsTheFlightModel() {
        let diameterPixels = 32.0
        let calibration = Calibration.fromBallDiameter(
            diameterPixels: diameterPixels,
            cameraDistanceMetres: 2.5,
            flightDirection: .imageRight,
            cameraSide: .rightOfTarget
        )!
        let frame = 1.0 / 240.0
        let stepX = 70.0
        let stepY = -18.0
        var flight: [TrackSample] = []
        for index in 1...5 {
            flight.append(TrackSample(
                time: Double(index) * frame,
                pixel: Vec2(200 + stepX * Double(index), 300 + stepY * Double(index)),
                radius: 16
            ))
        }
        let track = TrackResult(
            restPixel: Vec2(200, 300),
            restRadius: 16,
            restTime: 0,
            addressFrames: 4,
            flight: flight
        )
        let shot = try? ShotAnalyzer.analyze(
            track: track,
            calibration: calibration,
            club: .iron7,
            environment: .reference,
            frameRate: 240
        ).get()
        let metresPerPixel = calibration.metresPerPixel
        let geometric = (hypot(stepX, stepY) * metresPerPixel / frame)
        let measured = Units.metresPerSecond(mph: shot?.ballSpeedMph ?? 0)
        XCTAssertEqual(measured, geometric, accuracy: geometric * 0.04)
        let geometricAngle = atan2(-stepY, stepX) * 180 / .pi
        XCTAssertEqual(shot?.verticalLaunchDeg ?? 0, geometricAngle, accuracy: 1.5)
        XCTAssertGreaterThan(shot?.flight.carryYards ?? 0, 20)
        XCTAssertEqual(shot?.club, .iron7)
        XCTAssertGreaterThan(shot?.estimatedSpinRpm ?? 0, 5000)
        XCTAssertEqual(shot?.assumedSmashFactor ?? 0, Club.iron7.assumedSmashFactor, accuracy: 0.001)
    }
}
