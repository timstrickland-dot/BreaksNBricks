import BrickCore

/// When each bomb's sweep starts and when it reaches each blasted brick,
/// worked out from the board events of a volley (the bomb blast
/// effect). Presentation only: it reads events and never touches the
/// simulation.
///
/// Time is counted in steps, one step per cell the sweep travels, so the
/// screen can turn steps into seconds and scale them with the playback speed.
/// A bomb caught in another bomb's blast starts its own sweep when the first
/// sweep reaches it, so a chain reads as one sweep triggering the next.
public struct BlastPlan: Equatable, Sendable {
    /// One bomb's sweep.
    public struct Sweep: Equatable, Sendable {
        public var origin: CellPosition
        public var shape: BlastShape
        /// Steps after the volley's first bomb fired.
        public var startStep: Int
    }

    /// A brick the blast removed, and when the sweep reaches it.
    public struct Flash: Equatable, Sendable {
        public var cell: CellPosition
        public var step: Int
    }

    public var sweeps: [Sweep]
    public var flashes: [Flash]

    /// `events` are board events in the order they happened; `shapeAt` says
    /// which blast shape the bomb at a position had (nil draws no sweep).
    public static func make(from events: [BoardEvent.Kind], shapeAt: (CellPosition) -> BlastShape?) -> BlastPlan {
        var start: [CellPosition: Int] = [:]
        var reach: [CellPosition: Int] = [:]
        var plan = BlastPlan(sweeps: [], flashes: [])
        for kind in events {
            switch kind {
            case .blasted(let cell, let bomb):
                let step = (start[bomb] ?? 0) + steps(from: bomb, to: cell)
                reach[cell] = step
                plan.flashes.append(Flash(cell: cell, step: step))
            case .bombFired(let position):
                let step = reach[position] ?? 0
                start[position] = step
                if let shape = shapeAt(position) {
                    plan.sweeps.append(Sweep(origin: position, shape: shape, startStep: step))
                }
            case .damaged, .broken, .ringCollected:
                break
            }
        }
        return plan
    }

    /// The sweep moves one cell per step, so a diagonal cell takes as many
    /// steps as the longer of its row and column distances.
    static func steps(from a: CellPosition, to b: CellPosition) -> Int {
        max(abs(a.row - b.row), abs(a.column - b.column))
    }
}
