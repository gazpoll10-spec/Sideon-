import Foundation

/// A 2D vector. Image code uses x right and y down. World code uses x downrange and y up.
public struct Vec2: Codable, Hashable, Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vec2(0, 0)

    public var length: Double { (x * x + y * y).squareRoot() }

    public func dot(_ other: Vec2) -> Double {
        x * other.x + y * other.y
    }

    public static func + (lhs: Vec2, rhs: Vec2) -> Vec2 {
        Vec2(lhs.x + rhs.x, lhs.y + rhs.y)
    }

    public static func - (lhs: Vec2, rhs: Vec2) -> Vec2 {
        Vec2(lhs.x - rhs.x, lhs.y - rhs.y)
    }

    public static func * (lhs: Vec2, rhs: Double) -> Vec2 {
        Vec2(lhs.x * rhs, lhs.y * rhs)
    }

    public static func * (lhs: Double, rhs: Vec2) -> Vec2 {
        rhs * lhs
    }

    public static func / (lhs: Vec2, rhs: Double) -> Vec2 {
        Vec2(lhs.x / rhs, lhs.y / rhs)
    }
}
