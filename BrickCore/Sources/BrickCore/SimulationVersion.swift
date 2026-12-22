/// The version of the simulation rules and physics.
///
/// Bump this whenever a change could alter the outcome of any turn: physics,
/// collision, tie-breaking, the aim table or turn resolution. Layouts and
/// replays record the simulation version they were made with, so a change is
/// always deliberate and old replays can be flagged instead of silently drifting.
public enum SimulationVersion {
    public static let current = 1
}
