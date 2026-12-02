import Foundation

/// The club the player says they hit. It only supplies a spin estimate and a
/// typical smash factor. It is not identified from the video.
public enum Club: String, Codable, CaseIterable, Hashable, Sendable {
    case driver
    case wood3
    case wood5
    case hybrid3
    case hybrid4
    case iron3
    case iron4
    case iron5
    case iron6
    case iron7
    case iron8
    case iron9
    case pitchingWedge
    case gapWedge
    case sandWedge
    case lobWedge

    public var name: String {
        switch self {
        case .driver: return "Driver"
        case .wood3: return "3-wood"
        case .wood5: return "5-wood"
        case .hybrid3: return "3-hybrid"
        case .hybrid4: return "4-hybrid"
        case .iron3: return "3-iron"
        case .iron4: return "4-iron"
        case .iron5: return "5-iron"
        case .iron6: return "6-iron"
        case .iron7: return "7-iron"
        case .iron8: return "8-iron"
        case .iron9: return "9-iron"
        case .pitchingWedge: return "Pitching wedge"
        case .gapWedge: return "Gap wedge"
        case .sandWedge: return "Sand wedge"
        case .lobWedge: return "Lob wedge"
        }
    }

    public var shortName: String {
        switch self {
        case .driver: return "DR"
        case .wood3: return "3W"
        case .wood5: return "5W"
        case .hybrid3: return "3H"
        case .hybrid4: return "4H"
        case .iron3: return "3I"
        case .iron4: return "4I"
        case .iron5: return "5I"
        case .iron6: return "6I"
        case .iron7: return "7I"
        case .iron8: return "8I"
        case .iron9: return "9I"
        case .pitchingWedge: return "PW"
        case .gapWedge: return "GW"
        case .sandWedge: return "SW"
        case .lobWedge: return "LW"
        }
    }

    /// Ball speed, in mph, of a stock strike. Used only to scale the spin estimate.
    public var typicalBallSpeedMph: Double {
        switch self {
        case .driver: return 167
        case .wood3: return 158
        case .wood5: return 152
        case .hybrid3: return 146
        case .hybrid4: return 142
        case .iron3: return 142
        case .iron4: return 137
        case .iron5: return 132
        case .iron6: return 127
        case .iron7: return 120
        case .iron8: return 115
        case .iron9: return 109
        case .pitchingWedge: return 102
        case .gapWedge: return 95
        case .sandWedge: return 88
        case .lobWedge: return 80
        }
    }

    /// Launch angle, in degrees, of a stock strike. Used only to scale the spin estimate.
    public var typicalLaunchDeg: Double {
        switch self {
        case .driver: return 10.9
        case .wood3: return 9.3
        case .wood5: return 9.7
        case .hybrid3: return 10.5
        case .hybrid4: return 11.0
        case .iron3: return 10.4
        case .iron4: return 11.0
        case .iron5: return 12.1
        case .iron6: return 14.1
        case .iron7: return 16.3
        case .iron8: return 18.1
        case .iron9: return 20.4
        case .pitchingWedge: return 24.2
        case .gapWedge: return 26.0
        case .sandWedge: return 30.0
        case .lobWedge: return 34.0
        }
    }

    /// Backspin, in rpm, assumed for a stock strike with this club.
    public var nominalSpinRpm: Double {
        switch self {
        case .driver: return 2700
        case .wood3: return 3650
        case .wood5: return 4350
        case .hybrid3: return 4400
        case .hybrid4: return 4600
        case .iron3: return 4600
        case .iron4: return 4900
        case .iron5: return 5400
        case .iron6: return 6200
        case .iron7: return 7100
        case .iron8: return 8000
        case .iron9: return 8700
        case .pitchingWedge: return 9300
        case .gapWedge: return 9800
        case .sandWedge: return 10200
        case .lobWedge: return 10800
        }
    }

    public var spinRangeRpm: ClosedRange<Double> {
        switch self {
        case .driver: return 1500...4500
        case .wood3, .wood5: return 2500...6000
        case .hybrid3, .hybrid4: return 3000...7000
        case .iron3, .iron4: return 3500...7500
        case .iron5, .iron6: return 4500...9000
        case .iron7, .iron8, .iron9: return 5500...11000
        case .pitchingWedge, .gapWedge, .sandWedge, .lobWedge: return 6500...13000
        }
    }

    /// How strongly a faster-than-stock ball speed raises the spin estimate.
    var spinSpeedExponent: Double {
        switch self {
        case .driver: return 0.25
        case .wood3, .wood5, .hybrid3, .hybrid4: return 0.30
        case .pitchingWedge, .gapWedge, .sandWedge, .lobWedge: return 0.30
        default: return 0.35
        }
    }

    /// How strongly a higher-than-stock launch raises the spin estimate.
    var spinLaunchExponent: Double {
        switch self {
        case .driver: return 0.45
        case .wood3, .wood5, .hybrid3, .hybrid4: return 0.50
        case .pitchingWedge, .gapWedge, .sandWedge, .lobWedge: return 0.50
        default: return 0.55
        }
    }

    /// Ball speed divided by club speed for a centre strike. Not a measurement.
    public var assumedSmashFactor: Double {
        switch self {
        case .driver: return 1.48
        case .wood3: return 1.46
        case .wood5: return 1.45
        case .hybrid3: return 1.42
        case .hybrid4: return 1.41
        case .iron3: return 1.40
        case .iron4: return 1.39
        case .iron5: return 1.38
        case .iron6: return 1.37
        case .iron7: return 1.36
        case .iron8: return 1.34
        case .iron9: return 1.33
        case .pitchingWedge: return 1.30
        case .gapWedge: return 1.28
        case .sandWedge: return 1.25
        case .lobWedge: return 1.23
        }
    }
}

public enum SpinEstimator {
    /// Estimated backspin in rpm. This is not measured from the picture.
    /// A stock strike of the selected club returns that club's nominal spin.
    /// Faster speed or a higher launch nudges it, and the result stays inside
    /// a plausible band for the club.
    public static func backspinRpm(club: Club, ballSpeedMph: Double, launchDeg: Double) -> Double {
        let speedRatio = max(0.45, ballSpeedMph / club.typicalBallSpeedMph)
        let launchRatio = max(0.45, max(launchDeg, 0.5) / club.typicalLaunchDeg)
        let scaled = club.nominalSpinRpm
            * pow(speedRatio, club.spinSpeedExponent)
            * pow(launchRatio, club.spinLaunchExponent)
        return min(max(scaled, club.spinRangeRpm.lowerBound), club.spinRangeRpm.upperBound)
    }

    /// Club speed implied by a typical centre-strike smash factor.
    /// The clubhead is not tracked, so this is not a measurement.
    public static func impliedClubSpeedMph(ballSpeedMph: Double, club: Club) -> Double {
        guard club.assumedSmashFactor > 0 else { return 0 }
        return ballSpeedMph / club.assumedSmashFactor
    }
}
