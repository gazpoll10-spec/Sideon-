import Foundation

/// Per-club multipliers. 1 leaves the measurement alone.
/// Bounds stop one odd actual-carry from dragging the club.
public struct ClubCorrection: Codable, Equatable, Sendable {
    public var ballSpeedMultiplier: Double
    public var launchMultiplier: Double
    public var carryMultiplier: Double
    public var sampleCount: Int

    public init(
        ballSpeedMultiplier: Double = 1,
        launchMultiplier: Double = 1,
        carryMultiplier: Double = 1,
        sampleCount: Int = 0
    ) {
        self.ballSpeedMultiplier = ballSpeedMultiplier
        self.launchMultiplier = launchMultiplier
        self.carryMultiplier = carryMultiplier
        self.sampleCount = sampleCount
    }

    public static let identity = ClubCorrection()
    public static let bounds: ClosedRange<Double> = 0.85...1.15
    /// How much one new actual moves the stored factor.
    public static let observationWeight = 0.35

    public var isActive: Bool { sampleCount > 0 }

    public static func clamped(_ value: Double) -> Double {
        min(max(value, bounds.lowerBound), bounds.upperBound)
    }
}

public enum CorrectionFit {
    /// Fold one comparison into the club's factors.
    /// Missing references leave that factor unchanged.
    /// A fresh club still only moves `observationWeight` of the way, then clamps.
    public static func incorporate(
        previous: ClubCorrection,
        predictedBallSpeed: Double,
        predictedLaunchDeg: Double,
        predictedCarry: Double,
        referenceBallSpeed: Double?,
        referenceLaunchDeg: Double?,
        referenceCarry: Double?
    ) -> ClubCorrection {
        var next = previous
        if let reference = referenceBallSpeed, predictedBallSpeed > 1 {
            next.ballSpeedMultiplier = blend(previous.ballSpeedMultiplier, reference / predictedBallSpeed)
        }
        if let reference = referenceLaunchDeg, abs(predictedLaunchDeg) > 0.5 {
            next.launchMultiplier = blend(previous.launchMultiplier, reference / predictedLaunchDeg)
        }
        if let reference = referenceCarry, predictedCarry > 1 {
            next.carryMultiplier = blend(previous.carryMultiplier, reference / predictedCarry)
        }
        next.sampleCount = previous.sampleCount + 1
        return next
    }

    public static func blend(_ current: Double, _ observation: Double) -> Double {
        let mixed = current * (1 - ClubCorrection.observationWeight) + observation * ClubCorrection.observationWeight
        return ClubCorrection.clamped(mixed)
    }
}

/// Numbers a comparison can see, without the app's database types.
public struct ComparedShot: Equatable, Sendable {
    public var club: Club
    public var createdAt: Date
    public var ballSpeedMph: Double
    public var launchDeg: Double
    public var directionDeg: Double?
    public var spinRpm: Double
    public var carryYards: Double
    public var totalYards: Double
    public var offlineYards: Double

    public init(
        club: Club,
        createdAt: Date,
        ballSpeedMph: Double,
        launchDeg: Double,
        directionDeg: Double?,
        spinRpm: Double,
        carryYards: Double,
        totalYards: Double,
        offlineYards: Double
    ) {
        self.club = club
        self.createdAt = createdAt
        self.ballSpeedMph = ballSpeedMph
        self.launchDeg = launchDeg
        self.directionDeg = directionDeg
        self.spinRpm = spinRpm
        self.carryYards = carryYards
        self.totalYards = totalYards
        self.offlineYards = offlineYards
    }
}
