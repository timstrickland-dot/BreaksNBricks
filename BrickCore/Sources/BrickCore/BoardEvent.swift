/// Something that happened to the board during a volley.
public struct BoardEvent: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// A brick lost health and is still on the board.
        case damaged(CellPosition, healthLeft: Int)
        /// A brick's health reached 0 and it was removed.
        case broken(CellPosition)
        /// A bomb fired.
        case bombFired(CellPosition)
        /// A blast removed a brick outright.
        case blasted(CellPosition, byBomb: CellPosition)
        /// A ball touched a ring and took it: +1 to the next volley.
        case ringCollected(CellPosition)
    }

    public var tick: Int
    /// Subticks into the tick.
    public var subtick: Int64
    /// The ball that caused it (for a chain, the ball whose hit started it).
    public var ballID: Int
    public var kind: Kind

    public init(tick: Int, subtick: Int64, ballID: Int, kind: Kind) {
        self.tick = tick
        self.subtick = subtick
        self.ballID = ballID
        self.kind = kind
    }
}
