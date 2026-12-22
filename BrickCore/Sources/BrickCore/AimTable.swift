/// The fixed table of ball directions.
///
/// Every ball direction in the simulation is an entry of this table, given by
/// its index. Index 0 points straight right, and indices count counterclockwise
/// in equal angle steps around the full circle: a quarter turn is
/// `stepsPerQuadrant` steps. Each entry is the ball's velocity per tick, an
/// integer vector whose length is the fixed speed, give or take rounding. The
/// player aims from the upward half (`aimRange`); the rest exists for bounces and
/// the anti-stall rule.
///
/// The table is built from the generated first octant by mirroring, so it is
/// exactly symmetric across both axes and the diagonals. That makes wall and 45
/// degree reflections pure index arithmetic that always lands on another entry.
public struct AimTable: Sendable {
    public let stepsPerQuadrant: Int
    public let entries: [Vec2]

    public static let standard = AimTable()

    private init() {
        let q = Self.generatedStepsPerQuadrant
        let octant = Self.firstOctant
        precondition(octant.count == q / 2 + 1, "aim table data doesn't match its step count")

        // First quadrant: the generated octant, then its mirror across the diagonal.
        var quadrant = octant.map { Vec2($0.x, $0.y) }
        for k in (q / 2 + 1)..<q {
            let m = octant[q - k]
            quadrant.append(Vec2(m.y, m.x))
        }
        // The other quadrants are quarter turns of the first: (x, y) -> (-y, x).
        var all = quadrant
        for turn in 1..<4 {
            all += quadrant.map { v in
                switch turn {
                case 1: Vec2(-v.y, v.x)
                case 2: Vec2(-v.x, -v.y)
                default: Vec2(v.y, -v.x)
                }
            }
        }
        stepsPerQuadrant = q
        entries = all
    }

    public var count: Int { entries.count }

    /// Indices the player can aim with: straight right, through straight up, to straight left.
    public var aimRange: ClosedRange<Int> { 0...(count / 2) }

    /// The velocity per tick for a direction index. Any integer is accepted and wraps around.
    public func direction(_ index: Int) -> Vec2 {
        entries[wrap(index)]
    }

    /// Wraps any integer into `0 ..< count`.
    public func wrap(_ index: Int) -> Int {
        let r = index % count
        return r < 0 ? r + count : r
    }

    /// The index whose direction has the opposite horizontal component: (x, y) -> (-x, y).
    /// A bounce off a vertical surface, such as a side wall.
    public func flippingX(_ index: Int) -> Int {
        wrap(count / 2 - index)
    }

    /// The index whose direction has the opposite vertical component: (x, y) -> (x, -y).
    /// A bounce off a horizontal surface, such as the top wall.
    public func flippingY(_ index: Int) -> Int {
        wrap(-index)
    }

    /// The index nearest in angle to an arbitrary non-zero vector.
    ///
    /// Used where a bounce produces a direction that isn't already in the table
    /// (corner hits, combined normals). The vector is placed between two
    /// neighboring entries by a binary search on the cross product, then the one
    /// at the smaller angle wins. On an exact tie the lower (clockwise) index of
    /// the two wins.
    ///
    /// The angle comparison divides out each entry's length, because rounding
    /// makes entry lengths differ by about 0.1%, far more than the 0.25 degree
    /// step between neighbors. (A plain dot-product comparison got this wrong:
    /// it could pick the neighbor even for a vector that is exactly an entry.)
    /// It compares sin(angle) squared without a square root:
    /// `cross(a, v)^2 * |b|^2` against `cross(b, v)^2 * |a|^2`, in 128-bit
    /// integers so a long `v` can't overflow.
    public func nearestIndex(to v: Vec2) -> Int {
        precondition(v != .zero, "nearestIndex(to:) needs a non-zero vector")
        // The quadrant v lies in, as a half-open angle range [q * 90, q * 90 + 90).
        let quadrant: Int
        if v.x > 0 && v.y >= 0 { quadrant = 0 }
        else if v.x <= 0 && v.y > 0 { quadrant = 1 }
        else if v.x < 0 && v.y <= 0 { quadrant = 2 }
        else { quadrant = 3 }

        // Largest k in the quadrant with v at or counterclockwise of entry k.
        var low = quadrant * stepsPerQuadrant // cross >= 0 here
        var high = low + stepsPerQuadrant     // cross < 0 here (the next quadrant's first entry)
        while high - low > 1 {
            let mid = (low + high) / 2
            if cross(direction(mid), v) >= 0 { low = mid } else { high = mid }
        }
        let a = direction(low)
        let b = direction(high)
        let crossA = Int128(cross(a, v))
        let crossB = Int128(cross(b, v))
        let angleA = crossA * crossA * Int128(b.lengthSquared)
        let angleB = crossB * crossB * Int128(a.lengthSquared)
        return angleB < angleA ? wrap(high) : wrap(low)
    }

    /// Applies the anti-stall rule to a direction index.
    ///
    /// A direction closer to horizontal than `minimumSteps` steps snaps to the
    /// nearest index that is exactly `minimumSteps` from horizontal, keeping its
    /// up or down direction and its left or right direction. An exactly
    /// horizontal direction turns downward in flight, but upward `atLaunch`: the
    /// ball starts on the floor, so downward would end its turn at once.
    public func applyingAntiStall(_ index: Int, minimumSteps: Int, atLaunch: Bool = false) -> Int {
        precondition(minimumSteps > 0 && minimumSteps < stepsPerQuadrant, "minimumSteps out of range")
        let i = wrap(index)
        let half = count / 2
        let m = minimumSteps

        if i == 0 { return atLaunch ? m : count - m }           // straight right -> up-right or down-right
        if i == half { return atLaunch ? half - m : half + m }  // straight left -> up-left or down-left
        if i < m { return m }                   // up-right, too flat
        if i > half - m && i < half { return half - m }       // up-left, too flat
        if i > half && i < half + m { return half + m }       // down-left, too flat
        if i > count - m { return count - m }                 // down-right, too flat
        return i
    }

    private func cross(_ a: Vec2, _ b: Vec2) -> Int64 { a.x * b.y - a.y * b.x }
}
