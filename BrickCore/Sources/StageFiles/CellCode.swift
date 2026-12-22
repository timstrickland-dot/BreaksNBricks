import BrickCore

/// The short text code for one cell in a stage file. See
/// `docs/stage-file-format.md` for the full table and drawings.
///
/// - `.` empty, `o` ring
/// - `P40` plain brick, health 40
/// - `TL25`, `TR25`, `BL25`, `BR25` triangle, health 25. The letters name the
///   corner where the right angle sits (the filled corner); the opposite
///   corner is the one cut away.
/// - `*r30`, `*c30`, `*x30`, `*s30` bomb, health 30, blasting its row, its
///   column, a cross (row and column), or the 3 x 3 square around it. The `*`
///   prefix keeps every bomb code clearly apart from every triangle code.
///
/// Health is a whole number from 1 up, written without a sign or leading zeros.
public enum CellCode {
    /// The cell a code stands for, or nil if it isn't a valid code.
    public static func cell(for code: String) -> Cell? {
        switch code {
        case ".": return .empty
        case "o": return .ring
        default: break
        }
        for (prefix, kind) in prefixes where code.hasPrefix(prefix) {
            guard let health = health(String(code.dropFirst(prefix.count))) else { return nil }
            return .brick(Brick(kind, health: health))
        }
        return nil
    }

    /// The code for a cell. Only the four standard blast shapes have codes.
    public static func code(for cell: Cell) -> String? {
        switch cell {
        case .empty: return "."
        case .ring: return "o"
        case .brick(let brick):
            guard brick.health >= 1, let prefix = prefixes.first(where: { $0.kind == brick.kind })?.prefix else { return nil }
            return prefix + String(brick.health)
        }
    }

    /// Every brick prefix and what it means.
    static let prefixes: [(prefix: String, kind: BrickKind)] = [
        ("TL", .triangle(.topLeft)),
        ("TR", .triangle(.topRight)),
        ("BL", .triangle(.bottomLeft)),
        ("BR", .triangle(.bottomRight)),
        ("*r", .bomb(.row)),
        ("*c", .bomb(.column)),
        ("*x", .bomb(.cross)),
        ("*s", .bomb(.square3x3)),
        ("P", .plain),
    ]

    /// If `code` is a bomb in the retired style (`Br30`, `Bc30`, `Bx30`,
    /// `Bs30`), the code to write instead (`*r30` and so on). Those codes
    /// differed from triangle codes only by case (`Br` against `BR`), so they
    /// were replaced; they are reported clearly rather than as unknown.

    public static func replacementForRetiredBombCode(_ code: String) -> String? {
        guard code.count >= 3, code.hasPrefix("B"), let shape = code.dropFirst().first, "rcxs".contains(shape),
              health(String(code.dropFirst(2))) != nil else { return nil }
        return "*" + code.dropFirst()
    }

    /// Digits only, no leading zero, at least 1.
    static func health(_ text: String) -> Int? {
        guard let first = text.first, first != "0", text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(text)
    }
}
