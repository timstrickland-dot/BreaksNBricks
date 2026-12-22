/// Fixed-point math for the simulation.
///
/// All positions, velocities and lengths are whole numbers of simulation units
/// (`Int64`). One board cell is `SimulationConstants.unitsPerCell` units wide.
/// There is no floating point anywhere in BrickCore, so results are identical on
/// every device and every build.
///
/// Arithmetic uses Swift's checked operators, so an overflow traps instead of
/// wrapping silently. With 4096 units per cell, squared board distances stay
/// around 10^10, far below the `Int64` limit.

/// A 2D vector in simulation units. `x` grows to the right, `y` grows upward.
public struct Vec2: Hashable, Sendable, Codable, CustomStringConvertible {
    public var x: Int64
    public var y: Int64

    public init(_ x: Int64, _ y: Int64) {
        self.x = x
        self.y = y
    }

    public static let zero = Vec2(0, 0)

    public static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x + b.x, a.y + b.y) }
    public static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x - b.x, a.y - b.y) }
    public static prefix func - (a: Vec2) -> Vec2 { Vec2(-a.x, -a.y) }
    public static func * (a: Vec2, k: Int64) -> Vec2 { Vec2(a.x * k, a.y * k) }

    public static func += (a: inout Vec2, b: Vec2) { a = a + b }
    public static func -= (a: inout Vec2, b: Vec2) { a = a - b }

    public func dot(_ other: Vec2) -> Int64 { x * other.x + y * other.y }

    public var lengthSquared: Int64 { dot(self) }

    public var description: String { "(\(x), \(y))" }
}

/// Integer division rounded toward negative infinity. Swift's `/` rounds toward
/// zero, which would round negative and positive movement differently.
public func floorDiv(_ a: Int64, _ b: Int64) -> Int64 {
    precondition(b > 0, "floorDiv needs a positive divisor")
    let q = a / b
    return (a % b != 0 && a < 0) ? q - 1 : q
}

/// Integer division rounded toward positive infinity, for non-negative `a`.
public func ceilDiv(_ a: Int64, _ b: Int64) -> Int64 {
    precondition(a >= 0 && b > 0, "ceilDiv needs a non-negative dividend and a positive divisor")
    return (a + b - 1) / b
}
