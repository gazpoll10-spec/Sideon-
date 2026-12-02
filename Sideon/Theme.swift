import SwiftUI

enum Theme {
    static let background = Color(red: 0.067, green: 0.071, blue: 0.063)
    static let surface = Color(red: 0.118, green: 0.125, blue: 0.110)
    static let raised = Color(red: 0.165, green: 0.176, blue: 0.150)
    static let ink = Color(red: 0.96, green: 0.95, blue: 0.90)
    static let muted = Color(red: 0.62, green: 0.63, blue: 0.56)
    static let lime = Color(red: 0.84, green: 0.95, blue: 0.36)
    static let amber = Color(red: 0.93, green: 0.71, blue: 0.38)
    static let line = Color.white.opacity(0.08)

    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .medium, design: .rounded)
    }
}

enum Format {
    static func yards(_ value: Double) -> String {
        String(format: "%.0f", value.rounded())
    }

    static func speed(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    static func degrees(_ value: Double) -> String {
        String(format: "%.1f°", value)
    }

    static func rpm(_ value: Double) -> String {
        String(format: "%.0f", value.rounded())
    }

    static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    static func offline(_ yards: Double) -> String {
        let rounded = Int(abs(yards).rounded())
        if rounded == 0 { return "On line" }
        return "\(rounded) yd \(yards > 0 ? "R" : "L")"
    }

    static func direction(degrees: Double?, confidence: Double) -> String {
        guard let degrees, confidence >= 0.45 else { return "Not resolved" }
        if abs(degrees) < 0.4 { return "Straight" }
        let side = degrees > 0 ? "right" : "left"
        return String(format: "%.1f° %@", abs(degrees), side)
    }
}

enum Copy {
    static let spinHonesty = "Spin is estimated from the club and the launch, not measured from the ball. Carry, apex and roll come from a flight model, so they move when that estimate is off."
    static let directionHonesty = "Left and right is only a hint, from the ball growing or shrinking. A side-on camera barely sees it, and sidespin is not measured."
    static let clubSpeedHonesty = "Implied club speed assumes a centre strike at a typical smash factor. The clubhead is not tracked."
    static let accuracy = "With the phone still, the ball a clear circle, and 120 frames a second or faster, carry is often within about 5–10%. It gets worse when the ball is tiny in the frame, the clip is only a frame or two long, or the light is poor."
}
