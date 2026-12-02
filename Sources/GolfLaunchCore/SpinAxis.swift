import Foundation

/// A side-on camera does not measure sidespin. The tilt used for the plan view
/// is a fraction of the horizontal launch, same sign, so a push fades a little
/// further instead of drawing back on a measurement we do not have.
public enum SpinAxisEstimator {
    public static let maximumDegrees = 8.0
    public static let launchFraction = 0.45

    public static func estimatedDegrees(horizontalLaunchDeg: Double) -> Double {
        let tilt = horizontalLaunchDeg * launchFraction
        return min(maximumDegrees, max(-maximumDegrees, tilt))
    }
}
