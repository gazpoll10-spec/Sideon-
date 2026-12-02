import Foundation

public struct FlightSample: Codable, Hashable, Sendable, Equatable {
    public var timeSeconds: Double
    /// Distance travelled along the ground in the plane of the initial launch.
    public var downrangeMetres: Double
    public var heightMetres: Double
    /// Right of the target line. Positive is right.
    public var offlineMetres: Double
    /// Distance along the target line.
    public var alongTargetMetres: Double

    public init(
        timeSeconds: Double,
        downrangeMetres: Double,
        heightMetres: Double,
        offlineMetres: Double = 0,
        alongTargetMetres: Double = 0
    ) {
        self.timeSeconds = timeSeconds
        self.downrangeMetres = downrangeMetres
        self.heightMetres = heightMetres
        self.offlineMetres = offlineMetres
        self.alongTargetMetres = alongTargetMetres
    }

    private enum CodingKeys: String, CodingKey {
        case timeSeconds, downrangeMetres, heightMetres, offlineMetres, alongTargetMetres
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        timeSeconds = try container.decode(Double.self, forKey: .timeSeconds)
        downrangeMetres = try container.decode(Double.self, forKey: .downrangeMetres)
        heightMetres = try container.decode(Double.self, forKey: .heightMetres)
        offlineMetres = try container.decodeIfPresent(Double.self, forKey: .offlineMetres) ?? 0
        alongTargetMetres = try container.decodeIfPresent(Double.self, forKey: .alongTargetMetres) ?? downrangeMetres
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(timeSeconds, forKey: .timeSeconds)
        try container.encode(downrangeMetres, forKey: .downrangeMetres)
        try container.encode(heightMetres, forKey: .heightMetres)
        try container.encode(offlineMetres, forKey: .offlineMetres)
        try container.encode(alongTargetMetres, forKey: .alongTargetMetres)
    }
}

public struct FlightResult: Codable, Hashable, Sendable, Equatable {
    public var carryYards: Double
    public var totalYards: Double
    public var rollYards: Double
    public var apexYards: Double
    public var descentAngleDeg: Double
    public var flightTimeSeconds: Double
    /// Landing position right of the target line. Positive is right.
    /// With a zero spin axis this is `carry * sin(horizontal launch)`.
    public var offlineYards: Double
    /// Where the ball finishes after roll, along the target line.
    public var finishAlongTargetYards: Double
    /// Where the ball finishes after roll, right of the target line.
    public var finishOfflineYards: Double
    public var airDensity: Double
    public var spinRpmUsed: Double
    public var didLand: Bool
    public var samples: [FlightSample]

    public init(
        carryYards: Double,
        totalYards: Double,
        rollYards: Double,
        apexYards: Double,
        descentAngleDeg: Double,
        flightTimeSeconds: Double,
        offlineYards: Double,
        finishAlongTargetYards: Double = 0,
        finishOfflineYards: Double = 0,
        airDensity: Double,
        spinRpmUsed: Double,
        didLand: Bool,
        samples: [FlightSample]
    ) {
        self.carryYards = carryYards
        self.totalYards = totalYards
        self.rollYards = rollYards
        self.apexYards = apexYards
        self.descentAngleDeg = descentAngleDeg
        self.flightTimeSeconds = flightTimeSeconds
        self.offlineYards = offlineYards
        self.finishAlongTargetYards = finishAlongTargetYards
        self.finishOfflineYards = finishOfflineYards
        self.airDensity = airDensity
        self.spinRpmUsed = spinRpmUsed
        self.didLand = didLand
        self.samples = samples
    }
}

/// Point-mass flight with quadratic drag and Magnus lift from backspin.
///
/// Coefficients sit in the published range for a dimpled ball (Cd near 0.21 and
/// Cl near 0.14 at a driver's spin parameter) and were checked so that
/// 167 mph, 10.9° and 2700 rpm at 20°C, sea level and 50% humidity
/// carries in the mid-270s yards. Spin is an input. This model does not measure it.
/// A non-zero spin axis bends the plan view. That tilt is an estimate, not a measurement.
public enum FlightModel {
    /// Drag and lift. `S` is the spin parameter `r ω / v`.
    enum Aero {
        static let cd0 = 0.197
        static let cdSpin = 0.165
        static let cdLow = 0.080
        static let speedTransition = 36.9
        static let speedWidth = 7.9
        static let clMax = 0.230
        static let spinScale = 0.083
        /// Spin e-folding time. A drive only loses a few percent of its spin.
        static let spinDecaySeconds = 180.0
        static let stepSeconds = 0.002
        static let sampleStrideSeconds = 0.05
    }

    public static func predict(
        ballSpeedMph: Double,
        verticalLaunchDeg: Double,
        horizontalLaunchDeg: Double = 0,
        spinRpm: Double,
        spinAxisDeg: Double = 0,
        environment: Environment
    ) -> FlightResult {
        let speed = max(0, Units.metresPerSecond(mph: ballSpeedMph))
        let launch = verticalLaunchDeg * .pi / 180
        let density = environment.airDensity
        let spin = spinRpm
        let omega0 = spin * 2 * .pi / 60
        let dynamic = 0.5 * density * GolfBall.crossSectionM2 / GolfBall.massKg

        var x = 0.0
        var y = 0.0
        var vx = speed * cos(launch)
        var vy = speed * sin(launch)
        var time = 0.0
        var apex = 0.0
        let phi = horizontalLaunchDeg * .pi / 180
        // Radians of heading change per metre of path. About 8 yards of extra
        // curve on a drive for a 6° axis, and exactly a straight ray at 0.
        let curvature = (spinAxisDeg * .pi / 180) / 420.0
        var heading = phi
        var north = 0.0
        var east = 0.0
        var samples: [FlightSample] = [
            FlightSample(timeSeconds: 0, downrangeMetres: 0, heightMetres: 0, offlineMetres: 0, alongTargetMetres: 0)
        ]
        var nextSample = Aero.sampleStrideSeconds

        let wind = environment.windAlongTargetMps
        let dt = Aero.stepSeconds
        var didLand = false
        var landingVx = vx
        var landingVy = vy

        func derivatives(time: Double, vx: Double, vy: Double) -> (ax: Double, ay: Double) {
            let airX = vx - wind
            let airY = vy
            let airSpeed = (airX * airX + airY * airY).squareRoot()
            if airSpeed < 1e-8 {
                return (0, -GolfBall.gravity)
            }
            let omega = omega0 * exp(-time / Aero.spinDecaySeconds)
            let spinParameter = GolfBall.radiusMetres * abs(omega) / airSpeed
            let lowSpeedDrag = Aero.cdLow / (1 + exp((airSpeed - Aero.speedTransition) / Aero.speedWidth))
            let dragCoefficient = Aero.cd0 + Aero.cdSpin * spinParameter + lowSpeedDrag
            var liftCoefficient = Aero.clMax * (1 - exp(-spinParameter / Aero.spinScale))
            if omega < 0 { liftCoefficient = -liftCoefficient }

            var ax = -dynamic * dragCoefficient * airSpeed * airX
            var ay = -dynamic * dragCoefficient * airSpeed * airY - GolfBall.gravity
            let lift = dynamic * liftCoefficient * airSpeed * airSpeed
            // Backspin lift is perpendicular to the relative wind, dotted to zero against it.
            ax += lift * (-airY / airSpeed)
            ay += lift * (airX / airSpeed)
            return (ax, ay)
        }

        let maxTime = 12.0
        while time < maxTime {
            let previousX = x
            let previousY = y
            let previousVx = vx
            let previousVy = vy
            let previousTime = time
            let previousNorth = north
            let previousEast = east
            let previousHeading = heading

            let k1 = derivatives(time: time, vx: vx, vy: vy)
            let k2 = derivatives(time: time + dt / 2, vx: vx + k1.ax * dt / 2, vy: vy + k1.ay * dt / 2)
            let k3 = derivatives(time: time + dt / 2, vx: vx + k2.ax * dt / 2, vy: vy + k2.ay * dt / 2)
            let k4 = derivatives(time: time + dt, vx: vx + k3.ax * dt, vy: vy + k3.ay * dt)

            // Position is advanced with the same RK4 weights on velocity, using the
            // velocity derivatives implied by the k accelerations' matching velocities.
            let vx1 = vx
            let vy1 = vy
            let vx2 = vx + k1.ax * dt / 2
            let vy2 = vy + k1.ay * dt / 2
            let vx3 = vx + k2.ax * dt / 2
            let vy3 = vy + k2.ay * dt / 2
            let vx4 = vx + k3.ax * dt
            let vy4 = vy + k3.ay * dt

            vx += (k1.ax + 2 * k2.ax + 2 * k3.ax + k4.ax) * dt / 6
            vy += (k1.ay + 2 * k2.ay + 2 * k3.ay + k4.ay) * dt / 6
            x += (vx1 + 2 * vx2 + 2 * vx3 + vx4) * dt / 6
            y += (vy1 + 2 * vy2 + 2 * vy3 + vy4) * dt / 6
            time += dt
            let pathStep = x - previousX
            let midHeading = previousHeading + 0.5 * curvature * pathStep
            let steppedNorth = previousNorth + pathStep * cos(midHeading)
            let steppedEast = previousEast + pathStep * sin(midHeading)
            let steppedHeading = previousHeading + curvature * pathStep

            if y > apex { apex = y }

            if time > 0.01 && y <= 0 && vy < 0 {
                let span = previousY - y
                let fraction = span == 0 ? 1 : previousY / span
                x = previousX + (x - previousX) * fraction
                y = 0
                vx = previousVx + (vx - previousVx) * fraction
                vy = previousVy + (vy - previousVy) * fraction
                time = previousTime + (time - previousTime) * fraction
                north = previousNorth + (steppedNorth - previousNorth) * fraction
                east = previousEast + (steppedEast - previousEast) * fraction
                heading = previousHeading + (steppedHeading - previousHeading) * fraction
                didLand = true
                landingVx = vx
                landingVy = vy
                break
            }

            north = steppedNorth
            east = steppedEast
            heading = steppedHeading
            if time >= nextSample && y > 0 {
                samples.append(FlightSample(
                    timeSeconds: time,
                    downrangeMetres: x,
                    heightMetres: y,
                    offlineMetres: east,
                    alongTargetMetres: north
                ))
                nextSample += Aero.sampleStrideSeconds
            }
        }

        if !didLand {
            landingVx = vx
            landingVy = vy
        }

        let carryMetres = max(0, x)
        let descent = atan2(-landingVy, max(landingVx, 1e-6)) * 180 / .pi
        let spinFactor = min(1, max(0, spin) / 9000)
        let descentRadians = descent * .pi / 180
        let rollMetres = max(
            0,
            landingVx * cos(descentRadians) * (1 - 0.82 * spinFactor) * 1.15 * environment.firmness.rollScale
        )
        let rollYards = didLand ? Units.yards(metres: rollMetres) : 0
        let carryYards = Units.yards(metres: carryMetres)
        let offlineYards = Units.yards(metres: east)
        let finishNorth = north + (didLand ? rollMetres * cos(heading) : 0)
        let finishEast = east + (didLand ? rollMetres * sin(heading) : 0)

        if didLand {
            samples.append(FlightSample(
                timeSeconds: time,
                downrangeMetres: carryMetres,
                heightMetres: 0,
                offlineMetres: east,
                alongTargetMetres: north
            ))
        } else if samples.last?.timeSeconds != time {
            samples.append(FlightSample(
                timeSeconds: time,
                downrangeMetres: max(0, x),
                heightMetres: y,
                offlineMetres: east,
                alongTargetMetres: north
            ))
        }

        return FlightResult(
            carryYards: carryYards,
            totalYards: carryYards + rollYards,
            rollYards: rollYards,
            apexYards: Units.yards(metres: apex),
            descentAngleDeg: didLand ? descent : 0,
            flightTimeSeconds: time,
            offlineYards: offlineYards,
            finishAlongTargetYards: Units.yards(metres: finishNorth),
            finishOfflineYards: Units.yards(metres: finishEast),
            airDensity: density,
            spinRpmUsed: spin,
            didLand: didLand,
            samples: samples
        )
    }
}
