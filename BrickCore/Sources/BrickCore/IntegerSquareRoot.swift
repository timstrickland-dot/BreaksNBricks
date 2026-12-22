/// Deterministic integer square root.
///
/// The simulation never calls a floating-point square root. Collision code that
/// needs one (corner hits) uses this instead.
///
/// **Rounding rule:** always rounds down. The result `r` is the largest whole
/// number with `r * r <= n`. Callers that need a conservative bound in the other
/// direction add 1 themselves and say so.
///
/// **Method:** the classic bit-by-bit (digit-by-digit) square root. It uses only
/// shifts, additions and comparisons, takes a fixed 32 iterations, and gives the
/// exact floor for every `UInt64`.
public func integerSquareRoot(_ n: UInt64) -> UInt64 {
    var remainder = n
    var root: UInt64 = 0
    var bit: UInt64 = 1 << 62 // highest power of 4 that fits in UInt64

    while bit > n { bit >>= 2 }

    while bit != 0 {
        if remainder >= root + bit {
            remainder -= root + bit
            root = (root >> 1) + bit
        } else {
            root >>= 1
        }
        bit >>= 2
    }
    return root
}

/// Integer square root of a non-negative `Int64`, rounded down.
public func integerSquareRoot(_ n: Int64) -> Int64 {
    precondition(n >= 0, "integerSquareRoot of a negative number: \(n)")
    return Int64(integerSquareRoot(UInt64(n)))
}
