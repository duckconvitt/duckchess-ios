import Foundation

/// Synthesizes 36x36 2-channel baseline piece shape priors so mid-game first-time sync
/// works even before a board theme is calibrated.
enum UniversalPiecePriors {
    static func buildBaselinePrototypes() -> [Character: [[Float]]] {
        var result: [Character: [[Float]]] = [:]
        for ch in "PNBRQKpnbrqk" {
            let isWhite = ch.isUppercase
            let kind = Character(ch.lowercased())
            let lightTile = renderSyntheticSquare(kind: kind, isWhite: isWhite, tileLuma: 0.85)
            let darkTile = renderSyntheticSquare(kind: kind, isWhite: isWhite, tileLuma: 0.45)
            result[ch] = [
                DuckVisionEngine.computeSquareSignature(grayTile: lightTile, side: 48),
                DuckVisionEngine.computeSquareSignature(grayTile: darkTile, side: 48)
            ]
        }
        return result
    }

    private static func renderSyntheticSquare(kind: Character, isWhite: Bool, tileLuma: Float) -> [Float] {
        let size = 48
        var img = [Float](repeating: tileLuma, count: size * size)
        let fill: Float = isWhite ? 0.96 : 0.16
        let stroke: Float = isWhite ? 0.12 : 0.06
        for y in 0..<size {
            let ny = Float(y) / Float(size)
            for x in 0..<size {
                let nx = Float(x) / Float(size)
                let d = sdfPiece(kind: kind, x: nx, y: ny)
                if d < 0 {
                    img[y * size + x] = d > -0.045 ? stroke : fill
                }
            }
        }
        return img
    }

    private static func sdfPiece(kind: Character, x: Float, y: Float) -> Float {
        let dx = abs(x - 0.5)
        switch kind {
        case "p":
            let head = Float(hypot(Double(x - 0.5), Double(y - 0.30))) - 0.11
            let body = max(y - 0.84, max(0.38 - y, dx - (0.08 + 0.19 * max(0, y - 0.38) / 0.46)))
            return min(head, body)
        case "r":
            let base = max(abs(y - 0.78) - 0.08, dx - 0.25)
            let tower = max(abs(y - 0.52) - 0.22, dx - 0.16)
            let crown = max(abs(y - 0.24) - 0.08, dx - 0.22)
            return min(base, min(tower, crown))
        case "n":
            let base = max(abs(y - 0.78) - 0.08, dx - 0.24)
            let neck = Float(hypot(Double((x - 0.52) * 1.1), Double((y - 0.46) * 0.85))) - 0.21
            let snout = Float(hypot(Double((x - 0.36) * 1.3), Double((y - 0.34) * 1.6))) - 0.12
            return min(base, min(neck, snout))
        case "b":
            let base = max(abs(y - 0.79) - 0.07, dx - 0.24)
            let mitre = Float(hypot(Double((x - 0.5) * 1.25), Double((y - 0.48) * 0.9))) - 0.18
            let finial = Float(hypot(Double(x - 0.5), Double(y - 0.20))) - 0.06
            return min(base, min(mitre, finial))
        case "q":
            let base = max(abs(y - 0.79) - 0.07, dx - 0.26)
            let body = max(y - 0.75, max(0.32 - y, dx - (0.12 + 0.14 * (0.75 - y) / 0.43)))
            let crown = Float(hypot(Double(x - 0.5), Double(y - 0.22))) - 0.06
            return min(base, min(body, crown))
        default:
            let base = max(abs(y - 0.79) - 0.07, dx - 0.26)
            let body = max(abs(y - 0.53) - 0.20, dx - 0.20)
            let crossV = max(abs(y - 0.20) - 0.10, dx - 0.04)
            let crossH = max(abs(y - 0.18) - 0.04, dx - 0.10)
            return min(min(base, body), min(crossV, crossH))
        }
    }
}
