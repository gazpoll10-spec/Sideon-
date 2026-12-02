import XCTest
@testable import GolfLaunchCore

final class DetectorTests: XCTestCase {
    func testRotationTurnsTheTopLeftClockwise() {
        let image = GrayImage(width: 3, height: 2, pixels: [1, 2, 3, 4, 5, 6])
        let turned = image.rotated(clockwiseQuarters: 1)
        XCTAssertEqual(turned.width, 2)
        XCTAssertEqual(turned.height, 3)
        XCTAssertEqual(turned.pixel(1, 0), 1)
        XCTAssertEqual(turned.pixel(0, 0), 4)
        XCTAssertEqual(turned.pixel(1, 2), 3)
        XCTAssertEqual(image.rotated(clockwiseQuarters: 0).pixels, image.pixels)
        XCTAssertEqual(image.rotated(clockwiseQuarters: 4).pixels, image.pixels)
    }

    func testForcedBallIsOnlyAFallback() {
        let start = Vec2(50, 60)
        var frames: [GrayImage] = []
        var times: [Double] = []
        for index in 0..<8 {
            var image = GrayImage(width: 220, height: 140, fill: 8)
            let moved = index >= 4
            let center = moved
                ? Vec2(start.x + Double(index - 3) * 22, start.y - Double(index - 3) * 4)
                : start
            image.fillCircle(center: center, radius: 10, value: 240)
            frames.append(image)
            times.append(Double(index) / 120)
        }
        let forced = DetectedBall(center: start, radius: 28, score: 1)
        let tracked = BallTracker.track(
            frames: frames,
            times: times,
            options: TrackerOptions(flightDirection: .imageRight, forcedBall: forced)
        )
        guard case .success(let track) = tracked else {
            XCTFail("expected a track")
            return
        }
        // Detection beats the forced radius when the ball is actually visible.
        XCTAssertEqual(track.restRadius, 10, accuracy: 1.5)
    }

    func testFindsASyntheticBallAndRejectsAClippedOne() {
        let image = GrayImage.filledCircle(
            width: 200,
            height: 160,
            center: Vec2(80, 90),
            radius: 15,
            value: 250,
            background: 12
        )
        let ball = BallDetector.findBall(in: image)
        XCTAssertNotNil(ball)
        XCTAssertEqual(ball?.center.x ?? 0, 80, accuracy: 0.6)
        XCTAssertEqual(ball?.center.y ?? 0, 90, accuracy: 0.6)
        XCTAssertEqual(ball?.radius ?? 0, 15, accuracy: 1.0)

        let clipped = GrayImage.filledCircle(
            width: 200,
            height: 160,
            center: Vec2(6, 80),
            radius: 16,
            value: 250,
            background: 12
        )
        XCTAssertNil(BallDetector.findBall(in: clipped))
    }

    func testDownscaleKeepsTheLongSideUnderTheLimit() {
        let image = GrayImage(width: 90, height: 45, fill: 40)
        let small = image.downscaled(maxDimension: 30)
        XCTAssertEqual(small.width, 30)
        XCTAssertEqual(small.height, 15)
        XCTAssertEqual(small.pixel(0, 0), 40)
        XCTAssertEqual(image.downscaled(maxDimension: 200).width, 90)
    }

    func testStillFramesDoNotInventAnImpact() {
        let frame = GrayImage.filledCircle(
            width: 180,
            height: 120,
            center: Vec2(50, 70),
            radius: 12,
            value: 240,
            background: 8
        )
        let frames = Array(repeating: frame, count: 6)
        let times = (0..<6).map { Double($0) / 240 }
        let result = BallTracker.track(
            frames: frames,
            times: times,
            options: TrackerOptions(flightDirection: .imageRight)
        )
        XCTAssertEqual(result, .failure(.noImpact))
    }

    func testBlankFramesReportNoBall() {
        let frames = Array(repeating: GrayImage(width: 80, height: 60, fill: 0), count: 5)
        let times = (0..<5).map { Double($0) / 120 }
        let result = BallTracker.track(
            frames: frames,
            times: times,
            options: TrackerOptions(flightDirection: .imageRight)
        )
        XCTAssertEqual(result, .failure(.ballNotFound))
    }

    func testSyntheticFlightRecoversSpeedAndLaunch() {
        let width = 900
        let height = 500
        let radius = 16.0
        let framesPerSecond = 240.0
        let metresPerPixel = GolfBall.diameterMetres / (radius * 2)
        let stepPixels = 112.0
        let angle = 15.0 * Double.pi / 180
        let stepX = stepPixels * cos(angle)
        let stepY = -stepPixels * sin(angle)
        let start = Vec2(70, 390)

        var frames: [GrayImage] = []
        var times: [Double] = []
        let restCount = 5
        let flightCount = 5
        for index in 0..<(restCount + flightCount) {
            var image = GrayImage(width: width, height: height, fill: 10)
            let flightIndex = index - restCount
            let center: Vec2
            if flightIndex >= 0 {
                center = Vec2(start.x + stepX * Double(flightIndex + 1), start.y + stepY * Double(flightIndex + 1))
                // A club-shaped blob near the start, separate from the ball, on the first flight frames.
                if flightIndex < 2 {
                    image.fillRect(minX: 40, minY: 420, maxX: 96, maxY: 432, value: 230)
                }
            } else {
                center = start
            }
            image.fillCircle(center: center, radius: radius, value: 245)
            frames.append(image)
            times.append(Double(index) / framesPerSecond)
        }

        let tracked = BallTracker.track(
            frames: frames,
            times: times,
            options: TrackerOptions(flightDirection: .imageRight, seed: start)
        )
        guard case .success(let track) = tracked else {
            XCTFail("tracker failed: \(tracked)")
            return
        }
        XCTAssertGreaterThanOrEqual(track.flight.count, 3)
        XCTAssertEqual(track.restPixel.x, start.x, accuracy: 1.0)
        XCTAssertEqual(track.restPixel.y, start.y, accuracy: 1.0)

        let calibration = Calibration.fromBallDiameter(
            diameterPixels: track.restRadius * 2,
            cameraDistanceMetres: 2.5,
            flightDirection: .imageRight,
            cameraSide: .rightOfTarget
        )
        XCTAssertNotNil(calibration)
        let shot = try? ShotAnalyzer.analyze(
            track: track,
            calibration: calibration!,
            club: .iron7,
            environment: .reference,
            frameRate: framesPerSecond
        ).get()

        let trueSpeed = stepPixels * metresPerPixel * framesPerSecond
        // The analyser calibrates from the detected diameter, so scale error is part of the result.
        let scale = (track.restRadius * 2) / (radius * 2)
        XCTAssertEqual(scale, 1, accuracy: 0.08)
        let measured = Units.metresPerSecond(mph: shot?.ballSpeedMph ?? 0)
        XCTAssertEqual(measured, trueSpeed, accuracy: trueSpeed * 0.06)
        XCTAssertEqual(shot?.verticalLaunchDeg ?? 0, 15, accuracy: 1.5)
        XCTAssertGreaterThan(shot?.measurementConfidence ?? 0, 0.5)
        XCTAssertGreaterThan(shot?.flight.carryYards ?? 0, 50)
    }
}
