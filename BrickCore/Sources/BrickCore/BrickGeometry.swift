/// The outline of each brick shape: its flat faces and its corners.
///
/// A square has four faces and four corners. A triangle has its two legs (full
/// cell edges meeting at the right-angle corner), its 45 degree diagonal face,
/// and three corners. Each face knows its outward normal as an aim table index,
/// so reflections stay exact table arithmetic.

public enum BrickFace: String, Hashable, Sendable {
    case left, right, top, bottom
    /// A triangle's slanted 45 degree face.
    case diagonal
}

public enum CellCorner: String, Hashable, Sendable, CaseIterable {
    case bottomLeft, bottomRight, topLeft, topRight
}

/// One flat face of a brick, from `a` to `b`.
struct FaceGeometry: Hashable, Sendable {
    var face: BrickFace
    var a: Vec2
    var b: Vec2
    /// Outward normal, as an aim table index.
    var normalIndex: Int
}

/// One corner of a brick, and the faces that meet there.
struct CornerGeometry: Hashable, Sendable {
    var corner: CellCorner
    var point: Vec2
    var faceNormals: [Int]
}

enum BrickGeometry {
    // Outward normals as aim table indices. Diagonals sit half a quadrant
    // between the axes, so the step count per quadrant must be even.
    static func normalIndex(_ face: BrickFace, _ triangle: TriangleOrientation?, table: AimTable) -> Int {
        let q = table.stepsPerQuadrant
        switch face {
        case .right: return 0
        case .top: return q
        case .left: return 2 * q
        case .bottom: return 3 * q
        case .diagonal:
            // The diagonal faces away from the right-angle corner.
            switch triangle! {
            case .bottomLeft: return q / 2         // up-right
            case .bottomRight: return q + q / 2    // up-left
            case .topRight: return 2 * q + q / 2   // down-left
            case .topLeft: return 3 * q + q / 2    // down-right
            }
        }
    }

    static func point(_ corner: CellCorner, of r: Rect) -> Vec2 {
        switch corner {
        case .bottomLeft: Vec2(r.minX, r.minY)
        case .bottomRight: Vec2(r.maxX, r.minY)
        case .topLeft: Vec2(r.minX, r.maxY)
        case .topRight: Vec2(r.maxX, r.maxY)
        }
    }

    /// The sides of the cell a brick covers completely.
    static func fullSides(_ kind: BrickKind) -> [BrickFace] {
        switch kind {
        case .plain, .bomb: [.bottom, .top, .left, .right]
        case .triangle(let o):
            switch o {
            case .bottomLeft: [.bottom, .left]
            case .bottomRight: [.bottom, .right]
            case .topLeft: [.top, .left]
            case .topRight: [.top, .right]
            }
        }
    }

    /// The corners of a brick's outline. A triangle has every cell corner except
    /// the one opposite its right angle.
    static func corners(_ kind: BrickKind) -> [CellCorner] {
        switch kind {
        case .plain, .bomb: CellCorner.allCases
        case .triangle(let o):
            switch o {
            case .bottomLeft: [.bottomLeft, .bottomRight, .topLeft]
            case .bottomRight: [.bottomLeft, .bottomRight, .topRight]
            case .topLeft: [.bottomLeft, .topLeft, .topRight]
            case .topRight: [.bottomRight, .topLeft, .topRight]
            }
        }
    }

    /// A brick's faces, in a fixed order: bottom, top, left, right (whichever
    /// it has), then the diagonal.
    static func faces(_ kind: BrickKind, rect r: Rect, table: AimTable) -> [FaceGeometry] {
        let full = fullSides(kind)
        var result: [FaceGeometry] = []
        let bl = point(.bottomLeft, of: r), br = point(.bottomRight, of: r)
        let tl = point(.topLeft, of: r), tr = point(.topRight, of: r)
        let sides: [(BrickFace, Vec2, Vec2)] = [(.bottom, bl, br), (.top, tl, tr), (.left, bl, tl), (.right, br, tr)]
        for (face, a, b) in sides where full.contains(face) {
            result.append(FaceGeometry(face: face, a: a, b: b, normalIndex: normalIndex(face, nil, table: table)))
        }
        if case .triangle(let o) = kind {
            let ends: (Vec2, Vec2) = switch o {
            case .bottomLeft, .topRight: (br, tl)
            case .bottomRight, .topLeft: (bl, tr)
            }
            result.append(FaceGeometry(face: .diagonal, a: ends.0, b: ends.1,
                                       normalIndex: normalIndex(.diagonal, o, table: table)))
        }
        return result
    }

    /// A brick's corners, each with the normals of the two faces meeting there.
    static func cornerGeometry(_ kind: BrickKind, rect r: Rect, table: AimTable) -> [CornerGeometry] {
        let faces = faces(kind, rect: r, table: table)
        return corners(kind).map { corner in
            let p = point(corner, of: r)
            let normals = faces.filter { $0.a == p || $0.b == p }.map(\.normalIndex)
            return CornerGeometry(corner: corner, point: p, faceNormals: normals)
        }
    }

    /// The step to the neighboring cell across a side. Rows grow downward.
    static func offset(across side: BrickFace) -> CellOffset {
        switch side {
        case .bottom: CellOffset(rows: 1, columns: 0)
        case .top: CellOffset(rows: -1, columns: 0)
        case .left: CellOffset(rows: 0, columns: -1)
        case .right: CellOffset(rows: 0, columns: 1)
        case .diagonal: preconditionFailure("a diagonal face has no single neighbor")
        }
    }

    static func opposite(_ side: BrickFace) -> BrickFace {
        switch side {
        case .bottom: .top
        case .top: .bottom
        case .left: .right
        case .right: .left
        case .diagonal: .diagonal
        }
    }
}
