import Foundation

public enum ImpactDetector {
    /// Index of the first sample that has left the rest position and is still moving away.
    /// Positions are in pixels. Returns nil when the ball never leaves.
    public static func detect(positions: [Vec2], restRadius: Double) -> Int? {
        guard positions.count >= 3, restRadius > 0 else { return nil }
        let tolerance = max(1.5, restRadius * 0.35)
        var rest = positions[0]
        var restCount = 0
        var index = 0
        while index < positions.count {
            let distance = (positions[index] - rest).length
            if distance <= tolerance {
                restCount += 1
                rest = rest + (positions[index] - rest) * (1.0 / Double(restCount))
                index += 1
                continue
            }
            if index + 1 < positions.count {
                let next = (positions[index + 1] - rest).length
                if next + 0.5 < distance {
                    index += 1
                    continue
                }
            }
            return restCount >= 1 ? index : nil
        }
        return nil
    }
}
