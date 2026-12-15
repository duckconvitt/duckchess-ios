import Foundation

/// Rasterizes active overlay arrows, wide triangle heads, glows, premove square tint borders,
/// and corner badges (★ / ✓ / !! / =Q / =N / =R / =B) into a canonical 384x384 boolean mask
/// so screen frames containing our own overlay never pollute piece or highlight recognition.
enum GeometricArrowMask {
    static func buildMask(
        boardSize: Int,
        orientation: String,
        suggestions: [MoveSuggestion],
        showArrows: Bool
    ) -> [Bool]? {
        guard showArrows, !suggestions.isEmpty else { return nil }
        var mask = [Bool](repeating: false, count: boardSize * boardSize)
        let cell = Double(boardSize) / 8.0
        let badgeRadius = max(7.0, cell * 0.23) + 3.5

        for s in suggestions {
            guard s.move.count >= 4 else { continue }
            let chars = Array(s.move)
            let fromSq = ChessPosition.parseSquare(String(chars[0...1]))
            let toSq = ChessPosition.parseSquare(String(chars[2...3]))
            if fromSq < 0 || toSq < 0 { continue }

            let fromVis = ChessPosition.squareToVisualIndex(fromSq, orientation: orientation)
            let toVis = ChessPosition.squareToVisualIndex(toSq, orientation: orientation)
            let x1 = (Double(fromVis % 8) + 0.5) * cell
            let y1 = (Double(fromVis / 8) + 0.5) * cell
            let x2 = (Double(toVis % 8) + 0.5) * cell
            let y2 = (Double(toVis / 8) + 0.5) * cell

            if s.category == .premove {
                // BoardOverlayUIView tints origin and destination squares; mask their background border
                // sampling region + arrow shaft + head while preserving interior piece silhouettes.
                paintSquareTintBorder(&mask, boardSize: boardSize, visIdx: fromVis, cell: cell)
                paintSquareTintBorder(&mask, boardSize: boardSize, visIdx: toVis, cell: cell)
                paintCapsule(&mask, size: boardSize, x1: x1, y1: y1, x2: x2, y2: y2, r: max(4.5, cell * 0.08) + 2.5)
            } else {
                let shaftHalfW = (s.category == .brilliant)
                    ? (max(5.5, cell * 0.11) + 2.5)
                    : (max(3.6, cell * 0.065) + 2.0)
                paintCapsule(&mask, size: boardSize, x1: x1, y1: y1, x2: x2, y2: y2, r: shaftHalfW)
            }

            let dx = x2 - x1
            let dy = y2 - y1
            let len = hypot(dx, dy)
            if len >= 1.0 {
                let ux = dx / len
                let uy = dy / len
                let tipX = x2 - ux * (cell * 0.08)
                let tipY = y2 - uy * (cell * 0.08)
                let baseX = x2 - ux * (cell * 0.40)
                let baseY = y2 - uy * (cell * 0.40)
                let wing = cell * 0.25 + 4.0
                let nx = -uy * wing
                let ny = ux * wing
                paintTriangle(
                    &mask,
                    size: boardSize,
                    ax: tipX, ay: tipY,
                    bx: baseX + nx, by: baseY + ny,
                    cx: baseX - nx, cy: baseY - ny
                )
            }

            // Corner marker badge (★ / ✓ / !! / =Q / =N / =R / =B)
            if s.category != .premove || s.promotionPieceChar() != nil {
                let badgeX = x2 + cell * 0.21
                let badgeY = y2 - cell * 0.21
                paintCircle(&mask, size: boardSize, cx: badgeX, cy: badgeY, r: max(badgeRadius, cell * 0.23))
            }
        }
        return mask
    }

    private static func paintSquareTintBorder(
        _ mask: inout [Bool],
        boardSize: Int,
        visIdx: Int,
        cell: Double
    ) {
        let col = visIdx % 8
        let row = visIdx / 8
        let x0 = max(0, min(boardSize - 1, Int((Double(col) * cell).rounded())))
        let x1 = max(x0 + 1, min(boardSize, Int((Double(col + 1) * cell).rounded())))
        let y0 = max(0, min(boardSize - 1, Int((Double(row) * cell).rounded())))
        let y1 = max(y0 + 1, min(boardSize, Int((Double(row + 1) * cell).rounded())))
        let border = max(7, Int((cell * 0.165).rounded()))

        for y in y0..<y1 {
            let rowOff = y * boardSize
            let onTopOrBot = (y - y0) < border || (y1 - 1 - y) < border
            if onTopOrBot {
                for x in x0..<x1 {
                    mask[rowOff + x] = true
                }
            } else {
                let leftEnd = max(x0, min(x1, x0 + border))
                for x in x0..<leftEnd {
                    mask[rowOff + x] = true
                }
                let rightStart = min(x1, max(x0, x1 - border))
                for x in rightStart..<x1 {
                    mask[rowOff + x] = true
                }
            }
        }
    }

    private static func paintTriangle(
        _ mask: inout [Bool],
        size: Int,
        ax: Double, ay: Double,
        bx: Double, by: Double,
        cx: Double, cy: Double
    ) {
        let minX = max(0, Int(min(ax, min(bx, cx))) - 1)
        let maxX = min(size - 1, Int(max(ax, max(bx, cx))) + 1)
        let minY = max(0, Int(min(ay, min(by, cy))) - 1)
        let maxY = min(size - 1, Int(max(ay, max(by, cy))) + 1)
        guard minX <= maxX, minY <= maxY else { return }

        func edge(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ px: Double, _ py: Double) -> Double {
            return (px - x1) * (y2 - y1) - (py - y1) * (x2 - x1)
        }

        for y in minY...maxY {
            let py = Double(y) + 0.5
            let rowOff = y * size
            for x in minX...maxX {
                let px = Double(x) + 0.5
                let e1 = edge(ax, ay, bx, by, px, py)
                let e2 = edge(bx, by, cx, cy, px, py)
                let e3 = edge(cx, cy, ax, ay, px, py)
                let hasNeg = (e1 < 0) || (e2 < 0) || (e3 < 0)
                let hasPos = (e1 > 0) || (e2 > 0) || (e3 > 0)
                if !(hasNeg && hasPos) {
                    mask[rowOff + x] = true
                }
            }
        }
    }

    private static func paintCircle(_ mask: inout [Bool], size: Int, cx: Double, cy: Double, r: Double) {
        let r2 = r * r
        let minX = max(0, Int(cx - r))
        let maxX = min(size - 1, Int(cx + r) + 1)
        let minY = max(0, Int(cy - r))
        let maxY = min(size - 1, Int(cy + r) + 1)
        guard minX <= maxX, minY <= maxY else { return }
        for y in minY...maxY {
            let dy = Double(y) - cy
            let rowOff = y * size
            for x in minX...maxX {
                let dx = Double(x) - cx
                if dx * dx + dy * dy <= r2 {
                    mask[rowOff + x] = true
                }
            }
        }
    }

    private static func paintCapsule(_ mask: inout [Bool], size: Int, x1: Double, y1: Double, x2: Double, y2: Double, r: Double) {
        let dx = x2 - x1
        let dy = y2 - y1
        let lenSq = dx * dx + dy * dy
        if lenSq < 1.0 {
            paintCircle(&mask, size: size, cx: x1, cy: y1, r: r)
            return
        }
        let r2 = r * r
        let minX = max(0, Int((min(x1, x2) - r).rounded()))
        let maxX = min(size - 1, Int((max(x1, x2) + r).rounded()))
        let minY = max(0, Int((min(y1, y2) - r).rounded()))
        let maxY = min(size - 1, Int((max(y1, y2) + r).rounded()))
        guard minX <= maxX, minY <= maxY else { return }
        for y in minY...maxY {
            let rowOff = y * size
            for x in minX...maxX {
                let t = max(0.0, min(1.0, ((Double(x) - x1) * dx + (Double(y) - y1) * dy) / lenSq))
                let ddx = Double(x) - (x1 + t * dx)
                let ddy = Double(y) - (y1 + t * dy)
                if ddx * ddx + ddy * ddy <= r2 {
                    mask[rowOff + x] = true
                }
            }
        }
    }
}
