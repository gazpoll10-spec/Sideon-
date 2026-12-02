import XCTest
@testable import GolfLaunchCore

final class FlightModelTests: XCTestCase {
    private let environment = Environment.reference

    func testReferenceDriverCarryIsInThePublishedWindow() {
        let flight = FlightModel.predict(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            horizontalLaunchDeg: 0,
            spinRpm: 2700,
            environment: environment
        )

        XCTAssertTrue(flight.didLand)
        XCTAssertGreaterThan(flight.carryYards, 270, "carry was \(flight.carryYards)")
        XCTAssertLessThan(flight.carryYards, 280, "carry was \(flight.carryYards)")
        XCTAssertGreaterThan(flight.apexYards, 25, "apex was \(flight.apexYards)")
        XCTAssertLessThan(flight.apexYards, 42, "apex was \(flight.apexYards)")
        XCTAssertGreaterThan(flight.descentAngleDeg, 32, "descent was \(flight.descentAngleDeg)")
        XCTAssertLessThan(flight.descentAngleDeg, 46, "descent was \(flight.descentAngleDeg)")
        XCTAssertGreaterThan(flight.flightTimeSeconds, 4)
        XCTAssertLessThan(flight.flightTimeSeconds, 9)
        XCTAssertGreaterThan(flight.rollYards, 8, "roll was \(flight.rollYards)")
        XCTAssertLessThan(flight.rollYards, 30, "roll was \(flight.rollYards)")
        XCTAssertEqual(flight.totalYards, flight.carryYards + flight.rollYards, accuracy: 0.01)
        XCTAssertEqual(flight.offlineYards, 0, accuracy: 0.001)
        XCTAssertTrue(flight.samples.allSatisfy { $0.heightMetres >= -0.001 && $0.downrangeMetres.isFinite })
        XCTAssertGreaterThan(flight.samples.count, 20)
    }

    func testIronAndWedgeCarriesStayPlausible() {
        let seven = FlightModel.predict(
            ballSpeedMph: 120,
            verticalLaunchDeg: 16.3,
            spinRpm: 7100,
            environment: environment
        )
        XCTAssertTrue((155...185).contains(seven.carryYards), "7-iron carry \(seven.carryYards)")
        XCTAssertLessThan(seven.rollYards, 15)

        let wedge = FlightModel.predict(
            ballSpeedMph: 102,
            verticalLaunchDeg: 24.2,
            spinRpm: 9300,
            environment: environment
        )
        XCTAssertTrue((115...150).contains(wedge.carryYards), "wedge carry \(wedge.carryYards)")
        XCTAssertLessThan(wedge.rollYards, 8)
        XCTAssertLessThan(wedge.carryYards, seven.carryYards)
    }

    func testBackspinAddsCarryVersusNoSpin() {
        let spinning = FlightModel.predict(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            spinRpm: 2700,
            environment: environment
        )
        let knuckle = FlightModel.predict(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            spinRpm: 0,
            environment: environment
        )
        XCTAssertGreaterThan(spinning.carryYards, knuckle.carryYards + 50)
        XCTAssertGreaterThan(spinning.apexYards, knuckle.apexYards + 10)
    }

    func testAirAndWindMoveCarryTheRightWay() {
        let calm = FlightModel.predict(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            spinRpm: 2700,
            environment: environment
        )
        var high = environment
        high.altitudeMetres = 1500
        let atAltitude = FlightModel.predict(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            spinRpm: 2700,
            environment: high
        )
        XCTAssertGreaterThan(atAltitude.carryYards, calm.carryYards + 8)

        var cold = environment
        cold.temperatureC = 5
        var warm = environment
        warm.temperatureC = 30
        let coldCarry = FlightModel.predict(
            ballSpeedMph: 167, verticalLaunchDeg: 10.9, spinRpm: 2700, environment: cold
        ).carryYards
        let warmCarry = FlightModel.predict(
            ballSpeedMph: 167, verticalLaunchDeg: 10.9, spinRpm: 2700, environment: warm
        ).carryYards
        XCTAssertLessThan(coldCarry, warmCarry)

        var head = environment
        head.windAlongTargetMps = -Units.metresPerSecond(mph: 10)
        var tail = environment
        tail.windAlongTargetMps = Units.metresPerSecond(mph: 10)
        let headCarry = FlightModel.predict(
            ballSpeedMph: 167, verticalLaunchDeg: 10.9, spinRpm: 2700, environment: head
        ).carryYards
        let tailCarry = FlightModel.predict(
            ballSpeedMph: 167, verticalLaunchDeg: 10.9, spinRpm: 2700, environment: tail
        ).carryYards
        XCTAssertLessThan(headCarry, calm.carryYards - 8)
        XCTAssertGreaterThan(tailCarry, calm.carryYards)
    }

    func testFirmnessChangesRollOnly() {
        func rolled(_ firmness: FairwayFirmness) -> FlightResult {
            var conditions = environment
            conditions.firmness = firmness
            return FlightModel.predict(
                ballSpeedMph: 167,
                verticalLaunchDeg: 10.9,
                spinRpm: 2700,
                environment: conditions
            )
        }
        let soft = rolled(.soft)
        let normal = rolled(.normal)
        let firm = rolled(.firm)
        XCTAssertEqual(soft.carryYards, normal.carryYards, accuracy: 0.01)
        XCTAssertEqual(firm.carryYards, normal.carryYards, accuracy: 0.01)
        XCTAssertLessThan(soft.rollYards, normal.rollYards)
        XCTAssertGreaterThan(firm.rollYards, normal.rollYards)
    }

    func testOfflineIsCarryTimesSineAndDoesNotChangeCarry() {
        let straight = FlightModel.predict(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            horizontalLaunchDeg: 0,
            spinRpm: 2700,
            environment: environment
        )
        let pushed = FlightModel.predict(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            horizontalLaunchDeg: 5,
            spinRpm: 2700,
            environment: environment
        )
        XCTAssertEqual(pushed.carryYards, straight.carryYards, accuracy: 0.05)
        let expected = straight.carryYards * sin(5 * .pi / 180)
        XCTAssertEqual(pushed.offlineYards, expected, accuracy: 0.05)
        XCTAssertGreaterThan(pushed.offlineYards, 0)
    }

    func testSkimmingBallWithoutSpinOrLaunchDoesNotFly() {
        let skim = FlightModel.predict(
            ballSpeedMph: 100,
            verticalLaunchDeg: 0,
            spinRpm: 0,
            environment: environment
        )
        XCTAssertLessThan(skim.carryYards, 2, "carry was \(skim.carryYards)")
    }

    func testReferenceAirDensity() {
        let density = environment.airDensity
        XCTAssertGreaterThan(density, 1.18)
        XCTAssertLessThan(density, 1.22)
        let dry = AirDensity.kilogramsPerCubicMetre(temperatureC: 20, altitudeMetres: 0, relativeHumidity: 0)
        let wet = AirDensity.kilogramsPerCubicMetre(temperatureC: 20, altitudeMetres: 0, relativeHumidity: 1)
        let high = AirDensity.kilogramsPerCubicMetre(temperatureC: 20, altitudeMetres: 1500, relativeHumidity: 0.5)
        XCTAssertGreaterThan(dry, wet)
        XCTAssertGreaterThan(density, high)
    }

    func testPlanViewIsAStraightRayWhenTheSpinAxisIsZero() {
        let pushed = FlightModel.predict(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            horizontalLaunchDeg: 5,
            spinRpm: 2700,
            spinAxisDeg: 0,
            environment: environment
        )
        let landing = pushed.samples.last
        XCTAssertEqual(landing?.offlineMetres ?? -1, Units.metres(yards: pushed.carryYards) * sin(5 * .pi / 180), accuracy: 0.05)
        for sample in pushed.samples where sample.alongTargetMetres > 1 {
            let expected = sample.alongTargetMetres * tan(5 * .pi / 180)
            XCTAssertEqual(sample.offlineMetres, expected, accuracy: 0.05)
        }
        XCTAssertEqual(pushed.offlineYards, pushed.carryYards * sin(5 * .pi / 180), accuracy: 0.05)
    }

    func testSpinAxisBendsThePlanViewToTheRight() {
        let straight = FlightModel.predict(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            horizontalLaunchDeg: 4,
            spinRpm: 2700,
            spinAxisDeg: 0,
            environment: environment
        )
        let fade = FlightModel.predict(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            horizontalLaunchDeg: 4,
            spinRpm: 2700,
            spinAxisDeg: 6,
            environment: environment
        )
        XCTAssertGreaterThan(fade.offlineYards, straight.offlineYards + 2)
        XCTAssertEqual(fade.carryYards, straight.carryYards, accuracy: 0.05)
        let landing = fade.samples.last!
        let mid = fade.samples[fade.samples.count / 2]
        let finalRatio = landing.offlineMetres / max(landing.alongTargetMetres, 1)
        let midRatio = mid.offlineMetres / max(mid.alongTargetMetres, 1)
        XCTAssertGreaterThan(finalRatio, midRatio + 0.002)
        XCTAssertGreaterThan(fade.finishAlongTargetYards, fade.carryYards * cos(4 * .pi / 180))
    }

    func testOldFlightSamplesDecodeWithoutLateralFields() throws {
        let json = #"[{"timeSeconds":0.1,"downrangeMetres":12,"heightMetres":3}]"#
        let decoded = try JSONDecoder().decode([FlightSample].self, from: Data(json.utf8))
        XCTAssertEqual(decoded[0].offlineMetres, 0)
        XCTAssertEqual(decoded[0].alongTargetMetres, 12)
    }

    func testPremiumNormalisationMatchesTheReferenceAir() {
        let raw = FlightModel.predict(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            spinRpm: 2700,
            environment: .reference
        )
        let normalised = Normalisation.flight(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            spinRpm: 2700,
            ball: .premium
        )
        XCTAssertEqual(normalised.carryYards, raw.carryYards, accuracy: 0.05)
        XCTAssertEqual(normalised.apexYards, raw.apexYards, accuracy: 0.05)
    }

    func testAltitudeAndWindNormaliseBackToStillSeaLevelAir() {
        var high = Environment.reference
        high.altitudeMetres = 1500
        high.windAlongTargetMps = Units.metresPerSecond(mph: 12)
        let raw = FlightModel.predict(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            spinRpm: 2700,
            environment: high
        )
        let sea = FlightModel.predict(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            spinRpm: 2700,
            environment: .reference
        )
        let normalised = Normalisation.flight(
            ballSpeedMph: 167,
            verticalLaunchDeg: 10.9,
            spinRpm: 2700,
            ball: .premium
        )
        XCTAssertGreaterThan(abs(raw.carryYards - sea.carryYards), 8)
        XCTAssertEqual(normalised.carryYards, sea.carryYards, accuracy: 0.05)
    }

    func testRangeBallsFlyShorterThanAPremiumBall() {
        let premium = Normalisation.flight(ballSpeedMph: 150, verticalLaunchDeg: 12, spinRpm: 3500, ball: .premium)
        let range = Normalisation.flight(ballSpeedMph: 150, verticalLaunchDeg: 12, spinRpm: 3500, ball: .range)
        let limited = Normalisation.flight(ballSpeedMph: 150, verticalLaunchDeg: 12, spinRpm: 3500, ball: .limitedFlight)
        XCTAssertLessThan(range.carryYards, premium.carryYards * 0.97)
        XCTAssertLessThan(limited.carryYards, range.carryYards * 0.90)
        XCTAssertEqual(range.spinRpmUsed, 3500 * BallType.range.spinFactor, accuracy: 0.01)
    }

    func testCorrectionMovesPartWayAndStaysInsideBounds() {
        let once = CorrectionFit.incorporate(
            previous: .identity,
            predictedBallSpeed: 160,
            predictedLaunchDeg: 11,
            predictedCarry: 260,
            referenceBallSpeed: 168,
            referenceLaunchDeg: 10,
            referenceCarry: 247
        )
        XCTAssertEqual(once.sampleCount, 1)
        XCTAssertEqual(once.ballSpeedMultiplier, CorrectionFit.blend(1, 168 / 160), accuracy: 1e-9)
        XCTAssertEqual(once.carryMultiplier, CorrectionFit.blend(1, 247 / 260), accuracy: 1e-9)
        XCTAssertLessThan(once.launchMultiplier, 1)
        let extreme = CorrectionFit.incorporate(
            previous: .identity,
            predictedBallSpeed: 100,
            predictedLaunchDeg: 10,
            predictedCarry: 100,
            referenceBallSpeed: 200,
            referenceLaunchDeg: 30,
            referenceCarry: 10
        )
        XCTAssertEqual(extreme.ballSpeedMultiplier, ClubCorrection.bounds.upperBound, accuracy: 1e-9)
        XCTAssertEqual(extreme.carryMultiplier, ClubCorrection.bounds.lowerBound, accuracy: 1e-9)
        let carryOnly = CorrectionFit.incorporate(
            previous: once,
            predictedBallSpeed: 160,
            predictedLaunchDeg: 11,
            predictedCarry: 260,
            referenceBallSpeed: nil,
            referenceLaunchDeg: nil,
            referenceCarry: 250
        )
        XCTAssertEqual(carryOnly.ballSpeedMultiplier, once.ballSpeedMultiplier, accuracy: 1e-9)
        XCTAssertEqual(carryOnly.sampleCount, 2)
    }

    func testSpinAxisEstimateFollowsTheLaunchAndCaps() {
        XCTAssertEqual(SpinAxisEstimator.estimatedDegrees(horizontalLaunchDeg: 0), 0)
        XCTAssertGreaterThan(SpinAxisEstimator.estimatedDegrees(horizontalLaunchDeg: 4), 0)
        XCTAssertLessThan(SpinAxisEstimator.estimatedDegrees(horizontalLaunchDeg: -4), 0)
        XCTAssertEqual(SpinAxisEstimator.estimatedDegrees(horizontalLaunchDeg: 40), SpinAxisEstimator.maximumDegrees)
    }

    func testTrackManCSVToleratesNamesUnitsAndPairing() {
        let csv = """
        Club,Club Speed (km/h),Ball Speed (km/h),Launch Angle,Launch Direction,Spin Rate,Spin Axis,Carry (m),Total (m),Side (m)
        Driver,175,250,11.2,1.5,2600,2.0,230,245,4
        7 Iron,145,190,16.0,-0.4,7000,-1,150,155,-2
        """
        let parsed = TrackManCSV.parse(csv)
        XCTAssertEqual(parsed.shots.count, 2)
        XCTAssertEqual(parsed.shots[0].club, .driver)
        XCTAssertEqual(parsed.shots[0].ballSpeedMph ?? 0, 250 * 0.62137119223733, accuracy: 0.01)
        XCTAssertEqual(parsed.shots[0].carryYards ?? 0, 230 * 1.0936132983377, accuracy: 0.01)
        XCTAssertEqual(parsed.shots[1].club, .iron7)
        XCTAssertEqual(parsed.shots[1].offlineYards ?? 0, -2 * 1.0936132983377, accuracy: 0.01)
        XCTAssertFalse(parsed.warnings.isEmpty)

        let sideon = [
            ComparedShot(club: .driver, createdAt: Date(timeIntervalSince1970: 1), ballSpeedMph: 150, launchDeg: 11, directionDeg: 1, spinRpm: 2500, carryYards: 250, totalYards: 265, offlineYards: 4),
            ComparedShot(club: .iron7, createdAt: Date(timeIntervalSince1970: 2), ballSpeedMph: 118, launchDeg: 16.4, directionDeg: 0, spinRpm: 7100, carryYards: 165, totalYards: 172, offlineYards: -1)
        ]
        let paired = ShotComparison.pairs(sideon: sideon, trackman: parsed.shots, offset: 0)
        XCTAssertEqual(paired.count, 2)
        let skipped = ShotComparison.pairs(sideon: sideon, trackman: parsed.shots, offset: 1)
        XCTAssertEqual(skipped.count, 1)
        XCTAssertEqual(skipped[0].sideon.club, .driver)
        let carry = ShotComparison.errors(paired).first { $0.name == "Carry" }
        XCTAssertEqual(carry?.count, 2)
        XCTAssertNotNil(carry?.rms)
        let suggestions = ShotComparison.suggestedCorrections(paired)
        XCTAssertEqual(suggestions[.driver]?.sampleCount, 1)
        XCTAssertNotEqual(suggestions[.driver]?.carryMultiplier, 1)
    }

    func testUnits() {
        XCTAssertEqual(Units.metresPerSecond(mph: 167), 167 * 1609.344 / 3600, accuracy: 1e-9)
        XCTAssertEqual(Units.yards(metres: 0.9144), 1, accuracy: 1e-12)
        XCTAssertEqual(Units.mph(metresPerSecond: Units.metresPerSecond(mph: 90)), 90, accuracy: 1e-9)
    }
}
