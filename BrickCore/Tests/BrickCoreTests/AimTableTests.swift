import Testing
@testable import BrickCore

@Suite struct AimTableTests {
    let table = AimTable.standard
    let constants = SimulationConstants.v1

    func cross(_ a: Vec2, _ b: Vec2) -> Int64 { a.x * b.y - a.y * b.x }

    // MARK: Shape of the table

    @Test func matchesSimulationConstants() {
        // Fails if the constants change without regenerating the table.
        #expect(table.stepsPerQuadrant == constants.aimStepsPerQuadrant)
        #expect(AimTable.generatedSpeed == constants.speedPerTick)
        #expect(table.count == 4 * constants.aimStepsPerQuadrant)
    }

    @Test func everyEntryIsAtTheFixedSpeed() {
        // Rounding each component by at most 0.5 keeps the length within 1 unit.
        let s = constants.speedPerTick
        for (k, e) in table.entries.enumerated() {
            #expect(e.lengthSquared >= (s - 1) * (s - 1) && e.lengthSquared <= (s + 1) * (s + 1), "index \(k): \(e)")
        }
    }

    @Test func axesAreExact() {
        let s = constants.speedPerTick
        let q = table.stepsPerQuadrant
        #expect(table.direction(0) == Vec2(s, 0))
        #expect(table.direction(q) == Vec2(0, s))
        #expect(table.direction(2 * q) == Vec2(-s, 0))
        #expect(table.direction(3 * q) == Vec2(0, -s))
    }

    @Test func entriesStrictlyIncreaseInAngle() {
        // Each entry is counterclockwise of the previous one, all the way round,
        // so no two entries are the same direction.
        for k in 0..<table.count {
            #expect(cross(table.direction(k), table.direction(k + 1)) > 0, "between \(k) and \(k + 1)")
        }
    }

    @Test func symmetricAcrossBothAxesAndTheDiagonal() {
        let q = table.stepsPerQuadrant
        for k in 0..<table.count {
            let e = table.direction(k)
            #expect(table.direction(-k) == Vec2(e.x, -e.y), "x axis, index \(k)")
            #expect(table.direction(2 * q - k) == Vec2(-e.x, e.y), "y axis, index \(k)")
            #expect(table.direction(q - k) == Vec2(e.y, e.x), "diagonal, index \(k)")
        }
    }

    @Test func aimRangeIsTheUpwardHalf() {
        #expect(table.aimRange == 0...(2 * table.stepsPerQuadrant))
        for k in table.aimRange { #expect(table.direction(k).y >= 0) }
    }

    // MARK: Index arithmetic

    @Test func wrapHandlesAnyInteger() {
        #expect(table.wrap(-1) == table.count - 1)
        #expect(table.wrap(table.count) == 0)
        #expect(table.wrap(-3 * table.count + 5) == 5)
    }

    @Test func flipsMatchTheirVectors() {
        for k in 0..<table.count {
            let e = table.direction(k)
            #expect(table.direction(table.flippingX(k)) == Vec2(-e.x, e.y))
            #expect(table.direction(table.flippingY(k)) == Vec2(e.x, -e.y))
        }
    }

    // MARK: Nearest index

    @Test func nearestIndexOfAnEntryIsItself() {
        for k in 0..<table.count {
            #expect(table.nearestIndex(to: table.direction(k)) == k)
            #expect(table.nearestIndex(to: table.direction(k) * 37) == k)
        }
    }

    @Test func nearestIndexOfAVectorBetweenTwoEntriesIsOneOfThem() {
        for k in 0..<table.count {
            let between = table.direction(k) + table.direction(k + 1)
            let n = table.nearestIndex(to: between)
            #expect(n == k || n == table.wrap(k + 1), "between \(k) and \(k + 1), got \(n)")
        }
    }

    @Test func nearestIndexOfShortAndAxisVectors() {
        let q = table.stepsPerQuadrant
        #expect(table.nearestIndex(to: Vec2(1, 0)) == 0)
        #expect(table.nearestIndex(to: Vec2(0, 1)) == q)
        #expect(table.nearestIndex(to: Vec2(-1, 0)) == 2 * q)
        #expect(table.nearestIndex(to: Vec2(0, -1)) == 3 * q)
        #expect(table.nearestIndex(to: Vec2(1, 1)) == q / 2)
        #expect(table.nearestIndex(to: Vec2(-1, -1)) == 2 * q + q / 2)
    }

    // MARK: Anti-stall rule

    @Test func antiStallLeavesSteepDirectionsAlone() {
        let m = constants.minimumAngleSteps
        let half = table.count / 2
        for k in [m, 100, table.stepsPerQuadrant, half - m, half + m, table.count - m] {
            #expect(table.applyingAntiStall(k, minimumSteps: m) == k)
        }
    }

    @Test func antiStallSnapsFlatDirectionsKeepingTheirQuadrant() {
        let m = constants.minimumAngleSteps
        let half = table.count / 2
        let n = table.count
        #expect(table.applyingAntiStall(1, minimumSteps: m) == m)               // up-right
        #expect(table.applyingAntiStall(m - 1, minimumSteps: m) == m)
        #expect(table.applyingAntiStall(half - 1, minimumSteps: m) == half - m) // up-left
        #expect(table.applyingAntiStall(half + 1, minimumSteps: m) == half + m) // down-left
        #expect(table.applyingAntiStall(n - 1, minimumSteps: m) == n - m)       // down-right
    }

    @Test func antiStallTurnsExactlyHorizontalDownward() {
        let m = constants.minimumAngleSteps
        let half = table.count / 2
        let right = table.applyingAntiStall(0, minimumSteps: m)
        let left = table.applyingAntiStall(half, minimumSteps: m)
        #expect(right == table.count - m)
        #expect(left == half + m)
        #expect(table.direction(right).x > 0 && table.direction(right).y < 0)
        #expect(table.direction(left).x < 0 && table.direction(left).y < 0)
    }

    @Test func antiStallTurnsExactlyHorizontalUpwardAtLaunch() {
        let m = constants.minimumAngleSteps
        let half = table.count / 2
        #expect(table.applyingAntiStall(0, minimumSteps: m, atLaunch: true) == m)
        #expect(table.applyingAntiStall(half, minimumSteps: m, atLaunch: true) == half - m)
        // Only exactly horizontal changes at launch; near-flat snaps the same way.
        for k in [1, m - 1, half - 1, half + 1, table.count - 1, 100, 500] {
            #expect(table.applyingAntiStall(k, minimumSteps: m, atLaunch: true) ==
                    table.applyingAntiStall(k, minimumSteps: m), "index \(k)")
        }
    }

    @Test func everyDirectionAfterAntiStallMeetsTheMinimumAngle() {
        // Exhaustive: the rule's output is never flatter than the minimum, and
        // never changes left or right.
        let m = constants.minimumAngleSteps
        let minY = table.direction(m).y
        for k in 0..<table.count {
            let before = table.direction(k)
            let after = table.direction(table.applyingAntiStall(k, minimumSteps: m))
            #expect(abs(after.y) >= minY, "index \(k)")
            #expect(before.x.signum() == after.x.signum() || before.x == 0, "index \(k)")
            if before.y != 0 { #expect(before.y.signum() == after.y.signum(), "index \(k)") }
        }
    }
}
