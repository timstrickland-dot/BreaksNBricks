import Testing
@testable import BrickCore

@Suite struct IntegerSquareRootTests {
    @Test func exactForEverySmallNumber() {
        // Exhaustive check: r is the floor square root iff r*r <= n < (r+1)*(r+1).
        for n in UInt64(0)...200_000 {
            let r = integerSquareRoot(n)
            #expect(r * r <= n && n < (r + 1) * (r + 1), "n = \(n), r = \(r)")
        }
    }

    @Test func roundsDownAroundPerfectSquares() {
        for k: UInt64 in [1, 2, 3, 1000, 4096, 65_535, 1 << 20, 3_037_000_499, (1 << 32) - 1] {
            #expect(integerSquareRoot(k * k) == k)
            #expect(integerSquareRoot(k * k - 1) == k - 1)
            #expect(integerSquareRoot(k * k + 1) == k)
        }
    }

    @Test func largestValues() {
        #expect(integerSquareRoot(UInt64.max) == (1 << 32) - 1)
        #expect(integerSquareRoot(Int64.max) == 3_037_000_499)
    }
}

@Suite struct SeededGeneratorTests {
    @Test func matchesReferenceSplitMix64() {
        // Published reference outputs of SplitMix64 for seed 0.
        var g = SeededGenerator(seed: 0)
        #expect(g.next() == 0xE220_A839_7B1D_CDAF)
        #expect(g.next() == 0x6E78_9E6A_A1B9_65F4)
        #expect(g.next() == 0x06C4_5D18_8009_454F)
    }

    @Test func sameSeedSameSequence() {
        var a = SeededGenerator(seed: 2026)
        var b = SeededGenerator(seed: 2026)
        for _ in 0..<1000 { #expect(a.next() == b.next()) }
    }

    @Test func differentSeedsDiffer() {
        var a = SeededGenerator(seed: 1)
        var b = SeededGenerator(seed: 2)
        #expect(a.next() != b.next())
    }

    @Test func boundedValuesStayInRangeAndCoverIt() {
        var g = SeededGenerator(seed: 7)
        var seen = Array(repeating: false, count: 9)
        for _ in 0..<2000 {
            let v = g.next(in: 0...8)
            #expect((0...8).contains(v))
            seen[v] = true
        }
        #expect(seen.allSatisfy { $0 })
    }

    @Test func boundedSequenceIsStable() {
        // Pins the exact draws for a seed, so a change to the bounded method
        // can't slip in unnoticed.
        var g = SeededGenerator(seed: 42)
        let draws = (0..<20).map { _ in g.next(in: -5...5) }
        #expect(draws == [4, 0, -3, -4, -3, 4, 2, -3, 5, 5, -3, -1, 3, -1, 5, 0, -4, 4, -1, -2])
    }
}

@Suite struct FixedPointTests {
    @Test func vectorArithmetic() {
        let a = Vec2(3, -4)
        let b = Vec2(1, 2)
        #expect(a + b == Vec2(4, -2))
        #expect(a - b == Vec2(2, -6))
        #expect(-a == Vec2(-3, 4))
        #expect(a * 3 == Vec2(9, -12))
        #expect(a.dot(b) == -5)
        #expect(a.lengthSquared == 25)
    }

    @Test func boardScaleStaysFarFromOverflow() {
        // The largest squared distance on an 11 x 9 board, with room to spare.
        let c = SimulationConstants.v1
        let corner = Vec2(9 * c.unitsPerCell, 11 * c.unitsPerCell)
        #expect(corner.lengthSquared < Int64.max / 1_000_000)
    }
}

@Suite struct SimulationConstantsTests {
    @Test func launchSpacingInTicks() {
        // 1.5 diameters = 1536 units at 1024 units per tick rounds to 2 ticks.
        #expect(SimulationConstants.v1.launchSpacingTicks == 2)
    }

    @Test func launchSpacingIsNeverZero() {
        var c = SimulationConstants.v1
        c.speedPerTick = 1_000_000
        #expect(c.launchSpacingTicks == 1)
    }
}
