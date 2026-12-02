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

    func testUnits() {
        XCTAssertEqual(Units.metresPerSecond(mph: 167), 167 * 1609.344 / 3600, accuracy: 1e-9)
        XCTAssertEqual(Units.yards(metres: 0.9144), 1, accuracy: 1e-12)
        XCTAssertEqual(Units.mph(metresPerSecond: Units.metresPerSecond(mph: 90)), 90, accuracy: 1e-9)
    }
}
