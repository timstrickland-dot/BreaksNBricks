/// The aim preview: the path one ball would take, for drawing the dotted line.
///
/// It runs the same `BallPhysics.advance` as a real shot, on a copy of the
/// board with damage turned off, so the preview and the shot can't disagree
/// about any bounce they share. It takes the board by value and never changes
/// the caller's state.
public struct AimPreview: Hashable, Sendable {
    public enum End: Hashable, Sendable {
        /// The ball reached the floor.
        case floor
        /// The tick limit ran out first (bricks don't break in a preview, so a
        /// ball can bounce between them for a long time).
        case tickLimit
        /// It reached the first brick and the preview was cut there.
        case firstBrick
    }

    /// How much of the path to show.
    public enum Length: Hashable, Sendable {
        /// The whole path, to the floor.
        case toFloor
        /// Up to the first brick the ball would hit, with any wall bounces on
        /// the way (the full path was too long to read).
        case toFirstBrick
    }

    /// The launch point, then the ball's center at each contact, then where it
    /// ended. Straight lines between consecutive points are the path.
    public var points: [Vec2]
    /// The direction actually launched, after the anti-stall rule.
    public var launchDirection: Int
    public var end: End
}

extension BallPhysics {
    public func preview(aimIndex: Int, launchX: Int64, board: Board, maxTicks: Int = 2000,
                        length: AimPreview.Length = .toFloor) -> AimPreview {
        precondition(table.aimRange.contains(aimIndex), "aim index \(aimIndex) is outside the upward half")
        var scratch = board
        var ball = launchedBall(id: 0, x: launchX, aimIndex: aimIndex, board: board)
        let launchDirection = ball.direction
        var points = [ball.position]
        var contacts: [Contact] = []

        for tick in 0..<maxTicks where ball.inPlay {
            let before = contacts.count
            advance(&ball, tick: tick, board: &scratch, applyEffects: false, contacts: &contacts)
            for contact in contacts[before...] {
                points.append(contact.position)
                if length == .toFirstBrick && contact.brickHit != nil {
                    return AimPreview(points: points, launchDirection: launchDirection, end: .firstBrick)
                }
            }
        }
        if ball.inPlay { points.append(ball.position) }
        return AimPreview(points: points, launchDirection: launchDirection, end: ball.inPlay ? .tickLimit : .floor)
    }
}
