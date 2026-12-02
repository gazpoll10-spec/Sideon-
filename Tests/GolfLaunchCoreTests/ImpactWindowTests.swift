import XCTest
@testable import GolfLaunchCore

final class ImpactWindowTests: XCTestCase {
    func testFaceOnIsNotTheTrackingSetup() {
        XCTAssertTrue(CameraPlacement.sideOn.isTrackingSetup)
        XCTAssertFalse(CameraPlacement.faceOn.isTrackingSetup)
        XCTAssertTrue(CameraPlacement.faceOn.guidance.contains("clubface"))
    }

    func testWindowKeepsHalfASecondEachSideOfImpact() {
        let times = (0..<300).map { Double($0) / 240 }
        let slice = ImpactWindow.slice(times: times, impact: 0.80)
        XCTAssertNotNil(slice)
        let kept = slice!.indices.map { times[$0] }
        XCTAssertGreaterThanOrEqual(kept.first ?? 0, 0.80 - 0.5 - 0.01)
        XCTAssertLessThanOrEqual(kept.last ?? 0, 0.80 + 0.5 + 0.01)
        XCTAssertGreaterThan(kept.count, 200)
        let impactTime = times[slice!.indices[slice!.impactIndex]]
        XCTAssertEqual(impactTime, 0.80, accuracy: 1.0 / 240)
    }

    func testWindowClampsToTheFramesThatExist() {
        let times = [0.0, 0.1, 0.2, 0.3]
        let slice = ImpactWindow.slice(times: times, impact: 0.05, before: 0.5, after: 0.5)
        XCTAssertEqual(slice?.indices, [0, 1, 2, 3])
        XCTAssertEqual(slice?.impactIndex, 0)
    }

    func testEmptyTimesMakeNoClip() {
        XCTAssertNil(ImpactWindow.slice(times: [], impact: 1))
    }
}
