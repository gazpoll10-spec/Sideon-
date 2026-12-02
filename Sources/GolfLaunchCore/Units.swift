import Foundation

public enum Units {
    /// International yard, exactly.
    public static let metresPerYard: Double = 0.9144
    /// International mile, exactly. One mile per hour is this divided by 3600.
    public static let metresPerMile: Double = 1609.344

    public static var metresPerSecondPerMph: Double { metresPerMile / 3600.0 }

    public static func metresPerSecond(mph: Double) -> Double {
        mph * metresPerSecondPerMph
    }

    public static func mph(metresPerSecond: Double) -> Double {
        metresPerSecond / metresPerSecondPerMph
    }

    public static func yards(metres: Double) -> Double {
        metres / metresPerYard
    }

    public static func metres(yards: Double) -> Double {
        yards * metresPerYard
    }
}

public enum GolfBall {
    /// Regulation diameter, 1.680 inches.
    public static let diameterMetres: Double = 0.04267
    public static let radiusMetres: Double = 0.021335
    /// Nominal mass, 1.620 ounces.
    public static let massKg: Double = 0.04593
    public static let gravity: Double = 9.80665

    public static var crossSectionM2: Double {
        Double.pi * radiusMetres * radiusMetres
    }
}
