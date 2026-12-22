/// A small seedable random number generator (SplitMix64).
///
/// v1 has no gameplay randomness, but the stage generator and post-v1 features
/// need reproducible random numbers, and Swift's built-in generator can't be
/// seeded.
///
/// It deliberately does not conform to `RandomNumberGenerator`. The standard
/// library's `random(in:using:)` helpers could change how they consume random
/// bits between Swift versions, which would break old seeds. Use the methods
/// here, whose behavior is fixed and covered by tests.
public struct SeededGenerator: Sendable, Equatable {
    public private(set) var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    /// The next 64 random bits. Reference SplitMix64 (Steele, Lea and Flood, 2014).
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A uniform random number in `0 ..< upperBound`, with no modulo bias.
    ///
    /// Rejects draws from the incomplete top slice of the 64-bit range and draws
    /// again, so the number of `next()` calls can vary, but always the same way
    /// for the same seed.
    public mutating func next(below upperBound: UInt64) -> UInt64 {
        precondition(upperBound > 0, "upperBound must be positive")
        // 2^64 mod upperBound, computed without overflowing.
        let threshold = (0 &- upperBound) % upperBound
        while true {
            let r = next()
            if r >= threshold { return r % upperBound }
        }
    }

    /// A uniform random integer in `range`.
    public mutating func next(in range: ClosedRange<Int>) -> Int {
        let span = UInt64(range.upperBound - range.lowerBound) + 1
        return range.lowerBound + Int(next(below: span))
    }
}
