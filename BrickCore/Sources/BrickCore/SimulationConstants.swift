/// Every tunable simulation constant, in one place.
///
/// Values marked **Guess** are starting values to tune by playing. Changing any
/// value here changes physics, so bump `SimulationVersion.current` when you do.
public struct SimulationConstants: Sendable, Equatable {
    /// Width and height of one board cell, in simulation units.
    public var unitsPerCell: Int64

    /// Ball radius, in simulation units. **Guess:** 1/8 of a cell.
    public var ballRadius: Int64

    /// Time resolution inside a tick, for swept collision. Contact times are
    /// whole numbers of subticks, rounded up, so two contacts less than one
    /// subtick apart count as the same moment.
    public var subticksPerTick: Int64

    /// How close the ball's center must be to a surface, in simulation units,
    /// to count as still touching it. Rounding leaves contact positions a
    /// unit or two off, so this is a few units. Used by the rule that a surface
    /// just bounced off is ignored until the ball stops touching it.
    public var contactTolerance: Int64

    /// Distance a ball travels per tick, in simulation units. **Guess:** 1/4 of a
    /// cell, so a ball crosses the 11-row board in about 44 ticks.
    public var speedPerTick: Int64

    /// Gap between consecutive balls' centers at launch, in ball diameters, as a
    /// fraction. **Guess:** 3/2 (1.5 diameters).
    public var launchSpacingDiameters: (numerator: Int64, denominator: Int64)

    /// Radius of a ring, centered in its cell, in simulation units. A ball takes
    /// the ring when the two circles touch. **Guess:** 1/4 of a cell.
    public var ringRadius: Int64

    /// Hits a brick loses per ball contact.
    public var damagePerHit: Int

    /// Aim table resolution: direction steps per quarter turn. 360 gives 0.25
    /// degree steps, fine enough that aiming feels continuous.
    public var aimStepsPerQuadrant: Int

    /// Anti-stall rule: the minimum angle off horizontal, in aim table steps.
    /// Must be above 0. **Guess:** 8 steps, 2 degrees.
    public var minimumAngleSteps: Int

    public init(
        unitsPerCell: Int64,
        ballRadius: Int64,
        subticksPerTick: Int64,
        contactTolerance: Int64,
        speedPerTick: Int64,
        launchSpacingDiameters: (numerator: Int64, denominator: Int64),
        ringRadius: Int64,
        damagePerHit: Int,
        aimStepsPerQuadrant: Int,
        minimumAngleSteps: Int
    ) {
        self.unitsPerCell = unitsPerCell
        self.ballRadius = ballRadius
        self.subticksPerTick = subticksPerTick
        self.contactTolerance = contactTolerance
        self.speedPerTick = speedPerTick
        self.launchSpacingDiameters = launchSpacingDiameters
        self.ringRadius = ringRadius
        self.damagePerHit = damagePerHit
        self.aimStepsPerQuadrant = aimStepsPerQuadrant
        self.minimumAngleSteps = minimumAngleSteps
    }

    public static let v1 = SimulationConstants(
        unitsPerCell: 4096,
        ballRadius: 512,
        subticksPerTick: 1024,
        contactTolerance: 4,
        speedPerTick: 1024,
        launchSpacingDiameters: (3, 2),
        ringRadius: 1024,
        damagePerHit: 1,
        aimStepsPerQuadrant: 360,
        minimumAngleSteps: 8
    )

    /// Ticks between consecutive ball launches: the launch spacing converted
    /// from distance to time at the fixed speed, rounded to the nearest tick,
    /// and never less than 1.
    public var launchSpacingTicks: Int {
        let spacing = 2 * ballRadius * launchSpacingDiameters.numerator
        let units = spacing / launchSpacingDiameters.denominator
        let ticks = (units + speedPerTick / 2) / speedPerTick
        return Int(max(1, ticks))
    }

    public static func == (a: SimulationConstants, b: SimulationConstants) -> Bool {
        a.unitsPerCell == b.unitsPerCell
            && a.ballRadius == b.ballRadius
            && a.subticksPerTick == b.subticksPerTick
            && a.contactTolerance == b.contactTolerance
            && a.speedPerTick == b.speedPerTick
            && a.launchSpacingDiameters == b.launchSpacingDiameters
            && a.ringRadius == b.ringRadius
            && a.damagePerHit == b.damagePerHit
            && a.aimStepsPerQuadrant == b.aimStepsPerQuadrant
            && a.minimumAngleSteps == b.minimumAngleSteps
    }
}
