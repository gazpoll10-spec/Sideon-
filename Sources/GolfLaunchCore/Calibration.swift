import Foundation

/// Which way the ball leaves the picture. Image x increases to the right, image y increases downward.
public enum FlightDirection: String, Codable, CaseIterable, Hashable, Sendable {
    case imageRight
    case imageLeft

    public var label: String {
        switch self {
        case .imageRight: return "Flies right"
        case .imageLeft: return "Flies left"
        }
    }
}

/// Which side of the target line the phone is on.
/// A ball that grows in the frame is coming toward the phone.
/// On the right, that is a push to the right. On the left, it is a pull to the left.
public enum CameraSide: String, Codable, CaseIterable, Hashable, Sendable {
    case rightOfTarget
    case leftOfTarget

    public var label: String {
        switch self {
        case .rightOfTarget: return "Phone on the right"
        case .leftOfTarget: return "Phone on the left"
        }
    }
}

public enum CalibrationSource: String, Codable, Hashable, Sendable {
    case ballDiameter
    case referenceLength
}

/// Converts pixels in the analysed image into metres in the ball's plane.
public struct Calibration: Codable, Hashable, Sendable, Equatable {
    public var metresPerPixel: Double
    /// Lens-to-ball distance, used only for the weak left/right estimate.
    public var cameraDistanceMetres: Double
    public var flightDirection: FlightDirection
    public var cameraSide: CameraSide
    public var source: CalibrationSource

    public init(
        metresPerPixel: Double,
        cameraDistanceMetres: Double,
        flightDirection: FlightDirection,
        cameraSide: CameraSide,
        source: CalibrationSource
    ) {
        self.metresPerPixel = metresPerPixel
        self.cameraDistanceMetres = cameraDistanceMetres
        self.flightDirection = flightDirection
        self.cameraSide = cameraSide
        self.source = source
    }

    /// A regulation ball fills `diameterPixels` across in the analysed image.
    public static func fromBallDiameter(
        diameterPixels: Double,
        cameraDistanceMetres: Double,
        flightDirection: FlightDirection,
        cameraSide: CameraSide
    ) -> Calibration? {
        guard diameterPixels > 1, cameraDistanceMetres > 0.2 else { return nil }
        return Calibration(
            metresPerPixel: GolfBall.diameterMetres / diameterPixels,
            cameraDistanceMetres: cameraDistanceMetres,
            flightDirection: flightDirection,
            cameraSide: cameraSide,
            source: .ballDiameter
        )
    }

    /// Two marks a known distance apart, in the same plane as the ball.
    public static func fromReferenceLength(
        pixelLength: Double,
        metres: Double,
        cameraDistanceMetres: Double,
        flightDirection: FlightDirection,
        cameraSide: CameraSide
    ) -> Calibration? {
        guard pixelLength > 1, metres > 0.05, cameraDistanceMetres > 0.2 else { return nil }
        return Calibration(
            metresPerPixel: metres / pixelLength,
            cameraDistanceMetres: cameraDistanceMetres,
            flightDirection: flightDirection,
            cameraSide: cameraSide,
            source: .referenceLength
        )
    }

    /// Displacement from the rest pixel to another pixel, in metres.
    /// x is downrange, y is up. Image y grows downward, so a smaller image y is higher.
    public func worldDisplacement(from rest: Vec2, to pixel: Vec2) -> Vec2 {
        let dx = pixel.x - rest.x
        let dy = pixel.y - rest.y
        let sign: Double = flightDirection == .imageRight ? 1 : -1
        return Vec2(sign * dx * metresPerPixel, -dy * metresPerPixel)
    }
}
