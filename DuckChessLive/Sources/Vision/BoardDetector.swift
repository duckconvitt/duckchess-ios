import Foundation

/// Multi-scale 8x8 digital chessboard locator using integral-image checkerboard parity
/// separation + 7 internal grid-line harmonics + full-res 1D chroma-aware edge snapping.
/// Supports full-width iPhone boards (x0 = 0, size = screenWidth), low-luma-contrast
/// Blue/Icy color themes, fast cached-region scroll invalidation, and center modal detection.
enum BoardDetector {
    struct DetectedRegion {
        let left: Int
        let top: Int
        let size: Int
        let confidence: Float
    }

    private static let tileSampleOffsets: [Float] = [0.18, 0.31, 0.44, 0.56, 0.69, 0.82]
    private static let stripNearOffsets: [Float] = [0.09, 0.17]
    private static let stripFarOffsets: [Float] = [0.83, 0.91]
    private static let stripCrossOffsets: [Float] = [0.24, 0.41, 0.59, 0.76]

    private struct Cand {
        let weighted: Float
        let raw: Float
        let between: Float
        let x: Int
        let y: Int
        let s: Int
    }

    private struct BoxEval {
        let score: Float
        let raw: Float
        let between: Float
    }

    static func locateBoard(pixels: [UInt32], origW: Int, origH: Int) -> DetectedRegion? {
        guard origW >= 160, origH >= 160, pixels.count >= origW * origH else { return nil }

        let maxDim = max(origW, origH)
        let scale = min(Float(1.0), Float(224.0) / Float(maxDim))
        let sw: Int
        let sh: Int
        let sPixels: [UInt32]
        if scale < 1.0 {
            sw = max(44, Int((Float(origW) * scale).rounded()))
            sh = max(44, Int((Float(origH) * scale).rounded()))
            sPixels = resizeBox(pixels, sw: origW, sh: origH, dw: sw, dh: sh)
        } else {
            sw = origW
            sh = origH
            sPixels = pixels
        }

        let minSide = min(sw, sh)
        guard minSide >= 44 else { return nil }

        // Build integral images for R, G, B and chroma-aware |gx|, |gy|
        let stride = sw + 1
        var rInt = [Float](repeating: 0, count: (sh + 1) * stride)
        var gInt = [Float](repeating: 0, count: (sh + 1) * stride)
        var bInt = [Float](repeating: 0, count: (sh + 1) * stride)
        var gxInt = [Float](repeating: 0, count: (sh + 1) * stride)
        var gyInt = [Float](repeating: 0, count: (sh + 1) * stride)
        var gray = [Float](repeating: 0, count: sw * sh)

        for y in 0..<sh {
            var rRow: Float = 0, gRow: Float = 0, bRow: Float = 0, gxRow: Float = 0, gyRow: Float = 0
            let yOff = y * sw
            let intOff = (y + 1) * stride
            let prevIntOff = y * stride
            for x in 0..<sw {
                let c = sPixels[yOff + x]
                let r = Float((c >> 16) & 0xFF)
                let g = Float((c >> 8) & 0xFF)
                let b = Float(c & 0xFF)
                let l = 0.299 * r + 0.587 * g + 0.114 * b
                gray[yOff + x] = l

                let gx: Float
                if x > 0 {
                    let cp = sPixels[yOff + x - 1]
                    let dl = abs(l - gray[yOff + x - 1])
                    let dc = max(
                        abs(r - Float((cp >> 16) & 0xFF)),
                        max(
                            abs(g - Float((cp >> 8) & 0xFF)),
                            abs(b - Float(cp & 0xFF))
                        )
                    )
                    gx = max(dl, 0.65 * dc)
                } else {
                    gx = 0
                }

                let gy: Float
                if y > 0 {
                    let cu = sPixels[(y - 1) * sw + x]
                    let dl = abs(l - gray[(y - 1) * sw + x])
                    let dc = max(
                        abs(r - Float((cu >> 16) & 0xFF)),
                        max(
                            abs(g - Float((cu >> 8) & 0xFF)),
                            abs(b - Float(cu & 0xFF))
                        )
                    )
                    gy = max(dl, 0.65 * dc)
                } else {
                    gy = 0
                }

                rRow += r; gRow += g; bRow += b; gxRow += gx; gyRow += gy
                let idx = intOff + x + 1
                let pIdx = prevIntOff + x + 1
                rInt[idx] = rInt[pIdx] + rRow
                gInt[idx] = gInt[pIdx] + gRow
                bInt[idx] = bInt[pIdx] + bRow
                gxInt[idx] = gxInt[pIdx] + gxRow
                gyInt[idx] = gyInt[pIdx] + gyRow
            }
        }

        var topCandidates: [Cand] = []
        let sizeStep = max(4, Int((Float(minSide) / 40.0).rounded()))
        let minCand = max(44, Int((Float(minSide) * 0.35).rounded()))

        var sizes: [Int] = []
        var sCur = minCand
        while sCur <= minSide {
            sizes.append(sCur)
            sCur += sizeStep
        }
        if sizes.isEmpty || sizes.last != minSide {
            sizes.append(minSide)
        }

        for size in sizes {
            let posStep = max(3, Int((Float(size) / 14.0).rounded()))
            var bestForSize: Cand? = nil
            var y = 0
            while y <= sh - size {
                var x = 0
                while x <= sw - size {
                    let ev = evalBox(bx: x, by: y, bs: size, sw: sw, sh: sh, stride: stride, rInt: rInt, gInt: gInt, bInt: bInt, gxInt: gxInt, gyInt: gyInt, useMedian: false)
                    let weighted = ev.score * pow(Float(size) / Float(minSide), 1.2)
                    if bestForSize == nil || weighted > bestForSize!.weighted {
                        bestForSize = Cand(weighted: weighted, raw: ev.raw, between: ev.between, x: x, y: y, s: size)
                    }
                    if x == sw - size { break }
                    x = min(sw - size, x + posStep)
                }
                if y == sh - size { break }
                y = min(sh - size, y + posStep)
            }
            if let b = bestForSize { topCandidates.append(b) }
        }

        guard !topCandidates.isEmpty else { return nil }
        topCandidates.sort { $0.weighted > $1.weighted }

        var bestFine: Cand? = nil
        for c in topCandidates.prefix(3) {
            let pr = max(4, Int((Float(c.s) / 12.0).rounded()))
            let sr = max(4, sizeStep * 2)
            let sStart = max(44, c.s - sr)
            let sEnd = min(minSide, c.s + sr)
            var coarseHits: [Cand] = []
            var cs = sStart
            while cs <= sEnd {
                let yMin = max(0, c.y - pr)
                let yMax = min(sh - cs, c.y + pr)
                let xMin = max(0, c.x - pr)
                let xMax = min(sw - cs, c.x + pr)
                var cy = yMin
                while cy <= yMax {
                    var cx = xMin
                    while cx <= xMax {
                        let ev = evalBox(bx: cx, by: cy, bs: cs, sw: sw, sh: sh, stride: stride, rInt: rInt, gInt: gInt, bInt: bInt, gxInt: gxInt, gyInt: gyInt, useMedian: false)
                        let wScore = ev.score * pow(Float(cs) / Float(minSide), 0.5)
                        coarseHits.append(Cand(weighted: wScore, raw: ev.raw, between: ev.between, x: cx, y: cy, s: cs))
                        cx += 2
                    }
                    cy += 2
                }
                cs += 2
            }
            coarseHits.sort { $0.weighted > $1.weighted }
            for sub in coarseHits.prefix(20) {
                let ev = evalBox(bx: sub.x, by: sub.y, bs: sub.s, sw: sw, sh: sh, stride: stride, rInt: rInt, gInt: gInt, bInt: bInt, gxInt: gxInt, gyInt: gyInt, useMedian: true)
                let wScore = ev.score * pow(Float(sub.s) / Float(minSide), 0.5)
                if bestFine == nil || wScore > bestFine!.weighted {
                    bestFine = Cand(weighted: wScore, raw: ev.raw, between: ev.between, x: sub.x, y: sub.y, s: sub.s)
                }
            }
        }

        guard let fine = bestFine, fine.raw >= 1.35, fine.between >= 15.0 else { return nil }

        var bestPolish = fine
        let psMin = max(44, fine.s - 2)
        let psMax = min(minSide, fine.s + 2)
        if psMin <= psMax {
            for ps in psMin...psMax {
                let pyMin = max(0, fine.y - 2)
                let pyMax = min(sh - ps, fine.y + 2)
                let pxMin = max(0, fine.x - 2)
                let pxMax = min(sw - ps, fine.x + 2)
                guard pyMin <= pyMax, pxMin <= pxMax else { continue }
                for py in pyMin...pyMax {
                    for px in pxMin...pxMax {
                        let ev = evalBox(bx: px, by: py, bs: ps, sw: sw, sh: sh, stride: stride, rInt: rInt, gInt: gInt, bInt: bInt, gxInt: gxInt, gyInt: gyInt, useMedian: true)
                        let wScore = ev.score * pow(Float(ps) / Float(minSide), 0.5)
                        if wScore > bestPolish.weighted {
                            bestPolish = Cand(weighted: wScore, raw: ev.raw, between: ev.between, x: px, y: py, s: ps)
                        }
                    }
                }
            }
        }
        guard bestPolish.raw >= 1.35, bestPolish.between >= 15.0 else { return nil }

        let invScale = Float(origW) / Float(sw)
        let left0 = max(0, Int((Float(bestPolish.x) * invScale).rounded()))
        let top0 = max(0, Int((Float(bestPolish.y) * invScale).rounded()))
        let size0 = min(max(160, Int((Float(bestPolish.s) * invScale).rounded())), min(origW - left0, origH - top0))

        let snapped = snapBoardFullRes(pixels: pixels, w: origW, h: origH, left0: left0, top0: top0, size0: size0, invScale: invScale)
        return DetectedRegion(left: snapped.0, top: snapped.1, size: snapped.2, confidence: bestPolish.raw)
    }

    /// Fast cached-region validation checking bounds, overall checkerboard parity separation,
    /// 4-edge (row 0, row 7, col 0, col 7) parity, and sub-cell boundary-strip parity so even
    /// a fractional 0.25..2 rank webpage scroll inside WKWebView immediately returns false.
    static func verifyCachedRegion(
        pixels: [UInt32],
        origW: Int,
        origH: Int,
        region: DetectedRegion
    ) -> Bool {
        guard origW >= 160, origH >= 160, pixels.count >= origW * origH else { return false }
        let left = region.left
        let top = region.top
        let size = region.size
        guard size >= 120, left >= 0, top >= 0, left + size <= origW, top + size <= origH else { return false }

        let cell = Float(size) / 8.0
        var tileR = [Float](repeating: 0, count: 64)
        var tileG = [Float](repeating: 0, count: 64)
        var tileB = [Float](repeating: 0, count: 64)
        var lr = [Float](repeating: 0, count: 32)
        var lg = [Float](repeating: 0, count: 32)
        var lb = [Float](repeating: 0, count: 32)
        var dr = [Float](repeating: 0, count: 32)
        var dg = [Float](repeating: 0, count: 32)
        var db = [Float](repeating: 0, count: 32)
        var li = 0
        var di = 0

        let nSamples = tileSampleOffsets.count * tileSampleOffsets.count
        let invSamples = Float(1.0) / Float(nSamples)

        for r in 0..<8 {
            let yBase = Float(top) + Float(r) * cell
            for c in 0..<8 {
                let xBase = Float(left) + Float(c) * cell
                var sr: Float = 0
                var sg: Float = 0
                var sb: Float = 0
                for oy in tileSampleOffsets {
                    let py = max(0, min(origH - 1, Int(yBase + oy * cell)))
                    let rowOff = py * origW
                    for ox in tileSampleOffsets {
                        let px = max(0, min(origW - 1, Int(xBase + ox * cell)))
                        let argb = pixels[rowOff + px]
                        sr += Float((argb >> 16) & 0xFF)
                        sg += Float((argb >> 8) & 0xFF)
                        sb += Float(argb & 0xFF)
                    }
                }
                let mr = sr * invSamples
                let mg = sg * invSamples
                let mb = sb * invSamples
                let tIdx = r * 8 + c
                tileR[tIdx] = mr
                tileG[tIdx] = mg
                tileB[tIdx] = mb
                if ((r + c) & 1) == 0 {
                    lr[li] = mr; lg[li] = mg; lb[li] = mb; li += 1
                } else {
                    dr[di] = mr; dg[di] = mg; db[di] = mb; di += 1
                }
            }
        }

        let fc0 = median32(lr)
        let fc1 = median32(lg)
        let fc2 = median32(lb)
        let sc0 = median32(dr)
        let sc1 = median32(dg)
        let sc2 = median32(db)

        let dr0 = fc0 - sc0
        let dg0 = fc1 - sc1
        let db0 = fc2 - sc2
        let between = sqrt(dr0 * dr0 + dg0 * dg0 + db0 * db0)
        if between < 14.0 { return false }

        var d0 = [Float](repeating: 0, count: 32)
        var d1 = [Float](repeating: 0, count: 32)
        for i in 0..<32 {
            let l0 = lr[i] - fc0, l1 = lg[i] - fc1, l2 = lb[i] - fc2
            let k0 = dr[i] - sc0, k1 = dg[i] - sc1, k2 = db[i] - sc2
            d0[i] = sqrt(l0 * l0 + l1 * l1 + l2 * l2)
            d1[i] = sqrt(k0 * k0 + k1 * k1 + k2 * k2)
        }
        d0.sort()
        d1.sort()
        let medWithin = 0.5 * (0.5 * (d0[15] + d0[16]) + 0.5 * (d1[15] + d1[16]))
        let p75Within = 0.5 * (d0[24] + d1[24])
        let wComb = 0.6 * medWithin + 0.4 * p75Within

        let denom = between * between + 1e-5

        // Piece-free tile background border samples (upper strip + mid-sides) so an outer rank/file
        // where 4 dark pieces happen to sit on all 4 light squares still exhibits true tile alternation,
        // while off-board scrolled headers/footers have ~0 parity on both.
        var bgTileR = [Float](repeating: 0, count: 64)
        var bgTileG = [Float](repeating: 0, count: 64)
        var bgTileB = [Float](repeating: 0, count: 64)
        let sideMidY: [Float] = [0.32, 0.50]
        let sideBorderX: [Float] = [0.09, 0.91]
        let invBgSamples: Float = 1.0 / 12.0

        for r in 0..<8 {
            let yBase = Float(top) + Float(r) * cell
            for c in 0..<8 {
                let xBase = Float(left) + Float(c) * cell
                var sr: Float = 0, sg: Float = 0, sb: Float = 0
                for oy in stripNearOffsets {
                    let py = max(0, min(origH - 1, Int(yBase + oy * cell)))
                    let rowOff = py * origW
                    for ox in stripCrossOffsets {
                        let px = max(0, min(origW - 1, Int(xBase + ox * cell)))
                        let argb = pixels[rowOff + px]
                        sr += Float((argb >> 16) & 0xFF)
                        sg += Float((argb >> 8) & 0xFF)
                        sb += Float(argb & 0xFF)
                    }
                }
                for oy in sideMidY {
                    let py = max(0, min(origH - 1, Int(yBase + oy * cell)))
                    let rowOff = py * origW
                    for ox in sideBorderX {
                        let px = max(0, min(origW - 1, Int(xBase + ox * cell)))
                        let argb = pixels[rowOff + px]
                        sr += Float((argb >> 16) & 0xFF)
                        sg += Float((argb >> 8) & 0xFF)
                        sb += Float(argb & 0xFF)
                    }
                }
                let idx = r * 8 + c
                bgTileR[idx] = sr * invBgSamples
                bgTileG[idx] = sg * invBgSamples
                bgTileB[idx] = sb * invBgSamples
            }
        }

        func rowEdgeParityFrom(_ srcR: [Float], _ srcG: [Float], _ srcB: [Float], _ r: Int) -> Float {
            var er: Float = 0, eg: Float = 0, eb: Float = 0
            var or0: Float = 0, og: Float = 0, ob: Float = 0
            for c in 0..<8 {
                let idx = r * 8 + c
                if ((r + c) & 1) == 0 {
                    er += srcR[idx]; eg += srcG[idx]; eb += srcB[idx]
                } else {
                    or0 += srcR[idx]; og += srcG[idx]; ob += srcB[idx]
                }
            }
            let dR = (er - or0) * 0.25
            let dG = (eg - og) * 0.25
            let dB = (eb - ob) * 0.25
            return (dR * dr0 + dG * dg0 + dB * db0) / denom
        }

        func colEdgeParityFrom(_ srcR: [Float], _ srcG: [Float], _ srcB: [Float], _ c: Int) -> Float {
            var er: Float = 0, eg: Float = 0, eb: Float = 0
            var or0: Float = 0, og: Float = 0, ob: Float = 0
            for r in 0..<8 {
                let idx = r * 8 + c
                if ((r + c) & 1) == 0 {
                    er += srcR[idx]; eg += srcG[idx]; eb += srcB[idx]
                } else {
                    or0 += srcR[idx]; og += srcG[idx]; ob += srcB[idx]
                }
            }
            let dR = (er - or0) * 0.25
            let dG = (eg - og) * 0.25
            let dB = (eb - ob) * 0.25
            return (dR * dr0 + dG * dg0 + dB * db0) / denom
        }

        let edgeRow0 = max(rowEdgeParityFrom(tileR, tileG, tileB, 0), rowEdgeParityFrom(bgTileR, bgTileG, bgTileB, 0))
        let edgeRow7 = max(rowEdgeParityFrom(tileR, tileG, tileB, 7), rowEdgeParityFrom(bgTileR, bgTileG, bgTileB, 7))
        let edgeCol0 = max(colEdgeParityFrom(tileR, tileG, tileB, 0), colEdgeParityFrom(bgTileR, bgTileG, bgTileB, 0))
        let edgeCol7 = max(colEdgeParityFrom(tileR, tileG, tileB, 7), colEdgeParityFrom(bgTileR, bgTileG, bgTileB, 7))

        let minEdgeParity = min(min(edgeRow0, edgeRow7), min(edgeCol0, edgeCol7))
        if minEdgeParity < 0.22 { return false }

        let clampedEdge = max(Float(0.04), min(Float(1.0), minEdgeParity / 0.22))
        let edgeFactor = clampedEdge * clampedEdge
        let raw = (between / (5.0 + wComb)) * edgeFactor
        if raw < 1.18 { return false }

        func horizontalStripParity(_ yOffsets: [Float]) -> Float {
            var er: Float = 0, eg: Float = 0, eb: Float = 0
            var or0: Float = 0, og: Float = 0, ob: Float = 0
            let invCellSamples = Float(1.0) / Float(yOffsets.count * stripCrossOffsets.count)
            for r in 0..<8 {
                let yBase = Float(top) + Float(r) * cell
                for c in 0..<8 {
                    let xBase = Float(left) + Float(c) * cell
                    var sr: Float = 0, sg: Float = 0, sb: Float = 0
                    for oy in yOffsets {
                        let py = max(0, min(origH - 1, Int(yBase + oy * cell)))
                        let rowOff = py * origW
                        for ox in stripCrossOffsets {
                            let px = max(0, min(origW - 1, Int(xBase + ox * cell)))
                            let argb = pixels[rowOff + px]
                            sr += Float((argb >> 16) & 0xFF)
                            sg += Float((argb >> 8) & 0xFF)
                            sb += Float(argb & 0xFF)
                        }
                    }
                    if ((r + c) & 1) == 0 {
                        er += sr * invCellSamples; eg += sg * invCellSamples; eb += sb * invCellSamples
                    } else {
                        or0 += sr * invCellSamples; og += sg * invCellSamples; ob += sb * invCellSamples
                    }
                }
            }
            let dR = (er - or0) / 32.0
            let dG = (eg - og) / 32.0
            let dB = (eb - ob) / 32.0
            return (dR * dr0 + dG * dg0 + dB * db0) / denom
        }

        func verticalStripParity(_ xOffsets: [Float]) -> Float {
            var er: Float = 0, eg: Float = 0, eb: Float = 0
            var or0: Float = 0, og: Float = 0, ob: Float = 0
            let invCellSamples = Float(1.0) / Float(xOffsets.count * stripCrossOffsets.count)
            for r in 0..<8 {
                let yBase = Float(top) + Float(r) * cell
                for c in 0..<8 {
                    let xBase = Float(left) + Float(c) * cell
                    var sr: Float = 0, sg: Float = 0, sb: Float = 0
                    for oy in stripCrossOffsets {
                        let py = max(0, min(origH - 1, Int(yBase + oy * cell)))
                        let rowOff = py * origW
                        for ox in xOffsets {
                            let px = max(0, min(origW - 1, Int(xBase + ox * cell)))
                            let argb = pixels[rowOff + px]
                            sr += Float((argb >> 16) & 0xFF)
                            sg += Float((argb >> 8) & 0xFF)
                            sb += Float(argb & 0xFF)
                        }
                    }
                    if ((r + c) & 1) == 0 {
                        er += sr * invCellSamples; eg += sg * invCellSamples; eb += sb * invCellSamples
                    } else {
                        or0 += sr * invCellSamples; og += sg * invCellSamples; ob += sb * invCellSamples
                    }
                }
            }
            let dR = (er - or0) / 32.0
            let dG = (eg - og) / 32.0
            let dB = (eb - ob) / 32.0
            return (dR * dr0 + dG * dg0 + dB * db0) / denom
        }

        let topStrip = horizontalStripParity(stripNearOffsets)
        let botStrip = horizontalStripParity(stripFarOffsets)
        let leftStrip = verticalStripParity(stripNearOffsets)
        let rightStrip = verticalStripParity(stripFarOffsets)

        return min(min(topStrip, botStrip), min(leftStrip, rightStrip)) >= 0.22
    }

    /// Returns true when the outer border ring of `region` still exhibits chessboard tile
    /// alternation, but the inner 4x4 center squares (rows 2..5, cols 2..5) have collapsed
    /// checkerboard alternation due to a uniform/card modal overlay (e.g. Game Over / Victory popup).
    static func isCenterModalOccluded(
        pixels: [UInt32],
        origW: Int,
        origH: Int,
        region: DetectedRegion
    ) -> Bool {
        guard origW >= 160, origH >= 160, pixels.count >= origW * origH else { return false }
        let left = region.left
        let top = region.top
        let size = region.size
        guard size >= 120, left >= 0, top >= 0, left + size <= origW, top + size <= origH else { return false }

        let cell = Float(size) / 8.0
        var tileR = [Float](repeating: 0, count: 64)
        var tileG = [Float](repeating: 0, count: 64)
        var tileB = [Float](repeating: 0, count: 64)
        let nSamples = tileSampleOffsets.count * tileSampleOffsets.count
        let invSamples = Float(1.0) / Float(nSamples)

        for r in 0..<8 {
            let yBase = Float(top) + Float(r) * cell
            for c in 0..<8 {
                let xBase = Float(left) + Float(c) * cell
                var sr: Float = 0, sg: Float = 0, sb: Float = 0
                for oy in tileSampleOffsets {
                    let py = max(0, min(origH - 1, Int(yBase + oy * cell)))
                    let rowOff = py * origW
                    for ox in tileSampleOffsets {
                        let px = max(0, min(origW - 1, Int(xBase + ox * cell)))
                        let argb = pixels[rowOff + px]
                        sr += Float((argb >> 16) & 0xFF)
                        sg += Float((argb >> 8) & 0xFF)
                        sb += Float(argb & 0xFF)
                    }
                }
                let idx = r * 8 + c
                tileR[idx] = sr * invSamples
                tileG[idx] = sg * invSamples
                tileB[idx] = sb * invSamples
            }
        }

        var outEvenR: [Float] = [], outEvenG: [Float] = [], outEvenB: [Float] = []
        var outOddR: [Float] = [], outOddG: [Float] = [], outOddB: [Float] = []
        var inEvenR: [Float] = [], inEvenG: [Float] = [], inEvenB: [Float] = []
        var inOddR: [Float] = [], inOddG: [Float] = [], inOddB: [Float] = []

        for r in 0..<8 {
            for c in 0..<8 {
                let idx = r * 8 + c
                let isEven = ((r + c) & 1) == 0
                if r == 0 || r == 7 || c == 0 || c == 7 {
                    if isEven {
                        outEvenR.append(tileR[idx]); outEvenG.append(tileG[idx]); outEvenB.append(tileB[idx])
                    } else {
                        outOddR.append(tileR[idx]); outOddG.append(tileG[idx]); outOddB.append(tileB[idx])
                    }
                } else if (2...5).contains(r) && (2...5).contains(c) {
                    if isEven {
                        inEvenR.append(tileR[idx]); inEvenG.append(tileG[idx]); inEvenB.append(tileB[idx])
                    } else {
                        inOddR.append(tileR[idx]); inOddG.append(tileG[idx]); inOddB.append(tileB[idx])
                    }
                }
            }
        }

        let oEr = medianOf(outEvenR), oEg = medianOf(outEvenG), oEb = medianOf(outEvenB)
        let oOr = medianOf(outOddR), oOg = medianOf(outOddG), oOb = medianOf(outOddB)

        let dr0 = oEr - oOr
        let dg0 = oEg - oOg
        let db0 = oEb - oOb
        let outerBetween = sqrt(dr0 * dr0 + dg0 * dg0 + db0 * db0)
        if outerBetween < 14.0 { return false }
        let denom = outerBetween * outerBetween + 1e-5

        func pairParity(_ idxA: Int, _ idxB: Int, _ aIsEven: Bool) -> Float {
            let evenIdx = aIsEven ? idxA : idxB
            let oddIdx = aIsEven ? idxB : idxA
            let dR = tileR[evenIdx] - tileR[oddIdx]
            let dG = tileG[evenIdx] - tileG[oddIdx]
            let dB = tileB[evenIdx] - tileB[oddIdx]
            return (dR * dr0 + dG * dg0 + dB * db0) / denom
        }

        var outerAltHits = 0
        var outerPairs = 0
        for c in 0..<7 {
            if pairParity(c, c + 1, (c & 1) == 0) >= 0.22 { outerAltHits += 1 }
            if pairParity(7 * 8 + c, 7 * 8 + c + 1, ((7 + c) & 1) == 0) >= 0.22 { outerAltHits += 1 }
            outerPairs += 2
        }
        for r in 0..<7 {
            if pairParity(r * 8, (r + 1) * 8, (r & 1) == 0) >= 0.22 { outerAltHits += 1 }
            if pairParity(r * 8 + 7, (r + 1) * 8 + 7, ((r + 7) & 1) == 0) >= 0.22 { outerAltHits += 1 }
            outerPairs += 2
        }
        if outerAltHits < Int(Float(outerPairs) * 0.46) { return false }

        let iEr = medianOf(inEvenR), iEg = medianOf(inEvenG), iEb = medianOf(inEvenB)
        let iOr = medianOf(inOddR), iOg = medianOf(inOddG), iOb = medianOf(inOddB)
        let innerParityRatio = ((iEr - iOr) * dr0 + (iEg - iOg) * dg0 + (iEb - iOb) * db0) / denom

        var innerAltHits = 0
        var innerPairs = 0
        for r in 2...5 {
            for c in 2...4 {
                if pairParity(r * 8 + c, r * 8 + c + 1, ((r + c) & 1) == 0) >= 0.25 { innerAltHits += 1 }
                innerPairs += 1
            }
        }
        for r in 2...4 {
            for c in 2...5 {
                if pairParity(r * 8 + c, (r + 1) * 8 + c, ((r + c) & 1) == 0) >= 0.25 { innerAltHits += 1 }
                innerPairs += 1
            }
        }
        let innerAltFrac = Float(innerAltHits) / Float(max(1, innerPairs))
        return innerParityRatio < 0.24 && innerAltFrac < 0.30
    }

    private static func evalBox(
        bx: Int, by: Int, bs: Int, sw: Int, sh: Int, stride: Int,
        rInt: [Float], gInt: [Float], bInt: [Float], gxInt: [Float], gyInt: [Float],
        useMedian: Bool
    ) -> BoxEval {
        let cell = Float(bs) / 8.0
        let inset = max(1, Int((cell * 0.14).rounded()))

        var lr = [Float](repeating: 0, count: 32)
        var lg = [Float](repeating: 0, count: 32)
        var lb = [Float](repeating: 0, count: 32)
        var dr = [Float](repeating: 0, count: 32)
        var dg = [Float](repeating: 0, count: 32)
        var db = [Float](repeating: 0, count: 32)
        var tileR = [Float](repeating: 0, count: 64)
        var tileG = [Float](repeating: 0, count: 64)
        var tileB = [Float](repeating: 0, count: 64)
        var li = 0
        var di = 0

        for r in 0..<8 {
            let y1 = max(0, min(sh - 1, Int((Float(by) + Float(r) * cell + Float(inset)).rounded())))
            let y2 = max(y1 + 1, min(sh, Int((Float(by) + Float(r + 1) * cell - Float(inset)).rounded())))
            for c in 0..<8 {
                let x1 = max(0, min(sw - 1, Int((Float(bx) + Float(c) * cell + Float(inset)).rounded())))
                let x2 = max(x1 + 1, min(sw, Int((Float(bx) + Float(c + 1) * cell - Float(inset)).rounded())))
                let area = Float(max(1, (x2 - x1) * (y2 - y1)))
                let mr = rectSum(rInt, stride, x1, y1, x2, y2) / area
                let mg = rectSum(gInt, stride, x1, y1, x2, y2) / area
                let mb = rectSum(bInt, stride, x1, y1, x2, y2) / area
                let tIdx = r * 8 + c
                tileR[tIdx] = mr; tileG[tIdx] = mg; tileB[tIdx] = mb
                if ((r + c) & 1) == 0 {
                    lr[li] = mr; lg[li] = mg; lb[li] = mb; li += 1
                } else {
                    dr[di] = mr; dg[di] = mg; db[di] = mb; di += 1
                }
            }
        }

        let fc0: Float, fc1: Float, fc2: Float
        let sc0: Float, sc1: Float, sc2: Float
        let wComb: Float

        if useMedian {
            fc0 = median32(lr); fc1 = median32(lg); fc2 = median32(lb)
            sc0 = median32(dr); sc1 = median32(dg); sc2 = median32(db)
            var d0 = [Float](repeating: 0, count: 32)
            var d1 = [Float](repeating: 0, count: 32)
            for i in 0..<32 {
                d0[i] = sqrt((lr[i] - fc0) * (lr[i] - fc0) + (lg[i] - fc1) * (lg[i] - fc1) + (lb[i] - fc2) * (lb[i] - fc2))
                d1[i] = sqrt((dr[i] - sc0) * (dr[i] - sc0) + (dg[i] - sc1) * (dg[i] - sc1) + (db[i] - sc2) * (db[i] - sc2))
            }
            d0.sort(); d1.sort()
            let medW = 0.5 * (0.5 * (d0[15] + d0[16]) + 0.5 * (d1[15] + d1[16]))
            let p75W = 0.5 * (d0[24] + d1[24])
            wComb = 0.6 * medW + 0.4 * p75W
        } else {
            var sLr: Float = 0, sLg: Float = 0, sLb: Float = 0
            var sDr: Float = 0, sDg: Float = 0, sDb: Float = 0
            for i in 0..<32 {
                sLr += lr[i]; sLg += lg[i]; sLb += lb[i]
                sDr += dr[i]; sDg += dg[i]; sDb += db[i]
            }
            fc0 = sLr / 32.0; fc1 = sLg / 32.0; fc2 = sLb / 32.0
            sc0 = sDr / 32.0; sc1 = sDg / 32.0; sc2 = sDb / 32.0
            var v0: Float = 0, v1: Float = 0
            for i in 0..<32 {
                v0 += (lr[i] - fc0) * (lr[i] - fc0) + (lg[i] - fc1) * (lg[i] - fc1) + (lb[i] - fc2) * (lb[i] - fc2)
                v1 += (dr[i] - sc0) * (dr[i] - sc0) + (dg[i] - sc1) * (dg[i] - sc1) + (db[i] - sc2) * (db[i] - sc2)
            }
            wComb = 0.5 * (sqrt(v0 / 32.0) + sqrt(v1 / 32.0))
        }

        let between = sqrt((fc0 - sc0) * (fc0 - sc0) + (fc1 - sc1) * (fc1 - sc1) + (fc2 - sc2) * (fc2 - sc2))
        let dr0 = fc0 - sc0, dg0 = fc1 - sc1, db0 = fc2 - sc2
        let denom = between * between + 1e-5

        func rowEdgeParity(_ r: Int) -> Float {
            var er: Float = 0, eg: Float = 0, eb: Float = 0
            var or0: Float = 0, og: Float = 0, ob: Float = 0
            for c in 0..<8 {
                let idx = r * 8 + c
                if ((r + c) & 1) == 0 {
                    er += tileR[idx]; eg += tileG[idx]; eb += tileB[idx]
                } else {
                    or0 += tileR[idx]; og += tileG[idx]; ob += tileB[idx]
                }
            }
            return ((er - or0) * 0.25 * dr0 + (eg - og) * 0.25 * dg0 + (eb - ob) * 0.25 * db0) / denom
        }

        func colEdgeParity(_ c: Int) -> Float {
            var er: Float = 0, eg: Float = 0, eb: Float = 0
            var or0: Float = 0, og: Float = 0, ob: Float = 0
            for r in 0..<8 {
                let idx = r * 8 + c
                if ((r + c) & 1) == 0 {
                    er += tileR[idx]; eg += tileG[idx]; eb += tileB[idx]
                } else {
                    or0 += tileR[idx]; og += tileG[idx]; ob += tileB[idx]
                }
            }
            return ((er - or0) * 0.25 * dr0 + (eg - og) * 0.25 * dg0 + (eb - ob) * 0.25 * db0) / denom
        }

        let minEdgeParity = min(min(rowEdgeParity(0), rowEdgeParity(7)), min(colEdgeParity(0), colEdgeParity(7)))
        let clampedEdge = max(Float(0.04), min(Float(1.0), minEdgeParity / 0.22))
        let edgeFactor = clampedEdge * clampedEdge

        let yTop = max(0, min(sh - 1, by))
        let yBot = max(1, min(sh, by + bs))
        let xLft = max(0, min(sw - 1, bx))
        let xRgt = max(1, min(sw, bx + bs))
        var vBand: Float = 0
        var hBand: Float = 0
        for k in 1...7 {
            let vx = max(1, min(sw - 2, Int((Float(bx) + Float(k) * cell).rounded())))
            let vy = max(1, min(sh - 2, Int((Float(by) + Float(k) * cell).rounded())))
            vBand += rectSum(gxInt, stride, vx - 1, yTop, vx + 1, yBot) / Float(max(1, (yBot - yTop) * 2))
            hBand += rectSum(gyInt, stride, xLft, vy - 1, xRgt, vy + 1) / Float(max(1, (xRgt - xLft) * 2))
        }
        vBand /= 7.0
        hBand /= 7.0

        let totalGx = rectSum(gxInt, stride, bx, by, bx + bs - 1, by + bs) / Float(max(1, bs * (bs - 1)))
        let totalGy = rectSum(gyInt, stride, bx, by, bx + bs, by + bs - 1) / Float(max(1, (bs - 1) * bs))
        let gridRatio = max(0.5, min(2.5, 0.5 * (vBand / (totalGx + 2.0) + hBand / (totalGy + 2.0))))

        let raw = (between / (5.0 + wComb)) * edgeFactor
        return BoxEval(score: raw * gridRatio, raw: raw, between: between)
    }

    private static func snapBoardFullRes(pixels: [UInt32], w: Int, h: Int, left0: Int, top0: Int, size0: Int, invScale: Float) -> (Int, Int, Int) {
        let margin = max(12, Int((Float(size0) * 0.05).rounded()))
        let rx1 = max(0, left0 - margin)
        let ry1 = max(0, top0 - margin)
        let rx2 = min(w, left0 + size0 + margin)
        let ry2 = min(h, top0 + size0 + margin)
        let rw = rx2 - rx1
        let rh = ry2 - ry1
        guard rw >= 80, rh >= 80 else { return (left0, top0, size0) }

        var roi = [Float](repeating: 0, count: rw * rh)
        for y in 0..<rh {
            let srcOff = (ry1 + y) * w + rx1
            let dstOff = y * rw
            for x in 0..<rw {
                let c = pixels[srcOff + x]
                roi[dstOff + x] = 0.299 * Float((c >> 16) & 0xFF) + 0.587 * Float((c >> 8) & 0xFF) + 0.114 * Float(c & 0xFF)
            }
        }

        let sy1 = max(0, top0 - ry1), sy2 = min(rh, top0 + size0 - ry1)
        let sx1 = max(0, left0 - rx1), sx2 = min(rw, left0 + size0 - rx1)

        var profX = [Float](repeating: 0, count: rw)
        if sy2 > sy1 {
            for x in 0..<(rw - 1) {
                var sum: Float = 0
                for y in sy1..<sy2 {
                    let dl = abs(roi[y * rw + x + 1] - roi[y * rw + x])
                    let pOff = (ry1 + y) * w + rx1 + x
                    let c1 = pixels[pOff]
                    let c2 = pixels[pOff + 1]
                    let r1 = Float((c1 >> 16) & 0xFF), g1 = Float((c1 >> 8) & 0xFF), b1 = Float(c1 & 0xFF)
                    let r2 = Float((c2 >> 16) & 0xFF), g2 = Float((c2 >> 8) & 0xFF), b2 = Float(c2 & 0xFF)
                    let dc = max(abs(r2 - r1), max(abs(g2 - g1), abs(b2 - b1)))
                    sum += min(40.0, max(dl, 0.65 * dc))
                }
                profX[x] = sum / Float(sy2 - sy1)
            }
        }

        var profY = [Float](repeating: 0, count: rh)
        if sx2 > sx1 {
            for y in 0..<(rh - 1) {
                var sum: Float = 0
                let row1Off = (ry1 + y) * w + rx1
                let row2Off = (ry1 + y + 1) * w + rx1
                for x in sx1..<sx2 {
                    let dl = abs(roi[(y + 1) * rw + x] - roi[y * rw + x])
                    let c1 = pixels[row1Off + x]
                    let c2 = pixels[row2Off + x]
                    let r1 = Float((c1 >> 16) & 0xFF), g1 = Float((c1 >> 8) & 0xFF), b1 = Float(c1 & 0xFF)
                    let r2 = Float((c2 >> 16) & 0xFF), g2 = Float((c2 >> 8) & 0xFF), b2 = Float(c2 & 0xFF)
                    let dc = max(abs(r2 - r1), max(abs(g2 - g1), abs(b2 - b1)))
                    sum += min(40.0, max(dl, 0.65 * dc))
                }
                profY[y] = sum / Float(sx2 - sx1)
            }
        }

        let snapX = snap1D(prof: profX, approxStart: left0 - rx1, approxSize: size0, maxLen: rw, invScale: invScale)
        let snapY = snap1D(prof: profY, approxStart: top0 - ry1, approxSize: size0, maxLen: rh, invScale: invScale)

        let finalSize = max(160, Int((0.5 * (snapX.1 + snapY.1)).rounded()))
        let finalLeft = max(0, min(max(0, w - finalSize), Int((Float(rx1) + snapX.0).rounded())))
        let finalTop = max(0, min(max(0, h - finalSize), Int((Float(ry1) + snapY.0).rounded())))
        let clampedSize = min(finalSize, min(w - finalLeft, h - finalTop))
        return (finalLeft, finalTop, clampedSize)
    }

    private static func snap1D(prof: [Float], approxStart: Int, approxSize: Int, maxLen: Int, invScale: Float) -> (Float, Float) {
        var smooth = [Float](repeating: 0, count: prof.count)
        for i in 0..<prof.count {
            let prev = i > 0 ? prof[i - 1] : prof[i]
            let next = i + 1 < prof.count ? prof[i + 1] : prof[i]
            smooth[i] = 0.25 * prev + 0.5 * prof[i] + 0.25 * next
        }
        let cell0 = Float(approxSize) / 8.0
        let radPos = max(10, Int((invScale * 3.0).rounded()))
        let radCell = max(Float(2.0), invScale * 0.65)
        let startMin = max(0, approxStart - radPos)
        let startMax = min(max(0, maxLen - 80), approxStart + radPos)
        let cellMin = max(Float(16.0), cell0 - radCell)
        let cellMax = min(Float(maxLen) / 8.0, cell0 + radCell)

        var bestScore: Float = -1
        var bestStart = Float(approxStart)
        var bestSize = Float(approxSize)

        var cellSize = cellMin
        while cellSize <= cellMax + 0.01 {
            if startMin <= startMax {
                for s in startMin...startMax {
                    if Float(s) + 8.0 * cellSize > Float(maxLen) + 2.0 { break }
                    let firstLine = Int((Float(s) + cellSize).rounded())
                    let lastLine = Int((Float(s) + 7.0 * cellSize).rounded())
                    if firstLine < 1 || lastLine >= smooth.count - 1 { continue }
                    var peakSum: Float = 0
                    for k in 1...7 {
                        let idx = Int((Float(s) + Float(k) * cellSize).rounded())
                        peakSum += smooth[idx]
                    }
                    let idx0 = max(0, min(smooth.count - 1, s))
                    let idx8 = max(0, min(smooth.count - 1, Int((Float(s) + 8.0 * cellSize).rounded())))
                    let avg = (peakSum + 0.35 * (smooth[idx0] + smooth[idx8])) / 7.7
                    if avg > bestScore {
                        bestScore = avg
                        bestStart = Float(s)
                        bestSize = cellSize * 8.0
                    }
                }
            }
            cellSize += 0.25
        }
        return (bestStart, bestSize)
    }

    static func resizeBox(_ src: [UInt32], sw: Int, sh: Int, dw: Int, dh: Int) -> [UInt32] {
        var dst = [UInt32](repeating: 0, count: dw * dh)
        let xRatio = Float(sw) / Float(dw)
        let yRatio = Float(sh) / Float(dh)
        for y in 0..<dh {
            let sy = min(sh - 1, Int(Float(y) * yRatio))
            let sOff = sy * sw
            let dOff = y * dw
            for x in 0..<dw {
                let sx = min(sw - 1, Int(Float(x) * xRatio))
                dst[dOff + x] = src[sOff + sx]
            }
        }
        return dst
    }

    private static func rectSum(_ intImg: [Float], _ stride: Int, _ x1: Int, _ y1: Int, _ x2: Int, _ y2: Int) -> Float {
        return intImg[y2 * stride + x2] - intImg[y1 * stride + x2] - intImg[y2 * stride + x1] + intImg[y1 * stride + x1]
    }

    private static func median32(_ arr: [Float]) -> Float {
        let s = arr.sorted()
        return 0.5 * (s[15] + s[16])
    }

    private static func medianOf(_ vals: [Float]) -> Float {
        guard !vals.isEmpty else { return 0 }
        let s = vals.sorted()
        let mid = s.count / 2
        return s.count % 2 == 0 ? 0.5 * (s[mid - 1] + s[mid]) : s[mid]
    }
}
