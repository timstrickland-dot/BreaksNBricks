import Observation
import SwiftUI
import UIKit

/// The palettes you can flip between in a Debug build. Release builds use `warm`.
enum PaletteChoice: String, CaseIterable, Identifiable {
    case green, warm, coolNight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .green: "Green"
        case .warm: "Warm"
        case .coolNight: "Cool night"
        }
    }

    var theme: PaletteTheme {
        switch self {
        case .green: .green
        case .warm: .warm
        case .coolNight: .coolNight
        }
    }
}

/// Everything a palette decides: the wall, the brick colors and the line colors.
struct PaletteTheme {
    var wall: UIColor
    var wallTile: UIColor
    /// Brick colors stepped through by health.
    var brickColors: [UIColor]
    /// The color of each subway line, line 1 first; later lines wrap around.
    var lineColors: [UIColor]

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> UIColor { UIColor(red: r, green: g, blue: b, alpha: 1) }

    /// Saturated greens on the near-black board: emerald, teal, lime, forest and fresh green.
    static let green = PaletteTheme(
        wall: rgb(0.07, 0.07, 0.08), wallTile: rgb(0.095, 0.095, 0.105),
        brickColors: [rgb(0.05, 0.56, 0.28), rgb(0.04, 0.50, 0.52), rgb(0.42, 0.62, 0.05), rgb(0.03, 0.40, 0.22), rgb(0.16, 0.68, 0.38)],
        lineColors: [rgb(0.05, 0.56, 0.28), rgb(0.04, 0.50, 0.52), rgb(0.42, 0.62, 0.05), rgb(0.03, 0.40, 0.22), rgb(0.16, 0.68, 0.38)])

    /// Ambers, oranges and deep reds.
    static let warm = PaletteTheme(
        wall: rgb(0.07, 0.07, 0.08), wallTile: rgb(0.095, 0.095, 0.105),
        brickColors: [rgb(0.80, 0.52, 0.04), rgb(0.92, 0.40, 0.06), rgb(0.88, 0.24, 0.12), rgb(0.78, 0.10, 0.20), rgb(0.55, 0.06, 0.16)],
        lineColors: [rgb(0.80, 0.52, 0.04), rgb(0.92, 0.40, 0.06), rgb(0.88, 0.24, 0.12), rgb(0.78, 0.10, 0.20), rgb(0.55, 0.06, 0.16)])

    /// Blues, teals and violets on a darker wall.
    static let coolNight = PaletteTheme(
        wall: rgb(0.035, 0.04, 0.07), wallTile: rgb(0.06, 0.065, 0.10),
        brickColors: [rgb(0.04, 0.56, 0.60), rgb(0.10, 0.46, 0.82), rgb(0.20, 0.32, 0.88), rgb(0.38, 0.24, 0.82), rgb(0.58, 0.24, 0.80)],
        lineColors: [rgb(0.04, 0.56, 0.60), rgb(0.10, 0.46, 0.82), rgb(0.20, 0.32, 0.88), rgb(0.38, 0.24, 0.82), rgb(0.58, 0.24, 0.80)])
}

/// The palette in use. Observable, so the screen redraws when another one is
/// picked in the debug panel. Remembered on the phone in Debug builds.
@Observable
final class PaletteSettings {
    static let shared = PaletteSettings()
    private static let key = "debugPalette"

    var choice: PaletteChoice = .warm {
        didSet {
            #if DEBUG
            UserDefaults.standard.set(choice.rawValue, forKey: Self.key)
            #endif
        }
    }

    private init() {
        #if DEBUG
        if let raw = UserDefaults.standard.string(forKey: Self.key), let stored = PaletteChoice(rawValue: raw) { choice = stored }
        #endif
    }
}

/// The colors the screens draw with: the current palette's, plus fixed colors
/// for bombs, the launcher, the warning strip and signs.
enum Palette {
    static var theme: PaletteTheme { PaletteSettings.shared.choice.theme }

    /// The station wall behind the board.
    static var wall: UIColor { theme.wall }
    /// Slightly lighter wall tiles, so the wall reads as tiles.
    static var wallTile: UIColor { theme.wallTile }
    static let bomb = UIColor(red: 0.27, green: 0.28, blue: 0.29, alpha: 1)
    static let launcher = UIColor(red: 0.36, green: 0.37, blue: 0.38, alpha: 1)
    static let platformYellow = UIColor(red: 0.96, green: 0.78, blue: 0.13, alpha: 1)
    static let signBlack = Color(red: 0.05, green: 0.05, blue: 0.05)

    /// The color of subway line `line` (1 is the first).
    static func line(_ line: Int) -> UIColor {
        let colors = theme.lineColors
        return colors[(max(line, 1) - 1) % colors.count]
    }

    /// A brick's color. Every palette steps through its hues as health rises,
    /// every few points of health, so neighbors differ at a glance and a brick
    /// changes color as its number counts down. White numbers stay readable
    /// on every color.
    static func brick(health: Int, weakest: Int, toughest: Int) -> UIColor {
        let hues = theme.brickColors
        let step = max(2, (toughest - weakest) / 10)
        return hues[max(0, (health - weakest) / step) % hues.count]
    }
}
