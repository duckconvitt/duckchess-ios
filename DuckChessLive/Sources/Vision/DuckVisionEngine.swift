import Foundation

/// Multi-theme 8x8 piece & opening vision engine (iOS v2.3 parity with Android v2.3):
/// - 384x384 canonical board, 36x36 2-channel signed local-contrast signatures + 0.012 wood-grain deadzone
/// - +/-3px two-stage shift search + 2D-dilated maskedShiftSearchMse for arrow-covered squares
/// - CIE LAB foreground-filtered interior scanline two-army clustering + red check-glow chroma down-weighting
/// - Centered legal-move dot rejection + calibrated White/Black lightness priors for sparse <6-piece endgames
/// - Combined LAB + prototype Pawn/back-rank orientation inference (`recognizeBestOrientation`)
/// - 0..5 ply opening inference & orientation auto-detection (relaxed Wood/Blue confidence gate)
/// - Pre-seeded Multi-Theme Bank (CHECKMATE!, CBurnett/Lichess, Chess.com Neo) + 12-Theme user bank
/// - Upper/mid-side background sampling + Lichess olive-green opposite-parity implied-overlay & blue-drop highlights
/// - Coral-Red + Pink/Magenta/Indigo premove filter (preserving cyan highlights on Blue boards)
/// - Cross-army (2,0)/(0,2) King flip + King non-adjacency (Chebyshev >= 2) + legal piece-count repair
final class DuckVisionEngine {
    static let boardSize = 384
    static let sigSize = 36
    static let sigArea = sigSize * sigSize
    static let shiftPad = 3
    static let innerSig = sigSize - 2 * shiftPad // 30
    static let innerDim = 2 * innerSig * innerSig // 1800
    static let maxThemeBank = 12
    private static let woodGrainDeadzone: Float = 0.012
    private static let gaussKernel: [Float] = [0.0545, 0.2442, 0.4026, 0.2442, 0.0545]

    struct OpeningDetection {
        let fen: String
        let boardFen: String
        let orientation: String
        let movesUci: [String]
        let confidence: Float
    }

    struct RecognitionOutput {
        let boardFen: String
        let labels: [Character]
        let confidence: Float
        let whiteBitboard: UInt64
        let blackBitboard: UInt64
        let occupiedBitboard: UInt64
        let highlightedPair: (Int, Int)?
        let singleHighlightSquare: Int?
    }

    private struct ThemeProfile {
        var prototypes: [Character: [[Float]]]
        var orientation: String
        var meanVec: [Float]
        var whiteL: Float = .nan
        var blackL: Float = .nan
    }

    private struct ColorFeatures {
        let occScores: [Float]
        let fillLabs: [Float]
    }

    private let themeBankUrl: URL?
    private var activePrototypes: [Character: [[Float]]] = [:]
    private var themeBank: [ThemeProfile] = []
    private lazy var builtInThemes: [ThemeProfile] = loadBuiltInThemeProfiles()
    private lazy var universalPriors: [Character: [[Float]]] = UniversalPiecePriors.buildBaselinePrototypes()

    private var calibratedWhiteL: Float = .nan
    private var calibratedBlackL: Float = .nan

    var orientation: String = "white"

    var isCalibrated: Bool { !activePrototypes.isEmpty }
    var learnedThemeCount: Int { themeBank.count }

    init(themeBankUrl: URL? = nil) {
        self.themeBankUrl = themeBankUrl
        loadThemeBank()
    }

    func clearThemeBank() {
        themeBank.removeAll()
        activePrototypes.removeAll()
        calibratedWhiteL = .nan
        calibratedBlackL = .nan
        if let url = themeBankUrl {
            try? FileManager.default.removeItem(at: url)
        }
    }

    func cropAndCanonicalize(pixels: [UInt32], w: Int, h: Int, left: Int, top: Int, size: Int) -> [UInt32] {
        let l = max(0, min(max(0, w - 1), left))
        let t = max(0, min(max(0, h - 1), top))
        let s = max(1, min(size, min(w - l, h - t)))
        var cropped = [UInt32](repeating: 0, count: s * s)
        for y in 0..<s {
            let srcOff = (t + y) * w + l
            let dstOff = y * s
            for x in 0..<s {
                cropped[dstOff + x] = pixels[srcOff + x]
            }
        }
        return BoardDetector.resizeBox(cropped, sw: s, sh: s, dw: DuckVisionEngine.boardSize, dh: DuckVisionEngine.boardSize)
    }

    @discardableResult
    func calibrate(canonicalPixels: [UInt32], boardFen: String, ori: String, arrowMask: [Bool]? = nil) -> Bool {
        guard let pos = ChessPosition.fromFen("\(boardFen) w - - 0 1") else { return false }
        orientation = ori == "black" ? "black" : "white"
        let sigs = extractAllSignatures(canonicalPixels, arrowMask: arrowMask)
        var protos: [Character: [[Float]]] = [:]

        // Prefer interior files (col 1..6) first so rank/file edge coordinates never pollute piece prototypes
        let orderedVis = (0..<64).sorted { a, b in
            let penA = ((a % 8 == 0 || a % 8 == 7) ? 2 : 0) + ((a / 8 == 0 || a / 8 == 7) ? 1 : 0)
            let penB = ((b % 8 == 0 || b % 8 == 7) ? 2 : 0) + ((b / 8 == 0 || b / 8 == 7) ? 1 : 0)
            return penA < penB
        }

        for visIdx in orderedVis {
            let sq = ChessPosition.visualIndexToSquare(visIdx, orientation: orientation)
            let label = pos.pieceAt(sq)
            var list = protos[label] ?? []
            if list.count < 4 {
                list.append(sigs[visIdx])
                protos[label] = list
            }
        }
        guard protos["."] != nil, protos.count >= 4 else { return false }

        // Record calibrated White & Black lightness priors for sparse <6-piece endgame stability
        let features = extractBoardColorFeatures(canonical: canonicalPixels, sigs: sigs, arrowMask: arrowMask)
        var wLs: [Float] = []
        var bLs: [Float] = []
        wLs.reserveCapacity(16)
        bLs.reserveCapacity(16)
        for visIdx in 0..<64 {
            let sq = ChessPosition.visualIndexToSquare(visIdx, orientation: orientation)
            let piece = pos.pieceAt(sq)
            if piece == "." { continue }
            let lVal = features.fillLabs[visIdx * 3]
            if piece.isUppercase {
                wLs.append(lVal)
            } else {
                bLs.append(lVal)
            }
        }
        var wPrior: Float = .nan
        var bPrior: Float = .nan
        if !wLs.isEmpty && !bLs.isEmpty {
            let medW = medianOf(wLs)
            let medB = medianOf(bLs)
            if medW - medB >= 24.0 {
                wPrior = medW
                bPrior = medB
            }
        }

        calibratedWhiteL = wPrior
        calibratedBlackL = bPrior
        activePrototypes = protos
        upsertThemeBank(protos: protos, ori: orientation, whiteL: wPrior, blackL: bPrior)
        saveThemeBank()
        return true
    }

    /// Auto-select the closest matching learned or built-in theme for this board frame.
    /// Runs mid-game orientation auto-detection when `keepOrientation` is false,
    /// and never overwrites `orientation` with built-in theme defaults ("white") when `inferredOri` is nil.
    @discardableResult
    func selectBestTheme(canonicalPixels: [UInt32], arrowMask: [Bool]? = nil, keepOrientation: Bool = false) -> Bool {
        let sigs = extractAllSignatures(canonicalPixels, arrowMask: arrowMask)

        func findClosest(_ candidates: [ThemeProfile]) -> (ThemeProfile?, Float) {
            var bestProf: ThemeProfile? = nil
            var bestMeanDist: Float = .greatestFiniteMagnitude
            for profile in candidates {
                var sum: Float = 0
                for visIdx in 0..<64 {
                    var minD: Float = .greatestFiniteMagnitude
                    for list in profile.prototypes.values {
                        for p in list {
                            let d = zeroShiftMse(sigs[visIdx], p)
                            if d < minD { minD = d }
                        }
                    }
                    sum += minD
                }
                let mean = sum / 64.0
                if mean < bestMeanDist {
                    bestMeanDist = mean
                    bestProf = profile
                }
            }
            return (bestProf, bestMeanDist)
        }

        let (bestUser, userDist) = findClosest(themeBank)
        if let chosen = bestUser, userDist < 0.048 {
            activePrototypes = chosen.prototypes
            calibratedWhiteL = chosen.whiteL
            calibratedBlackL = chosen.blackL
            if !keepOrientation {
                let inferredOri = inferMidGameOrientation(canonicalPixels: canonicalPixels, sigs: sigs, arrowMask: arrowMask)
                orientation = inferredOri ?? chosen.orientation
            }
            return true
        }

        let (bestBuiltIn, builtInDist) = findClosest(builtInThemes)
        if let chosen = bestBuiltIn, builtInDist < 0.056 {
            activePrototypes = chosen.prototypes
            calibratedWhiteL = .nan
            calibratedBlackL = .nan
            if !keepOrientation {
                if let inferredOri = inferMidGameOrientation(canonicalPixels: canonicalPixels, sigs: sigs, arrowMask: arrowMask) {
                    orientation = inferredOri
                }
            }
            return true
        }

        if !keepOrientation, let inferredOri = inferMidGameOrientation(canonicalPixels: canonicalPixels, sigs: sigs, arrowMask: arrowMask) {
            orientation = inferredOri
        }
        return false
    }

    /// Selects theme (if uncalibrated), evaluates `"white"` vs `"black"` orientation evidence
    /// (combining `inferMidGameOrientation`, prototype-classified Pawn & back-rank piece distribution,
    /// and `preferredOrientation` tie-break), sets `self.orientation`, and returns full board recognition.
    func recognizeBestOrientation(
        canonicalPixels: [UInt32],
        arrowMask: [Bool]? = nil,
        preferredOrientation: String? = nil
    ) -> RecognitionOutput {
        if !isCalibrated {
            selectBestTheme(canonicalPixels: canonicalPixels, arrowMask: arrowMask, keepOrientation: true)
        }
        let sigs = extractAllSignatures(canonicalPixels, arrowMask: arrowMask)
        let features = extractBoardColorFeatures(canonical: canonicalPixels, sigs: sigs, arrowMask: arrowMask)

        let normPref: String?
        if preferredOrientation == "white" {
            normPref = "white"
        } else if preferredOrientation == "black" {
            normPref = "black"
        } else {
            normPref = nil
        }

        let directMidOri = inferMidGameOrientationFromFeatures(sigs: sigs, features: features)
        let evidenceScore = evaluateOrientationEvidence(sigs: sigs, features: features)

        let resolvedOri: String
        if let pref = normPref {
            if abs(evidenceScore) < 2.25 {
                resolvedOri = pref
            } else if evidenceScore > 0 {
                resolvedOri = "white"
            } else {
                resolvedOri = "black"
            }
        } else if let direct = directMidOri {
            resolvedOri = direct
        } else if evidenceScore >= 1.0 {
            resolvedOri = "white"
        } else if evidenceScore <= -1.0 {
            resolvedOri = "black"
        } else {
            resolvedOri = orientation
        }

        orientation = resolvedOri
        return recognizeWithPrecomputed(canonicalPixels: canonicalPixels, sigs: sigs, features: features, arrowMask: arrowMask)
    }

    private func inferMidGameOrientation(canonicalPixels: [UInt32], sigs: [[Float]], arrowMask: [Bool]?) -> String? {
        let features = extractBoardColorFeatures(canonical: canonicalPixels, sigs: sigs, arrowMask: arrowMask)
        return inferMidGameOrientationFromFeatures(sigs: sigs, features: features)
    }

    private func inferMidGameOrientationFromFeatures(sigs: [[Float]], features: ColorFeatures) -> String? {
        let order = (0..<64).sorted { features.occScores[$0] > features.occScores[$1] }
        var bestK = 0
        var bestRatio: Float = 0
        for k in 6...32 {
            let occMin = features.occScores[order[k - 1]]
            let empMax = features.occScores[order[k]]
            if occMin < 0.10 || empMax > occMin * 0.56 { continue }
            let ratio = (occMin + 0.01) / (empMax + 0.01)
            if ratio > bestRatio {
                bestRatio = ratio
                bestK = k
            }
        }
        if bestK >= 6 && bestRatio >= 1.85 {
            let occVis = Array(order.prefix(bestK))
            let army = classifyTwoArmyColors(fillLabs: features.fillLabs, occupiedIndices: occVis)
            if army.count == bestK {
                var whiteBottomScore = 0
                for vi in occVis {
                    let row = vi / 8
                    let isW = army[vi]?.0 == "w"
                    if row <= 1 {
                        whiteBottomScore += isW ? -2 : 2
                    } else if row == 2 {
                        whiteBottomScore += isW ? -1 : 1
                    } else if row == 5 {
                        whiteBottomScore += isW ? 1 : -1
                    } else if row >= 6 {
                        whiteBottomScore += isW ? 2 : -2
                    }
                }
                if whiteBottomScore >= 3 { return "white" }
                if whiteBottomScore <= -3 { return "black" }
            }
        }

        // Fallback when |whiteBottomScore| < 3 or bestRatio < 1.85:
        // combine LAB army row balance with prototype-classified Pawn & back-rank King/Rook asymmetry
        let combined = evaluateOrientationEvidence(sigs: sigs, features: features)
        if combined >= 2.0 { return "white" }
        if combined <= -2.0 { return "black" }
        return nil
    }

    private func evaluateOrientationEvidence(sigs: [[Float]], features: ColorFeatures) -> Float {
        let order = (0..<64).sorted { features.occScores[$0] > features.occScores[$1] }
        var bestK = 0
        var bestRatio: Float = 0
        for k in 2...32 {
            let occMin = features.occScores[order[k - 1]]
            let empMax = features.occScores[order[k]]
            if occMin < 0.10 || empMax > occMin * 0.56 { continue }
            let ratio = (occMin + 0.01) / (empMax + 0.01)
            if ratio > bestRatio {
                bestRatio = ratio
                bestK = k
            }
        }
        if bestK < 2 || bestRatio < 1.85 {
            bestK = 0
            bestRatio = 0
            for k in 2...32 {
                let occMin = features.occScores[order[k - 1]]
                let empMax = features.occScores[order[k]]
                if occMin < 0.08 || empMax > occMin * 0.72 { continue }
                let ratio = (occMin + 0.01) / (empMax + 0.01)
                if ratio > bestRatio {
                    bestRatio = ratio
                    bestK = k
                }
            }
        }

        let occVis: [Int]
        if bestK >= 2 && bestRatio >= 1.38 {
            occVis = Array(order.prefix(bestK))
        } else {
            let active = order.prefix(32).filter { features.occScores[$0] >= 0.11 }
            if active.count < 2 { return 0 }
            occVis = active
        }

        let army = classifyTwoArmyColors(fillLabs: features.fillLabs, occupiedIndices: occVis)
        let hasArmy = (army.count == occVis.count)
        var labRowScore: Float = 0
        if hasArmy {
            for vi in occVis {
                let row = vi / 8
                let isW = army[vi]?.0 == "w"
                if row <= 1 {
                    labRowScore += isW ? Float(-2.0) : Float(2.0)
                } else if row == 2 {
                    labRowScore += isW ? Float(-1.0) : Float(1.0)
                } else if row == 5 {
                    labRowScore += isW ? Float(1.0) : Float(-1.0)
                } else if row >= 6 {
                    labRowScore += isW ? Float(2.0) : Float(-2.0)
                }
            }
        }

        let protos = resolvePrototypesForSigs(sigs) ?? universalPriors
        let allClasses = Array(protos.keys)
        let whiteClasses = allClasses.filter { $0 != "." && $0.isUppercase }
        let blackClasses = allClasses.filter { $0 != "." && $0.isLowercase }

        var detectedChars = [Character](repeating: ".", count: 64)
        var totalPawns = 0
        for vi in occVis {
            let pool: [Character]
            if hasArmy {
                pool = (army[vi]?.0 == "w") ? whiteClasses : blackClasses
            } else {
                pool = allClasses
            }
            if pool.isEmpty { continue }
            var bestCh: Character = "."
            var bestD: Float = .greatestFiniteMagnitude
            for c in pool {
                guard let plist = protos[c] else { continue }
                for p in plist {
                    let d = shiftSearchMse(sigs[vi], p)
                    if d < bestD {
                        bestD = d
                        bestCh = c
                    }
                }
            }
            detectedChars[vi] = bestCh
            if bestCh == "P" || bestCh == "p" { totalPawns += 1 }
        }

        let pawnWeight: Float = totalPawns <= 1 ? 0.35 : 1.0
        var pawnScore: Float = 0
        var backRankScore: Float = 0

        for vi in occVis {
            let ch = detectedChars[vi]
            if ch == "." { continue }
            let row = vi / 8
            switch ch {
            case "P":
                switch row {
                case 6: pawnScore += 2.2 * pawnWeight
                case 4, 5: pawnScore += 1.15 * pawnWeight
                case 1: pawnScore -= 2.2 * pawnWeight
                case 2, 3: pawnScore -= 1.15 * pawnWeight
                default: break
                }
            case "p":
                switch row {
                case 1: pawnScore += 2.2 * pawnWeight
                case 2, 3: pawnScore += 1.15 * pawnWeight
                case 6: pawnScore -= 2.2 * pawnWeight
                case 4, 5: pawnScore -= 1.15 * pawnWeight
                default: break
                }
            case "K", "R":
                if row == 7 { backRankScore += 2.0 }
                else if row == 0 { backRankScore -= 2.0 }
            case "k", "r":
                if row == 0 { backRankScore += 2.0 }
                else if row == 7 { backRankScore -= 2.0 }
            case "Q", "B", "N":
                if row == 7 { backRankScore += 0.9 }
                else if row == 0 { backRankScore -= 0.9 }
            case "q", "b", "n":
                if row == 0 { backRankScore += 0.9 }
                else if row == 7 { backRankScore -= 0.9 }
            default:
                break
            }
        }

        return labRowScore * 0.65 + pawnScore + backRankScore
    }

    private func resolvePrototypesForSigs(_ sigs: [[Float]]) -> [Character: [[Float]]]? {
        if !activePrototypes.isEmpty { return activePrototypes }
        if !builtInThemes.isEmpty {
            var bestProf: ThemeProfile? = nil
            var bestMean: Float = .greatestFiniteMagnitude
            for profile in builtInThemes {
                var sum: Float = 0
                for visIdx in 0..<64 {
                    var minD: Float = .greatestFiniteMagnitude
                    for list in profile.prototypes.values {
                        for p in list {
                            let d = zeroShiftMse(sigs[visIdx], p)
                            if d < minD { minD = d }
                        }
                    }
                    sum += minD
                }
                let mean = sum / 64.0
                if mean < bestMean {
                    bestMean = mean
                    bestProf = profile
                }
            }
            if let bp = bestProf, bestMean < 0.056 {
                return bp.prototypes
            }
        }
        return nil
    }

    func inferOpeningPosition(canonicalPixels: [UInt32], maxPlies: Int = 5, arrowMask: [Bool]? = nil) -> OpeningDetection? {
        let sigs = extractAllSignatures(canonicalPixels, arrowMask: arrowMask)
        let features = extractBoardColorFeatures(canonical: canonicalPixels, sigs: sigs, arrowMask: arrowMask)

        // 1. Exact 0-ply starting position check
        let energies = (0..<64).map { edgeEnergy(sigs[$0]) }
        if isStandardStartEnergies(energies) {
            let outer = Array(0..<16) + Array(48..<64)
            let army = classifyTwoArmyColors(fillLabs: features.fillLabs, occupiedIndices: outer)
            if army.count == 32 {
                var topW = 0, botW = 0
                var confSum: Float = 0
                for i in 0..<16 {
                    if army[i]?.0 == "w" { topW += 1 }
                    confSum += army[i]?.1 ?? 0
                }
                for i in 48..<64 {
                    if army[i]?.0 == "w" { botW += 1 }
                    confSum += army[i]?.1 ?? 0
                }
                let topB = 16 - topW
                let botB = 16 - botW
                let meanConf = confSum / 32.0
                if botW >= 14 && topB >= 14 {
                    return OpeningDetection(fen: ChessPosition.startingFen, boardFen: ChessPosition.startingBoardFen, orientation: "white", movesUci: [], confidence: meanConf)
                }
                if botB >= 14 && topW >= 14 {
                    return OpeningDetection(fen: ChessPosition.startingFen, boardFen: ChessPosition.startingBoardFen, orientation: "black", movesUci: [], confidence: meanConf)
                }
            }
        }

        if maxPlies < 1 { return nil }

        // 2. Early opening 1..maxPlies check (28..32 pieces)
        let order = (0..<64).sorted { features.occScores[$0] > features.occScores[$1] }
        var bestK = 0
        var bestRatio: Float = 0
        for k in 28...32 {
            let occMin = features.occScores[order[k - 1]]
            let empMax = features.occScores[order[k]]
            if occMin < 0.12 || empMax > occMin * 0.52 { continue }
            let ratio = (occMin + 0.01) / (empMax + 0.01)
            if ratio > bestRatio {
                bestRatio = ratio
                bestK = k
            }
        }
        guard bestK >= 28 && bestRatio >= 2.0 else { return nil }

        let occVis = Array(order.prefix(bestK))
        let armyMap = classifyTwoArmyColors(fillLabs: features.fillLabs, occupiedIndices: occVis)
        guard armyMap.count == bestK else { return nil }

        var confAcc: Float = 0
        var minConf: Float = .greatestFiniteMagnitude
        for entry in armyMap.values {
            confAcc += entry.1
            if entry.1 < minConf { minConf = entry.1 }
        }
        let meanConf = confAcc / Float(bestK)
        guard meanConf >= 0.38 && minConf >= 0.24 else { return nil }

        let wVis = armyMap.filter { $0.value.0 == "w" }.map { $0.key }
        let bVis = armyMap.filter { $0.value.0 == "b" }.map { $0.key }
        guard (14...16).contains(wVis.count) && (14...16).contains(bVis.count) else { return nil }

        let topW = wVis.filter { $0 < 16 }.count
        let topB = bVis.filter { $0 < 16 }.count
        let botW = wVis.filter { $0 >= 48 }.count
        let botB = bVis.filter { $0 >= 48 }.count

        let inferredOri: String
        if botW >= 12 && topB >= 12 && topW == 0 && botB == 0 {
            inferredOri = "white"
        } else if botB >= 12 && topW >= 12 && topB == 0 && botW == 0 {
            inferredOri = "black"
        } else {
            return nil
        }

        var obsWhite: UInt64 = 0
        for vi in wVis { obsWhite |= UInt64(1) << UInt64(ChessPosition.visualIndexToSquare(vi, orientation: inferredOri)) }
        var obsBlack: UInt64 = 0
        for vi in bVis { obsBlack |= UInt64(1) << UInt64(ChessPosition.visualIndexToSquare(vi, orientation: inferredOri)) }

        let hlVis = inferHighlightedVisualPair(canonicalPixels: canonicalPixels, arrowMask: arrowMask)
        let hlSet: Set<Int> = hlVis != nil ? [
            ChessPosition.visualIndexToSquare(hlVis!.0, orientation: inferredOri),
            ChessPosition.visualIndexToSquare(hlVis!.1, orientation: inferredOri)
        ] : []

        struct Node {
            let pos: ChessPosition
            let moves: [ChessPosition.Move]
        }

        var frontier = [Node(pos: ChessPosition.start(), moves: [])]
        for depth in 1...maxPlies {
            let rem = maxPlies - depth
            var nextFrontier: [Node] = []
            var matches: [Node] = []
            for parent in frontier {
                for mv in parent.pos.legalMoves() {
                    let cand = parent.pos.applyMove(mv)
                    let diffBits = (cand.whiteBitboard ^ obsWhite).nonzeroBitCount + (cand.blackBitboard ^ obsBlack).nonzeroBitCount
                    if diffBits == 0 {
                        matches.append(Node(pos: cand, moves: parent.moves + [mv]))
                    } else if rem > 0 && diffBits <= 3 * rem && nextFrontier.count < 3000 {
                        nextFrontier.append(Node(pos: cand, moves: parent.moves + [mv]))
                    }
                }
            }
            if !matches.isEmpty {
                if !hlSet.isEmpty {
                    let hlMatches = matches.filter {
                        guard let lm = $0.moves.last else { return false }
                        return Set([lm.from, lm.to]) == hlSet
                    }
                    if !hlMatches.isEmpty {
                        matches = hlMatches
                    } else if depth < maxPlies {
                        frontier = nextFrontier
                        continue
                    }
                }
                var unique: [String: Node] = [:]
                var uniqueOrder: [String] = []
                for m in matches {
                    let k = m.pos.posKey()
                    if unique[k] == nil {
                        unique[k] = m
                        uniqueOrder.append(k)
                    }
                }
                if unique.count == 1, let firstKey = uniqueOrder.first, let chosen = unique[firstKey] {
                    if chosen.pos.occupiedBitboard.nonzeroBitCount >= 28 {
                        return OpeningDetection(
                            fen: chosen.pos.toFen(),
                            boardFen: chosen.pos.boardFen(),
                            orientation: inferredOri,
                            movesUci: chosen.moves.map { $0.uci() },
                            confidence: meanConf
                        )
                    }
                }
                return nil
            }
            frontier = nextFrontier
            if frontier.isEmpty { break }
        }
        return nil
    }

    func recognize(canonicalPixels: [UInt32], arrowMask: [Bool]? = nil) -> RecognitionOutput {
        let sigs = extractAllSignatures(canonicalPixels, arrowMask: arrowMask)
        let features = extractBoardColorFeatures(canonical: canonicalPixels, sigs: sigs, arrowMask: arrowMask)
        return recognizeWithPrecomputed(canonicalPixels: canonicalPixels, sigs: sigs, features: features, arrowMask: arrowMask)
    }

    private func recognizeWithPrecomputed(
        canonicalPixels: [UInt32],
        sigs: [[Float]],
        features: ColorFeatures,
        arrowMask: [Bool]?
    ) -> RecognitionOutput {
        let (whiteBb, blackBb, occBb) = computeBitboards(features)
        let protos = resolvePrototypesForSigs(sigs)

        var labels = [Character](repeating: ".", count: 64)
        var sqClassDists = [[Character: Float]](repeating: [:], count: 64)
        var confSum: Float = 0

        if let active = protos {
            let allClasses = Array(active.keys)
            let whiteClasses = allClasses.filter { $0 != "." && $0.isUppercase }
            let blackClasses = allClasses.filter { $0 != "." && $0.isLowercase }
            let step = DuckVisionEngine.boardSize / 8

            for visIdx in 0..<64 {
                let sq = ChessPosition.visualIndexToSquare(visIdx, orientation: orientation)
                let bit: UInt64 = UInt64(1) << UInt64(sq)
                let maskFrac: Float = arrowMask != nil ? squareMaskFraction(mask: arrowMask!, visIdx: visIdx, step: step) : 0
                let sqMask36: [Bool]? = (arrowMask != nil && maskFrac >= 0.08 && maskFrac <= 0.88)
                    ? buildSquareMask36(mask: arrowMask!, visIdx: visIdx, step: step)
                    : nil

                if occBb != 0 && maskFrac < 0.88 {
                    if (occBb & bit) == 0 {
                        labels[visIdx] = "."
                        confSum += 0.94
                        continue
                    }
                    let isW = (whiteBb & bit) != 0
                    let armyClasses = isW ? whiteClasses : blackClasses
                    if !armyClasses.isEmpty {
                        let sqSig = sigs[visIdx]
                        var bestChar = armyClasses[0]
                        var bestDist: Float = .greatestFiniteMagnitude
                        var secondDist: Float = .greatestFiniteMagnitude
                        for c in armyClasses {
                            var classMin: Float = .greatestFiniteMagnitude
                            for p in active[c] ?? [] {
                                let d = sqMask36 != nil ? maskedShiftSearchMse(sqSig, p, mask36: sqMask36!) : shiftSearchMse(sqSig, p)
                                if d < classMin { classMin = d }
                            }
                            sqClassDists[sq][c] = classMin
                            if classMin < bestDist {
                                secondDist = bestDist
                                bestDist = classMin
                                bestChar = c
                            } else if classMin < secondDist {
                                secondDist = classMin
                            }
                        }
                        labels[visIdx] = bestChar
                        let margin: Float = (secondDist > 1e-6 && secondDist < .greatestFiniteMagnitude) ? max(0, (secondDist - bestDist) / secondDist) : 1.0
                        let absConf = 1.0 / (1.0 + bestDist * 12.0)
                        confSum += max(0, min(1, 0.7 * margin + 0.3 * absConf))
                        continue
                    }
                }

                let sqSig = sigs[visIdx]
                var bestChar: Character = "."
                var bestDist: Float = .greatestFiniteMagnitude
                var secondDist: Float = .greatestFiniteMagnitude
                for c in allClasses {
                    var classMin: Float = .greatestFiniteMagnitude
                    for p in active[c] ?? [] {
                        let d = shiftSearchMse(sqSig, p)
                        if d < classMin { classMin = d }
                    }
                    if c != "." { sqClassDists[sq][c] = classMin }
                    if classMin < bestDist {
                        secondDist = bestDist
                        bestDist = classMin
                        bestChar = c
                    } else if classMin < secondDist {
                        secondDist = classMin
                    }
                }
                labels[visIdx] = bestChar
                let margin: Float = secondDist > 1e-6 ? max(0, (secondDist - bestDist) / secondDist) : 1.0
                let absConf = 1.0 / (1.0 + bestDist * 12.0)
                confSum += max(0, min(1, 0.7 * margin + 0.3 * absConf))
            }
        } else {
            for visIdx in 0..<64 {
                let sq = ChessPosition.visualIndexToSquare(visIdx, orientation: orientation)
                let bit: UInt64 = UInt64(1) << UInt64(sq)
                if (occBb & bit) == 0 {
                    labels[visIdx] = "."
                    confSum += 0.8
                    continue
                }
                let isW = (whiteBb & bit) != 0
                let sqSig = sigs[visIdx]
                let candidates = isW ? "PNBRQK" : "pnbrqk"
                var bestChar: Character = isW ? "P" : "p"
                var bestDist: Float = .greatestFiniteMagnitude
                for c in candidates {
                    var classMin: Float = .greatestFiniteMagnitude
                    for p in universalPriors[c] ?? [] {
                        let d = shiftSearchMse(sqSig, p)
                        if d < classMin { classMin = d }
                    }
                    sqClassDists[sq][c] = classMin
                    if classMin < bestDist {
                        bestDist = classMin
                        bestChar = c
                    }
                }
                labels[visIdx] = bestChar
                confSum += max(0, min(1, 1.0 / (1.0 + bestDist * 10.0)))
            }
        }

        let activeModel = protos ?? universalPriors
        let (repairedFen, finalWhiteBb, finalBlackBb) = repairToLegalChessBoard(
            sigs: sigs,
            protos: activeModel,
            sqClassDists: &sqClassDists,
            fillLabs: features.fillLabs,
            boardFen: labelsToBoardFen(labels),
            occBb: occBb,
            whiteBb: whiteBb,
            blackBb: blackBb
        )

        let (hlVisPair, hlVisSingle) = inferHighlightedVisualSquares(canonicalPixels: canonicalPixels, arrowMask: arrowMask)
        let hlSquares = hlVisPair.map {
            (
                ChessPosition.visualIndexToSquare($0.0, orientation: orientation),
                ChessPosition.visualIndexToSquare($0.1, orientation: orientation)
            )
        }
        let singleHlSquare = hlVisSingle.map {
            ChessPosition.visualIndexToSquare($0, orientation: orientation)
        }

        return RecognitionOutput(
            boardFen: repairedFen,
            labels: labels,
            confidence: confSum / 64.0,
            whiteBitboard: finalWhiteBb,
            blackBitboard: finalBlackBb,
            occupiedBitboard: finalWhiteBb | finalBlackBb,
            highlightedPair: hlSquares,
            singleHighlightSquare: singleHlSquare
        )
    }

    private func kingsChebyshevDist(_ sqA: Int, _ sqB: Int) -> Int {
        return max(abs((sqA / 8) - (sqB / 8)), abs((sqA % 8) - (sqB % 8)))
    }

    /// Ensures recognized mid-game/endgame boards satisfy fundamental legal chess constraints:
    /// 1) 0 pawns on Rank 1 or Rank 8
    /// 2) Cross-army King flip when raw King counts are (2, 0) or (0, 2)
    /// 3) Exact 1 White King 'K' and 1 Black King 'k' with non-adjacency (Chebyshev distance >= 2)
    /// 4) At most 8 White Pawns 'P' and 8 Black Pawns 'p'
    private func repairToLegalChessBoard(
        sigs: [[Float]],
        protos: [Character: [[Float]]],
        sqClassDists: inout [[Character: Float]],
        fillLabs: [Float],
        boardFen: String,
        occBb: UInt64,
        whiteBb: UInt64,
        blackBb: UInt64
    ) -> (String, UInt64, UInt64) {
        guard let pos = ChessPosition.fromFen("\(boardFen) w - - 0 1") else {
            return (boardFen, whiteBb, blackBb)
        }
        let initWk = pos.kingSquare(white: true)
        let initBk = pos.kingSquare(white: false)
        if pos.isPlausiblePieceCounts() && initWk >= 0 && initBk >= 0 && kingsChebyshevDist(initWk, initBk) >= 2 {
            return (boardFen, whiteBb, blackBb)
        }

        var repaired = pos.board
        var adjWhiteBb = whiteBb
        var adjBlackBb = blackBb

        func distFor(_ sq: Int, _ ch: Character) -> Float {
            if let cached = sqClassDists[sq][ch] { return cached }
            let list = protos[ch] ?? universalPriors[ch] ?? []
            if list.isEmpty { return 1.0 }
            let visIdx = ChessPosition.squareToVisualIndex(sq, orientation: orientation)
            var minD: Float = .greatestFiniteMagnitude
            for p in list {
                let d = shiftSearchMse(sigs[visIdx], p)
                if d < minD { minD = d }
            }
            sqClassDists[sq][ch] = minD
            return minD
        }

        func bestReplacement(_ sq: Int, _ candidates: String) -> Character {
            var bestC = candidates.first!
            var bestD: Float = .greatestFiniteMagnitude
            for c in candidates {
                let d = distFor(sq, c)
                if d < bestD {
                    bestD = d
                    bestC = c
                }
            }
            return bestC
        }

        func squareLightness(_ sq: Int) -> Float {
            let vis = ChessPosition.squareToVisualIndex(sq, orientation: orientation)
            return fillLabs[vis * 3]
        }

        // 1. Replace impossible pawns on Rank 1 or Rank 8
        for sq in 0..<64 {
            let rank = sq >> 3
            if rank != 0 && rank != 7 { continue }
            if repaired[sq] == "P" {
                repaired[sq] = bestReplacement(sq, "NBRQ")
            } else if repaired[sq] == "p" {
                repaired[sq] = bestReplacement(sq, "nbrq")
            }
        }

        // 2a. Cross-army King flip when raw King counts are (2, 0) or (0, 2)
        let rawWk = (0..<64).filter { repaired[$0] == "K" }
        let rawBk = (0..<64).filter { repaired[$0] == "k" }
        if rawWk.count == 2 && rawBk.isEmpty && kingsChebyshevDist(rawWk[0], rawWk[1]) >= 2 {
            let s0 = rawWk[0]
            let s1 = rawWk[1]
            let l0 = squareLightness(s0)
            let l1 = squareLightness(s1)
            let flipToBlack: Int
            if abs(l0 - l1) >= 2.0 {
                flipToBlack = (l0 <= l1) ? s0 : s1
            } else {
                let m0 = distFor(s0, "k") - distFor(s0, "K")
                let m1 = distFor(s1, "k") - distFor(s1, "K")
                flipToBlack = (m0 <= m1) ? s0 : s1
            }
            repaired[flipToBlack] = "k"
            if occBb != 0 {
                let bit = UInt64(1) << UInt64(flipToBlack)
                adjWhiteBb &= ~bit
                adjBlackBb |= bit
            }
        } else if rawBk.count == 2 && rawWk.isEmpty && kingsChebyshevDist(rawBk[0], rawBk[1]) >= 2 {
            let s0 = rawBk[0]
            let s1 = rawBk[1]
            let l0 = squareLightness(s0)
            let l1 = squareLightness(s1)
            let flipToWhite: Int
            if abs(l0 - l1) >= 2.0 {
                flipToWhite = (l0 >= l1) ? s0 : s1
            } else {
                let m0 = distFor(s0, "K") - distFor(s0, "k")
                let m1 = distFor(s1, "K") - distFor(s1, "k")
                flipToWhite = (m0 <= m1) ? s0 : s1
            }
            repaired[flipToWhite] = "K"
            if occBb != 0 {
                let bit = UInt64(1) << UInt64(flipToWhite)
                adjBlackBb &= ~bit
                adjWhiteBb |= bit
            }
        }

        // 2b. Enforce exact 1 White King 'K' and 1 Black King 'k' with King non-adjacency
        let specs: [(Character, Bool)] = [("K", true), ("k", false)]
        for (kingChar, isWhite) in specs {
            let armyBb = isWhite ? adjWhiteBb : adjBlackBb
            let otherKingChar: Character = isWhite ? "k" : "K"
            let nonKingAll = isWhite ? "QRBNP" : "qrbnp"
            let nonKingBack = isWhite ? "QRBN" : "qrbn"
            let kingSqs = (0..<64).filter { repaired[$0] == kingChar }
            let otherKingSq = (0..<64).first(where: { repaired[$0] == otherKingChar }) ?? -1

            if kingSqs.count > 1 {
                let nonAdj = otherKingSq >= 0 ? kingSqs.filter { kingsChebyshevDist($0, otherKingSq) >= 2 } : kingSqs
                let validPool = nonAdj.isEmpty ? kingSqs : nonAdj
                let keeper = validPool.min { sqA, sqB in
                    let altsA = ((sqA >> 3) == 0 || (sqA >> 3) == 7) ? nonKingBack : nonKingAll
                    let altsB = ((sqB >> 3) == 0 || (sqB >> 3) == 7) ? nonKingBack : nonKingAll
                    let bestA = altsA.map { distFor(sqA, $0) }.min() ?? 1.0
                    let bestB = altsB.map { distFor(sqB, $0) }.min() ?? 1.0
                    return (distFor(sqA, kingChar) - bestA) < (distFor(sqB, kingChar) - bestB)
                }
                for sq in kingSqs where sq != keeper {
                    let alts = ((sq >> 3) == 0 || (sq >> 3) == 7) ? nonKingBack : nonKingAll
                    repaired[sq] = bestReplacement(sq, alts)
                }
            } else if kingSqs.isEmpty {
                func findBestKingCandidate(requireSameArmy: Bool, requireNonAdjacent: Bool) -> Int {
                    var bestSq = -1
                    var bestScore: Float = .greatestFiniteMagnitude
                    for sq in 0..<64 {
                        let bit = UInt64(1) << UInt64(sq)
                        let existing = repaired[sq]
                        if existing == "K" || existing == "k" { continue }
                        if requireNonAdjacent && otherKingSq >= 0 && kingsChebyshevDist(sq, otherKingSq) < 2 { continue }
                        let occupied = occBb != 0 ? ((occBb & bit) != 0) : (existing != ".")
                        if !occupied { continue }
                        if requireSameArmy {
                            let belongs = armyBb != 0 ? ((armyBb & bit) != 0) : (existing != "." && existing.isUppercase == isWhite)
                            if !belongs { continue }
                        }
                        let alts = ((sq >> 3) == 0 || (sq >> 3) == 7) ? nonKingBack : nonKingAll
                        let altBest = alts.map { distFor(sq, $0) }.min() ?? 1.0
                        let score = distFor(sq, kingChar) - 0.55 * altBest
                        if score < bestScore {
                            bestScore = score
                            bestSq = sq
                        }
                    }
                    return bestSq
                }

                var bestSq = findBestKingCandidate(requireSameArmy: true, requireNonAdjacent: true)
                if bestSq < 0 {
                    bestSq = findBestKingCandidate(requireSameArmy: false, requireNonAdjacent: true)
                }
                if bestSq < 0 {
                    bestSq = findBestKingCandidate(requireSameArmy: true, requireNonAdjacent: false)
                }
                if bestSq >= 0 {
                    repaired[bestSq] = kingChar
                    if occBb != 0 {
                        let bit = UInt64(1) << UInt64(bestSq)
                        if isWhite {
                            adjWhiteBb |= bit
                            adjBlackBb &= ~bit
                        } else {
                            adjBlackBb |= bit
                            adjWhiteBb &= ~bit
                        }
                    }
                }
            }
        }

        // 2c. Final King non-adjacency repair if raw (1, 1) Kings were detected on adjacent squares
        let curWk = (0..<64).first(where: { repaired[$0] == "K" }) ?? -1
        let curBk = (0..<64).first(where: { repaired[$0] == "k" }) ?? -1
        if curWk >= 0 && curBk >= 0 && kingsChebyshevDist(curWk, curBk) < 2 {
            func altsFor(_ sq: Int, _ white: Bool) -> String {
                let r = sq >> 3
                if r == 0 || r == 7 {
                    return white ? "QRBN" : "qrbn"
                } else {
                    return white ? "QRBNP" : "qrbnp"
                }
            }

            func bestRelocateKing(_ kingCh: Character, _ white: Bool, _ fixedOtherKing: Int, _ excludeSq: Int) -> (Int, Float) {
                var bestSq = -1
                var bestCost: Float = .greatestFiniteMagnitude
                let armyBb = white ? adjWhiteBb : adjBlackBb
                for pass in 0...1 {
                    for sq in 0..<64 {
                        if sq == fixedOtherKing || sq == excludeSq { continue }
                        if kingsChebyshevDist(sq, fixedOtherKing) < 2 { continue }
                        let bit = UInt64(1) << UInt64(sq)
                        let existing = repaired[sq]
                        let occupied = occBb != 0 ? ((occBb & bit) != 0) : (existing != ".")
                        if !occupied { continue }
                        let sameArmy = armyBb != 0 ? ((armyBb & bit) != 0) : (existing != "." && existing.isUppercase == white)
                        if pass == 0 && !sameArmy { continue }
                        let alts = altsFor(sq, white)
                        let altBest = alts.map { distFor(sq, $0) }.min() ?? 1.0
                        let penalty: Float = sameArmy ? 0.0 : 0.04
                        let cost = distFor(sq, kingCh) - 0.55 * altBest + penalty
                        if cost < bestCost {
                            bestCost = cost
                            bestSq = sq
                        }
                    }
                    if bestSq >= 0 { break }
                }
                return (bestSq, bestCost)
            }

            let wDemoteCost = (altsFor(curWk, true).map { distFor(curWk, $0) }.min() ?? 1.0) - distFor(curWk, "K")
            let bDemoteCost = (altsFor(curBk, false).map { distFor(curBk, $0) }.min() ?? 1.0) - distFor(curBk, "k")
            let (newBk, newBkCost) = bestRelocateKing("k", false, curWk, curBk)
            let (newWk, newWkCost) = bestRelocateKing("K", true, curBk, curWk)

            let moveBlackTotal: Float = newBk >= 0 ? (bDemoteCost + newBkCost) : .greatestFiniteMagnitude
            let moveWhiteTotal: Float = newWk >= 0 ? (wDemoteCost + newWkCost) : .greatestFiniteMagnitude

            if newBk >= 0 && moveBlackTotal <= moveWhiteTotal {
                repaired[curBk] = bestReplacement(curBk, altsFor(curBk, false))
                repaired[newBk] = "k"
                if occBb != 0 {
                    let bit = UInt64(1) << UInt64(newBk)
                    adjBlackBb |= bit
                    adjWhiteBb &= ~bit
                }
            } else if newWk >= 0 {
                repaired[curWk] = bestReplacement(curWk, altsFor(curWk, true))
                repaired[newWk] = "K"
                if occBb != 0 {
                    let bit = UInt64(1) << UInt64(newWk)
                    adjWhiteBb |= bit
                    adjBlackBb &= ~bit
                }
            }
        }

        // 3. Cap Pawns at <= 8 per side
        let pawnSpecs: [(Character, String)] = [("P", "NBRQ"), ("p", "nbrq")]
        for (pChar, officers) in pawnSpecs {
            let pawnSqs = (0..<64).filter { repaired[$0] == pChar }
            if pawnSqs.count > 8 {
                let worstFirst = pawnSqs.sorted { sqA, sqB in
                    let offA = officers.map { distFor(sqA, $0) }.min() ?? 1.0
                    let offB = officers.map { distFor(sqB, $0) }.min() ?? 1.0
                    return (distFor(sqA, pChar) - offA) > (distFor(sqB, pChar) - offB)
                }
                for sq in worstFirst.prefix(pawnSqs.count - 8) {
                    repaired[sq] = bestReplacement(sq, officers)
                }
            }
        }

        let finalFen = ChessPosition.fromFen("\(boardArrayToFen(repaired)) w - - 0 1")?.boardFen() ?? boardFen
        return (finalFen, adjWhiteBb, adjBlackBb)
    }

    func inferHighlightedVisualPair(canonicalPixels: [UInt32], arrowMask: [Bool]? = nil) -> (Int, Int)? {
        return inferHighlightedVisualSquares(canonicalPixels: canonicalPixels, arrowMask: arrowMask).0
    }

    private func inferHighlightedVisualSquares(canonicalPixels: [UInt32], arrowMask: [Bool]? = nil) -> ((Int, Int)?, Int?) {
        let step = DuckVisionEngine.boardSize / 8
        var colors = [[Float]](repeating: [0, 0, 0], count: 64)
        var borderUnmasked = [Bool](repeating: false, count: 64)
        var scratchB = [Float](repeating: 0, count: 320)
        var scratchG = [Float](repeating: 0, count: 320)
        var scratchR = [Float](repeating: 0, count: 320)

        for idx in 0..<64 {
            let r = idx / 8
            let c = idx % 8
            let unmaskedCount = sampleSquareBackgroundBgr(
                canonical: canonicalPixels,
                y0: r * step,
                x0: c * step,
                step: step,
                arrowMask: arrowMask,
                allowMaskedFallback: false,
                outBgr: &colors[idx],
                bufB: &scratchB,
                bufG: &scratchG,
                bufR: &scratchR
            )
            borderUnmasked[idx] = unmaskedCount >= 6
        }

        var deltas = [[Float]](repeating: [0, 0, 0], count: 64)
        var distances = [Float](repeating: 0, count: 64)
        var medB: [Float] = [0, 0]
        var medG: [Float] = [0, 0]
        var medR: [Float] = [0, 0]

        for parity in 0...1 {
            let unmaskedIndices = (0..<64).filter { ((($0 / 8) + ($0 % 8)) & 1) == parity && borderUnmasked[$0] }
            if unmaskedIndices.isEmpty { return (nil, nil) }
            let mb = medianOf(unmaskedIndices.map { colors[$0][0] })
            let mg = medianOf(unmaskedIndices.map { colors[$0][1] })
            let mr = medianOf(unmaskedIndices.map { colors[$0][2] })
            medB[parity] = mb
            medG[parity] = mg
            medR[parity] = mr

            for idx in 0..<64 {
                if (((idx / 8) + (idx % 8)) & 1) != parity { continue }
                if !borderUnmasked[idx] {
                    deltas[idx] = [0, 0, 0]
                    distances[idx] = 0
                } else {
                    let db = colors[idx][0] - mb
                    let dg = colors[idx][1] - mg
                    let dr = colors[idx][2] - mr
                    deltas[idx] = [db, dg, dr]
                    distances[idx] = sqrt(db * db + dg * dg + dr * dr)
                }
            }
        }

        let bgSep = sqrt(
            (medB[0] - medB[1]) * (medB[0] - medB[1]) +
            (medG[0] - medG[1]) * (medG[0] - medG[1]) +
            (medR[0] - medR[1]) * (medR[0] - medR[1])
        )

        let ranked = (0..<64).sorted { distances[$0] > distances[$1] }
        let first = ranked[0], second = ranked[1], third = ranked[2], fourth = ranked[3]

        func isPremoveOrCheckTint(_ idx: Int) -> Bool {
            if !borderUnmasked[idx] { return false }
            let b = colors[idx][0], g = colors[idx][1], r = colors[idx][2]
            let db = deltas[idx][0], dg = deltas[idx][1], dr = deltas[idx][2]

            // 1. Coral-red premove / check glow (Chess.com & Lichess red)
            let redShift = dr - max(db, dg)
            let redAbs = r - max(b, g)
            if redShift >= 28.0 && redAbs >= 34.0 { return true }

            // 2. Pink / magenta premove (both R and B exceed G; never matches cyan where G >> R)
            if (r - g) >= 24.0 && (b - g) >= 20.0 && ((dr - dg) + (db - dg)) >= 20.0 { return true }

            // 3. Deep dark-indigo / violet premove (R and G both darken sharply, unlike cyan on Blue boards)
            return (db - dg) >= 26.0 && (b - g) >= 22.0 && dg <= -24.0 && dr <= -24.0
        }

        func areCompatibleHighlightPair(_ a: Int, _ b: Int, minCos: Float = 0.84, minMagRatio: Float = 0.52) -> Bool {
            let distA = distances[a]
            let distB = distances[b]
            if distA < 16.0 || distB < 16.0 { return false }
            let magRatio = min(distA, distB) / max(1e-6, max(distA, distB))
            let cosAb = cosineSim(deltas[a], distA, deltas[b], distB)
            if cosAb >= minCos && magRatio >= minMagRatio { return true }

            // Consistent yellow-green / olive-green blue-drop on both squares (ΔB < -18 && ΔG - ΔB > 18)
            let ygA = deltas[a][0] < -18.0 && (deltas[a][1] - deltas[a][0]) > 18.0
            let ygB = deltas[b][0] < -18.0 && (deltas[b][1] - deltas[b][0]) > 18.0
            if ygA && ygB && magRatio >= 0.34 { return true }

            // Opposite-parity implied-overlay check: C_implied = (C_obs - (1 - 0.42) * C_med) / 0.42
            let parA = ((a / 8) + (a % 8)) & 1
            let parB = ((b / 8) + (b % 8)) & 1
            if parA != parB && magRatio >= 0.32 {
                let alpha: Float = 0.42
                let keep: Float = 1.0 - alpha
                let impBa = (colors[a][0] - keep * medB[parA]) / alpha
                let impGa = (colors[a][1] - keep * medG[parA]) / alpha
                let impRa = (colors[a][2] - keep * medR[parA]) / alpha

                let impBb = (colors[b][0] - keep * medB[parB]) / alpha
                let impGb = (colors[b][1] - keep * medG[parB]) / alpha
                let impRb = (colors[b][2] - keep * medR[parB]) / alpha

                let dImpB = impBa - impBb
                let dImpG = impGa - impGb
                let dImpR = impRa - impRb
                let impDiff = sqrt(dImpB * dImpB + dImpG * dImpG + dImpR * dImpR)
                let maxImpDiff = max(Float(25.0), bgSep * 0.35)
                if impDiff <= maxImpDiff { return true }
            }
            return false
        }

        let hasPremoveTint = ranked.prefix(4).contains { distances[$0] >= 18.0 && isPremoveOrCheckTint($0) }
        if hasPremoveTint {
            let clean = ranked.prefix(10).filter { !isPremoveOrCheckTint($0) }
            if clean.isEmpty { return (nil, nil) }
            if clean.count >= 2 {
                let a = clean[0], b = clean[1]
                let c = clean.count >= 3 ? clean[2] : b
                if distances[b] >= 18.0 {
                    if distances[b] >= 25.0 && distances[b] >= max(1.0, distances[c]) * 2.2 { return ((a, b), nil) }
                    if distances[b] >= max(1.0, distances[c]) * 1.45 && areCompatibleHighlightPair(a, b) { return ((a, b), nil) }
                }
            }
            let topSingle = clean[0]
            let nextDist: Float = clean.count >= 2 ? distances[clean[1]] : 0
            if distances[topSingle] >= 28.0 && nextDist < 16.0 && distances[topSingle] >= max(1.0, nextDist) * 2.5 {
                return (nil, topSingle)
            }
            return (nil, nil)
        }

        if distances[second] >= 25.0 && distances[second] >= max(1.0, distances[third]) * 2.5 {
            return ((first, second), nil)
        }

        if distances[second] >= 18.0 && distances[second] >= max(1.0, distances[third]) * 1.48 {
            if areCompatibleHighlightPair(first, second, minCos: 0.85, minMagRatio: 0.55) {
                let thirdLooksPaired = distances[third] > 14.0 &&
                    (areCompatibleHighlightPair(first, third) || areCompatibleHighlightPair(second, third))
                if distances[second] >= max(1.0, distances[third]) * 1.85 || !thirdLooksPaired {
                    return ((first, second), nil)
                }
            }
        }

        if distances[third] >= 18.0 && distances[third] >= max(1.0, distances[fourth]) * 1.45 {
            let pairs = [(first, second, third), (first, third, second), (second, third, first)]
            var matching: [(Int, Int)] = []
            for (a, b, c) in pairs {
                let cosAc = cosineSim(deltas[a], distances[a], deltas[c], distances[c])
                let cosBc = cosineSim(deltas[b], distances[b], deltas[c], distances[c])
                let cIncompatible = max(cosAc, cosBc) < 0.65 &&
                    !areCompatibleHighlightPair(a, c) &&
                    !areCompatibleHighlightPair(b, c)
                if areCompatibleHighlightPair(a, b) && cIncompatible {
                    matching.append((a, b))
                }
            }
            if matching.count == 1 { return (matching[0], nil) }
        }

        if distances[first] >= 28.0 && distances[second] < 16.0 && distances[first] >= max(1.0, distances[second]) * 2.5 {
            return (nil, first)
        }
        return (nil, nil)
    }

    private func squareBackgroundBgr(canonical: [UInt32], y0: Int, x0: Int, step: Int, arrowMask: [Bool]?) -> [Float] {
        var out: [Float] = [0, 0, 0]
        var bufB = [Float](repeating: 0, count: 320)
        var bufG = [Float](repeating: 0, count: 320)
        var bufR = [Float](repeating: 0, count: 320)
        _ = sampleSquareBackgroundBgr(
            canonical: canonical,
            y0: y0,
            x0: x0,
            step: step,
            arrowMask: arrowMask,
            allowMaskedFallback: true,
            outBgr: &out,
            bufB: &bufB,
            bufG: &bufG,
            bufR: &bufR
        )
        return out
    }

    /// Samples upper border strip (`dy` in `3..6`, `dx` in `10..37`) and mid-side strips
    /// (`dy` in `12..30`, `dx` in `3..6` and `41..44`) on a 48x48 square so wide piece bases
    /// (`dy = 40..43`), rank/file corner labels, and 4-corner capture triangles never pollute background medians.
    private func sampleSquareBackgroundBgr(
        canonical: [UInt32],
        y0: Int,
        x0: Int,
        step: Int,
        arrowMask: [Bool]?,
        allowMaskedFallback: Bool,
        outBgr: inout [Float],
        bufB: inout [Float],
        bufG: inout [Float],
        bufR: inout [Float]
    ) -> Int {
        let topDyStart = (3 * step) / 48
        let topDyEnd = max(topDyStart, (6 * step) / 48)
        let topDxStart = (10 * step) / 48
        let topDxEnd = max(topDxStart, min(step - 1, (37 * step) / 48))

        let sideDyStart = (12 * step) / 48
        let sideDyEnd = max(sideDyStart, min(step - 1, (30 * step) / 48))
        let leftDxStart = (3 * step) / 48
        let leftDxEnd = max(leftDxStart, (6 * step) / 48)
        let rightDxStart = min(step - 1, (41 * step) / 48)
        let rightDxEnd = max(rightDxStart, min(step - 1, (44 * step) / 48))

        func collect(ignoreMask: Bool) -> Int {
            var count = 0
            for dy in topDyStart...topDyEnd {
                let rowOff = (y0 + dy) * DuckVisionEngine.boardSize + x0
                for dx in topDxStart...topDxEnd {
                    let idx = rowOff + dx
                    if !ignoreMask, let mask = arrowMask, mask[idx] { continue }
                    let c = canonical[idx]
                    bufB[count] = Float(c & 0xFF)
                    bufG[count] = Float((c >> 8) & 0xFF)
                    bufR[count] = Float((c >> 16) & 0xFF)
                    count += 1
                }
            }
            for dy in sideDyStart...sideDyEnd {
                let rowOff = (y0 + dy) * DuckVisionEngine.boardSize + x0
                for dx in leftDxStart...leftDxEnd {
                    let idx = rowOff + dx
                    if !ignoreMask, let mask = arrowMask, mask[idx] { continue }
                    let c = canonical[idx]
                    bufB[count] = Float(c & 0xFF)
                    bufG[count] = Float((c >> 8) & 0xFF)
                    bufR[count] = Float((c >> 16) & 0xFF)
                    count += 1
                }
                for dx in rightDxStart...rightDxEnd {
                    let idx = rowOff + dx
                    if !ignoreMask, let mask = arrowMask, mask[idx] { continue }
                    let c = canonical[idx]
                    bufB[count] = Float(c & 0xFF)
                    bufG[count] = Float((c >> 8) & 0xFF)
                    bufR[count] = Float((c >> 16) & 0xFF)
                    count += 1
                }
            }
            return count
        }

        var n = collect(ignoreMask: false)
        let unmaskedCount = n
        if n < 6 && allowMaskedFallback && arrowMask != nil {
            n = collect(ignoreMask: true)
        }
        if n <= 0 {
            outBgr[0] = 128.0; outBgr[1] = 128.0; outBgr[2] = 128.0
            return 0
        }
        outBgr[0] = medianSlice(bufB, count: n)
        outBgr[1] = medianSlice(bufG, count: n)
        outBgr[2] = medianSlice(bufR, count: n)
        return unmaskedCount
    }

    private func extractBoardColorFeatures(canonical: [UInt32], sigs: [[Float]], arrowMask: [Bool]?) -> ColorFeatures {
        let step = DuckVisionEngine.boardSize / 8
        let margin = max(5, step / 6)
        var occScores = [Float](repeating: 0, count: 64)
        var fillLabs = [Float](repeating: 0, count: 64 * 3)
        var labBuf = [Float](repeating: 0, count: step * step * 3)
        var bgBgr: [Float] = [0, 0, 0]
        var bgLab = [Float](repeating: 0, count: 3)
        var bgScratchB = [Float](repeating: 0, count: 320)
        var bgScratchG = [Float](repeating: 0, count: 320)
        var bgScratchR = [Float](repeating: 0, count: 320)

        let sigN = DuckVisionEngine.sigSize
        let sigA = DuckVisionEngine.sigArea
        let maxScanPts = (sigN - 8) * (sigN - 8)
        var scanL = [Float](repeating: 0, count: maxScanPts)
        var scanA = [Float](repeating: 0, count: maxScanPts)
        var scanB = [Float](repeating: 0, count: maxScanPts)
        var scanDiff = [Float](repeating: 0, count: maxScanPts)
        var fgL = [Float](repeating: 0, count: maxScanPts)
        var fgA = [Float](repeating: 0, count: maxScanPts)
        var fgB = [Float](repeating: 0, count: maxScanPts)

        let centerPx = Float(step - 1) * 0.5
        let dotInnerR2 = (6.8 * Float(step) / 48.0) * (6.8 * Float(step) / 48.0)
        let ringMinR2 = (8.5 * Float(step) / 48.0) * (8.5 * Float(step) / 48.0)
        let ringMaxR2 = (16.5 * Float(step) / 48.0) * (16.5 * Float(step) / 48.0)
        let sigCenter = Float(sigN - 1) * 0.5

        for idx in 0..<64 {
            let row = idx / 8
            let col = idx % 8
            let y0 = row * step
            let x0 = col * step
            _ = sampleSquareBackgroundBgr(
                canonical: canonical,
                y0: y0,
                x0: x0,
                step: step,
                arrowMask: arrowMask,
                allowMaskedFallback: true,
                outBgr: &bgBgr,
                bufB: &bgScratchB,
                bufG: &bgScratchG,
                bufR: &bgScratchR
            )
            let bgRgb: UInt32 = (UInt32(max(0, min(255, Int(bgBgr[2].rounded())))) << 16) |
                (UInt32(max(0, min(255, Int(bgBgr[1].rounded())))) << 8) |
                UInt32(max(0, min(255, Int(bgBgr[0].rounded()))))
            CieLabConverter.rgbToLab(bgRgb, out: &bgLab, offset: 0)

            var diffs: [Float] = []
            diffs.reserveCapacity(step * step)
            var centerTotal = 0
            var centerFg = 0
            var ringTotal = 0
            var ringFg = 0
            var ringStrongFg = 0

            for dy in 0..<step {
                let gy = y0 + dy
                let rdy = Float(dy) - centerPx
                for dx in 0..<step {
                    let gx = x0 + dx
                    let off = (dy * step + dx) * 3
                    let c = canonical[gy * DuckVisionEngine.boardSize + gx]
                    CieLabConverter.rgbToLab(c, out: &labBuf, offset: off)
                    if let mask = arrowMask, mask[gy * DuckVisionEngine.boardSize + gx] { continue }

                    let dl = labBuf[off] - bgLab[0]
                    let da = labBuf[off + 1] - bgLab[1]
                    let db = labBuf[off + 2] - bgLab[2]
                    let de = sqrt(dl * dl + da * da + db * db)

                    if dy >= margin && dy < step - margin && dx >= margin && dx < step - margin {
                        diffs.append(de)
                    }

                    let rdx = Float(dx) - centerPx
                    let r2 = rdx * rdx + rdy * rdy
                    if r2 <= dotInnerR2 {
                        centerTotal += 1
                        if de >= 12.0 { centerFg += 1 }
                    } else if r2 >= ringMinR2 && r2 <= ringMaxR2 {
                        ringTotal += 1
                        if de >= 12.0 { ringFg += 1 }
                        if de >= 18.0 { ringStrongFg += 1 }
                    }
                }
            }

            diffs.sort()
            let p80 = diffs.isEmpty ? 0 : diffs[min(diffs.count - 1, Int(Float(diffs.count) * 0.80))]
            let sig = sigs[idx]
            var rawOcc = p80 * 0.02 + edgeEnergy(sig) * 2.5

            // Reject tiny centered circular legal-move dots (energy confined to r <= 6.8px center
            // while outer piece ring r in 8.5..16.5px is empty) so tapping a King in a sparse endgame
            // never poisons occVis or 2-means clustering.
            if centerTotal >= 32 && ringTotal >= 120 && centerFg >= 6 {
                let ringFgFrac = Float(ringFg) / Float(ringTotal)
                if ringFgFrac < 0.035 && ringStrongFg <= 4 {
                    var ringEdgeSum: Float = 0
                    var ringEdgeCnt = 0
                    for sy in 3..<(sigN - 3) {
                        let sdy = Float(sy) - sigCenter
                        for sx in 3..<(sigN - 3) {
                            let sdx = Float(sx) - sigCenter
                            let sr2 = sdx * sdx + sdy * sdy
                            if sr2 >= 48.0 && sr2 <= 185.0 {
                                ringEdgeSum += sig[sigA + sy * sigN + sx]
                                ringEdgeCnt += 1
                            }
                        }
                    }
                    let ringEdgeMean: Float = ringEdgeCnt > 0 ? (ringEdgeSum / Float(ringEdgeCnt)) : 0
                    if ringEdgeMean < 0.035 {
                        rawOcc = min(rawOcc, 0.02)
                    }
                }
            }
            occScores[idx] = rawOcc

            var innerEdges: [Float] = []
            innerEdges.reserveCapacity(maxScanPts)
            for sy in 4..<(sigN - 4) {
                let rowBase = sigA + sy * sigN
                for sx in 4..<(sigN - 4) {
                    innerEdges.append(sig[rowBase + sx])
                }
            }
            innerEdges.sort()
            let p82 = innerEdges.isEmpty ? 0 : innerEdges[min(innerEdges.count - 1, Int(Float(innerEdges.count) * 0.82))]
            let thr = max(Float(0.14), p82 * 0.55)

            var scanCount = 0
            for sy in 4..<(sigN - 4) {
                var xFirst = -1
                var xLast = -1
                let rowBase = sigA + sy * sigN
                for sx in 4..<(sigN - 4) {
                    if sig[rowBase + sx] >= thr {
                        if xFirst < 0 { xFirst = sx }
                        xLast = sx
                    }
                }
                if xFirst < 0 || (xLast - xFirst) < 5 { continue }
                let dy = max(0, min(step - 1, Int((Float(sy) + 0.5) * Float(step) / Float(sigN))))
                for sx in (xFirst + 2)..<(xLast - 1) {
                    let dx = max(0, min(step - 1, Int((Float(sx) + 0.5) * Float(step) / Float(sigN))))
                    if let mask = arrowMask, mask[(y0 + dy) * DuckVisionEngine.boardSize + (x0 + dx)] { continue }
                    let off = (dy * step + dx) * 3
                    let l = labBuf[off], a = labBuf[off + 1], b = labBuf[off + 2]
                    let dl = l - bgLab[0], da = a - bgLab[1], db = b - bgLab[2]
                    scanL[scanCount] = l
                    scanA[scanCount] = a
                    scanB[scanCount] = b
                    scanDiff[scanCount] = sqrt(dl * dl + da * da + db * db)
                    scanCount += 1
                }
            }

            // Filter interior scanline pixels by foreground ΔE >= max(12.0, 0.32 * min(p80, medScan))
            // so King-crown / cross / Knight gaps never pull light-square background into fillLabs.
            let medScan = scanCount > 0 ? medianSlice(scanDiff, count: scanCount) : p80
            let fgThr = max(Float(12.0), 0.32 * min(p80, medScan))
            var fgCount = 0
            if medScan >= 12.0 {
                for i in 0..<scanCount where scanDiff[i] >= fgThr {
                    fgL[fgCount] = scanL[i]
                    fgA[fgCount] = scanA[i]
                    fgB[fgCount] = scanB[i]
                    fgCount += 1
                }
            }

            if fgCount < 6 || (scanCount >= 16 && fgCount < Int(Float(scanCount) * 0.45)) {
                if scanCount >= 10 {
                    for i in 0..<scanCount {
                        fgL[i] = scanL[i]
                        fgA[i] = scanA[i]
                        fgB[i] = scanB[i]
                    }
                    fgCount = scanCount
                } else {
                    fgCount = 0
                    let pStart = (14 * step) / 48
                    let pEnd = (34 * step) / 48
                    for dy in stride(from: pStart, to: pEnd, by: 2) {
                        for dx in stride(from: pStart, to: pEnd, by: 2) {
                            if let mask = arrowMask, mask[(y0 + dy) * DuckVisionEngine.boardSize + (x0 + dx)] { continue }
                            let off = (dy * step + dx) * 3
                            let l = labBuf[off], a = labBuf[off + 1], b = labBuf[off + 2]
                            let dl = l - bgLab[0], da = a - bgLab[1], db = b - bgLab[2]
                            if sqrt(dl * dl + da * da + db * db) >= 12.0 {
                                fgL[fgCount] = l; fgA[fgCount] = a; fgB[fgCount] = b
                                fgCount += 1
                            }
                        }
                    }
                    if fgCount < 6 {
                        fgCount = 0
                        for dy in stride(from: pStart, to: pEnd, by: 2) {
                            for dx in stride(from: pStart, to: pEnd, by: 2) {
                                let off = (dy * step + dx) * 3
                                fgL[fgCount] = labBuf[off]
                                fgA[fgCount] = labBuf[off + 1]
                                fgB[fgCount] = labBuf[off + 2]
                                fgCount += 1
                            }
                        }
                    }
                }
            }

            if fgCount > 1 {
                for i in 1..<fgCount {
                    let kl = fgL[i], ka = fgA[i], kb = fgB[i]
                    var j = i - 1
                    while j >= 0 && fgL[j] > kl {
                        fgL[j + 1] = fgL[j]
                        fgA[j + 1] = fgA[j]
                        fgB[j + 1] = fgB[j]
                        j -= 1
                    }
                    fgL[j + 1] = kl; fgA[j + 1] = ka; fgB[j + 1] = kb
                }
            }

            if fgCount > 0 {
                let lo = max(0, min(fgCount - 1, Int(Float(fgCount) * 0.45)))
                let hi = max(lo + 1, min(fgCount, Int(Float(fgCount) * 0.78)))
                var sL: Float = 0, sA: Float = 0, sB: Float = 0
                for k in lo..<hi {
                    sL += fgL[k]; sA += fgA[k]; sB += fgB[k]
                }
                let n = Float(max(1, hi - lo))
                fillLabs[idx * 3] = sL / n
                fillLabs[idx * 3 + 1] = sA / n
                fillLabs[idx * 3 + 2] = sB / n
            } else {
                fillLabs[idx * 3] = bgLab[0]
                fillLabs[idx * 3 + 1] = bgLab[1]
                fillLabs[idx * 3 + 2] = bgLab[2]
            }
        }
        return ColorFeatures(occScores: occScores, fillLabs: fillLabs)
    }

    private func classifyTwoArmyColors(fillLabs: [Float], occupiedIndices: [Int]) -> [Int: (Character, Float)] {
        guard occupiedIndices.count >= 2 else { return [:] }
        let useSparsePrior = occupiedIndices.count < 6 &&
            !calibratedWhiteL.isNaN &&
            !calibratedBlackL.isNaN &&
            (calibratedWhiteL - calibratedBlackL) >= 24.0

        var cDark: [Float]
        var cLight: [Float]
        if useSparsePrior {
            cDark = [calibratedBlackL, 128.0, 128.0]
            cLight = [calibratedWhiteL, 128.0, 128.0]
        } else {
            var darkIdx = occupiedIndices[0]
            var lightIdx = occupiedIndices[0]
            for vi in occupiedIndices {
                if fillLabs[vi * 3] < fillLabs[darkIdx * 3] { darkIdx = vi }
                if fillLabs[vi * 3] > fillLabs[lightIdx * 3] { lightIdx = vi }
            }
            cDark = [fillLabs[darkIdx * 3], fillLabs[darkIdx * 3 + 1], fillLabs[darkIdx * 3 + 2]]
            cLight = [fillLabs[lightIdx * 3], fillLabs[lightIdx * 3 + 1], fillLabs[lightIdx * 3 + 2]]
        }

        let priorWeight: Float = useSparsePrior ? 1.5 : 0.0

        for _ in 0..<8 {
            var sumD: [Float] = [0, 0, 0], wD: Float = 0
            var sumL: [Float] = [0, 0, 0], wL: Float = 0
            if priorWeight > 0 {
                sumD = [calibratedBlackL * priorWeight, 128.0 * priorWeight, 128.0 * priorWeight]
                wD = priorWeight
                sumL = [calibratedWhiteL * priorWeight, 128.0 * priorWeight, 128.0 * priorWeight]
                wL = priorWeight
            }
            for vi in occupiedIndices {
                let l = fillLabs[vi * 3], a = fillLabs[vi * 3 + 1], b = fillLabs[vi * 3 + 2]
                // Down-weight (Δa² + Δb²) by 0.18 when strong red check-glow tint (a* > 154) is present
                let chromaW: Float = a > 154.0 ? 0.18 : 1.0
                let dd = (l - cDark[0]) * (l - cDark[0]) +
                    chromaW * ((a - cDark[1]) * (a - cDark[1]) + (b - cDark[2]) * (b - cDark[2]))
                let dl = (l - cLight[0]) * (l - cLight[0]) +
                    chromaW * ((a - cLight[1]) * (a - cLight[1]) + (b - cLight[2]) * (b - cLight[2]))
                let effA: Float = a > 154.0 ? (128.0 + (a - 128.0) * 0.25) : a
                if dd <= dl {
                    sumD[0] += l; sumD[1] += effA; sumD[2] += b; wD += 1.0
                } else {
                    sumL[0] += l; sumL[1] += effA; sumL[2] += b; wL += 1.0
                }
            }
            if wD > 0 { cDark = [sumD[0] / wD, sumD[1] / wD, sumD[2] / wD] }
            if wL > 0 { cLight = [sumL[0] / wL, sumL[1] / wL, sumL[2] / wL] }
        }
        if cDark[0] > cLight[0] { swap(&cDark, &cLight) }
        let lSep = cLight[0] - cDark[0]
        let minSep: Float = useSparsePrior ? 28.0 : 36.0
        guard lSep >= minSep else { return [:] }
        let sepFactor = max(0, min(1, (lSep - 26.0) / 40.0))

        var out: [Int: (Character, Float)] = [:]
        for vi in occupiedIndices {
            let l = fillLabs[vi * 3], a = fillLabs[vi * 3 + 1], b = fillLabs[vi * 3 + 2]
            let chromaW: Float = a > 154.0 ? 0.18 : 1.0
            let dW = sqrt(
                (l - cLight[0]) * (l - cLight[0]) +
                chromaW * ((a - cLight[1]) * (a - cLight[1]) + (b - cLight[2]) * (b - cLight[2]))
            )
            let dB = sqrt(
                (l - cDark[0]) * (l - cDark[0]) +
                chromaW * ((a - cDark[1]) * (a - cDark[1]) + (b - cDark[2]) * (b - cDark[2]))
            )
            let lbl: Character = dW <= dB ? "w" : "b"
            let margin = abs(dB - dW) / max(1e-6, max(dW, dB))
            out[vi] = (lbl, max(0, min(1, (0.35 + 0.65 * margin) * sepFactor)))
        }
        return out
    }

    private func computeBitboards(_ features: ColorFeatures) -> (UInt64, UInt64, UInt64) {
        let order = (0..<64).sorted { features.occScores[$0] > features.occScores[$1] }
        var bestK = 0
        var bestRatio: Float = 0
        for k in 2...32 {
            let occMin = features.occScores[order[k - 1]]
            let empMax = features.occScores[order[k]]
            if occMin < 0.10 || empMax > occMin * 0.56 { continue }
            let ratio = (occMin + 0.01) / (empMax + 0.01)
            if ratio > bestRatio {
                bestRatio = ratio
                bestK = k
            }
        }
        guard bestK >= 2 && bestRatio >= 1.85 else { return (0, 0, 0) }
        let occVis = Array(order.prefix(bestK))
        let army = classifyTwoArmyColors(fillLabs: features.fillLabs, occupiedIndices: occVis)
        guard army.count == bestK else { return (0, 0, 0) }

        var wBb: UInt64 = 0
        var bBb: UInt64 = 0
        for vi in occVis {
            let sq = ChessPosition.visualIndexToSquare(vi, orientation: orientation)
            let bit: UInt64 = UInt64(1) << UInt64(sq)
            if army[vi]?.0 == "w" { wBb |= bit } else { bBb |= bit }
        }
        return (wBb, bBb, wBb | bBb)
    }

    private func extractAllSignatures(_ canonical: [UInt32], arrowMask: [Bool]?) -> [[Float]] {
        let step = DuckVisionEngine.boardSize / 8
        let margin = 2
        let sqSide = step - 2 * margin
        var grayTile = [Float](repeating: 0, count: sqSide * sqSide)
        var bgBgr: [Float] = [0, 0, 0]
        var bufB = [Float](repeating: 0, count: 320)
        var bufG = [Float](repeating: 0, count: 320)
        var bufR = [Float](repeating: 0, count: 320)

        return (0..<64).map { idx in
            let r = idx / 8
            let c = idx % 8
            let y0 = r * step
            let x0 = c * step
            _ = sampleSquareBackgroundBgr(
                canonical: canonical,
                y0: y0,
                x0: x0,
                step: step,
                arrowMask: arrowMask,
                allowMaskedFallback: true,
                outBgr: &bgBgr,
                bufB: &bufB,
                bufG: &bufG,
                bufR: &bufR
            )
            let bgLuma = (0.299 * bgBgr[2] + 0.587 * bgBgr[1] + 0.114 * bgBgr[0]) / 255.0

            for dy in 0..<sqSide {
                let gy = y0 + margin + dy
                for dx in 0..<sqSide {
                    let gx = x0 + margin + dx
                    let masked = arrowMask != nil && arrowMask![gy * DuckVisionEngine.boardSize + gx]
                    grayTile[dy * sqSide + dx] = masked ? bgLuma : CieLabConverter.rgbToLuma(canonical[gy * DuckVisionEngine.boardSize + gx])
                }
            }
            return DuckVisionEngine.computeSquareSignature(grayTile: grayTile, side: sqSide)
        }
    }

    private func isStandardStartEnergies(_ energies: [Float]) -> Bool {
        var outerMin: Float = .greatestFiniteMagnitude
        var outerSum: Float = 0
        var innerMax: Float = 0
        for i in 0..<64 {
            let e = energies[i]
            if i < 16 || i >= 48 {
                outerSum += e
                if e < outerMin { outerMin = e }
            } else if e > innerMax {
                innerMax = e
            }
        }
        let outerAvg = outerSum / 32.0
        return outerAvg >= 0.06 && outerMin >= 0.03 && outerMin > innerMax * 1.35
    }

    private func edgeEnergy(_ sig: [Float]) -> Float {
        var sum: Float = 0
        for i in DuckVisionEngine.sigArea..<(2 * DuckVisionEngine.sigArea) { sum += sig[i] }
        return sum / Float(DuckVisionEngine.sigArea)
    }

    private func labelsToBoardFen(_ visLabels: [Character]) -> String {
        var board = [Character](repeating: ".", count: 64)
        for visIdx in 0..<64 {
            let sq = ChessPosition.visualIndexToSquare(visIdx, orientation: orientation)
            board[sq] = visLabels[visIdx]
        }
        return boardArrayToFen(board)
    }

    private func boardArrayToFen(_ board: [Character]) -> String {
        var out = ""
        for rank in stride(from: 7, through: 0, by: -1) {
            var empty = 0
            for file in 0..<8 {
                let ch = board[rank * 8 + file]
                if ch == "." { empty += 1 }
                else {
                    if empty > 0 { out.append(String(empty)); empty = 0 }
                    out.append(ch)
                }
            }
            if empty > 0 { out.append(String(empty)) }
            if rank > 0 { out.append("/") }
        }
        return out
    }

    private func zeroShiftMse(_ a: [Float], _ b: [Float]) -> Float {
        return shiftMse(a, b, dy: 0, dx: 0)
    }

    private func shiftSearchMse(_ a: [Float], _ b: [Float]) -> Float {
        var best = shiftMse(a, b, dy: 0, dx: 0)
        if best <= 0.008 { return best }
        var bestDy = 0, bestDx = 0
        for dy in [-2, 0, 2] {
            for dx in [-2, 0, 2] {
                if dy == 0 && dx == 0 { continue }
                let d = shiftMse(a, b, dy: dy, dx: dx)
                if d < best { best = d; bestDy = dy; bestDx = dx }
            }
        }
        for oy in -1...1 {
            for ox in -1...1 {
                if oy == 0 && ox == 0 { continue }
                let sy = max(-DuckVisionEngine.shiftPad, min(DuckVisionEngine.shiftPad, bestDy + oy))
                let sx = max(-DuckVisionEngine.shiftPad, min(DuckVisionEngine.shiftPad, bestDx + ox))
                let d = shiftMse(a, b, dy: sy, dx: sx)
                if d < best { best = d }
            }
        }
        return best
    }

    private func squareMaskFraction(mask: [Bool], visIdx: Int, step: Int) -> Float {
        let y0 = (visIdx / 8) * step
        let x0 = (visIdx % 8) * step
        var masked = 0
        var total = 0
        for dy in stride(from: 4, to: step - 4, by: 2) {
            let rowOff = (y0 + dy) * DuckVisionEngine.boardSize
            for dx in stride(from: 4, to: step - 4, by: 2) {
                total += 1
                if mask[rowOff + x0 + dx] { masked += 1 }
            }
        }
        return total > 0 ? Float(masked) / Float(total) : 0
    }

    private func buildSquareMask36(mask: [Bool], visIdx: Int, step: Int) -> [Bool] {
        let margin = 2
        let sqSide = step - 2 * margin
        let y0 = (visIdx / 8) * step + margin
        let x0 = (visIdx % 8) * step + margin
        var out = [Bool](repeating: false, count: DuckVisionEngine.sigArea)
        let ratio = Float(sqSide) / Float(DuckVisionEngine.sigSize)
        for dy in 0..<DuckVisionEngine.sigSize {
            let sy = min(sqSide - 1, Int(Float(dy) * ratio))
            let syMin = max(0, sy - 1)
            let syMax = min(sqSide - 1, sy + 1)
            for dx in 0..<DuckVisionEngine.sigSize {
                let sx = min(sqSide - 1, Int(Float(dx) * ratio))
                let sxMin = max(0, sx - 1)
                let sxMax = min(sqSide - 1, sx + 1)
                // Dilate in 2D (sy-1..sy+1, sx-1..sx+1) so 5x5 Gaussian blur halo around masked arrows never pollutes MSE
                var hit = false
                var ny = syMin
                while ny <= syMax && !hit {
                    let rowOff = (y0 + ny) * DuckVisionEngine.boardSize + x0
                    var nx = sxMin
                    while nx <= sxMax {
                        if mask[rowOff + nx] {
                            hit = true
                            break
                        }
                        nx += 1
                    }
                    ny += 1
                }
                out[dy * DuckVisionEngine.sigSize + dx] = hit
            }
        }
        return out
    }

    private func maskedShiftSearchMse(_ a: [Float], _ b: [Float], mask36: [Bool]) -> Float {
        var best: Float = .greatestFiniteMagnitude
        let sig = DuckVisionEngine.sigSize
        let area = DuckVisionEngine.sigArea
        let pad = DuckVisionEngine.shiftPad
        let inner = DuckVisionEngine.innerSig

        for dy in -2...2 {
            for dx in -2...2 {
                var sumCh0: Float = 0
                var sumCh1: Float = 0
                var count = 0
                for y in 0..<inner {
                    let aRow0 = (y + pad + dy) * sig + (pad + dx)
                    let bRow0 = (y + pad) * sig + pad
                    let aRow1 = area + aRow0
                    let bRow1 = area + bRow0
                    for x in 0..<inner {
                        if mask36[aRow0 + x] { continue }
                        let d0 = a[aRow0 + x] - b[bRow0 + x]
                        let d1 = a[aRow1 + x] - b[bRow1 + x]
                        sumCh0 += d0 * d0
                        sumCh1 += d1 * d1
                        count += 1
                    }
                }
                if count >= 60 {
                    let d = (0.28 * sumCh0 + 0.72 * sumCh1) / Float(count)
                    if d < best { best = d }
                }
            }
        }
        return best < .greatestFiniteMagnitude ? best : shiftSearchMse(a, b)
    }

    private func shiftMse(_ a: [Float], _ b: [Float], dy: Int, dx: Int) -> Float {
        var sumCh0: Float = 0
        var sumCh1: Float = 0
        let sig = DuckVisionEngine.sigSize
        let area = DuckVisionEngine.sigArea
        let pad = DuckVisionEngine.shiftPad
        let inner = DuckVisionEngine.innerSig

        for y in 0..<inner {
            let aRow0 = (y + pad + dy) * sig + (pad + dx)
            let bRow0 = (y + pad) * sig + pad
            let aRow1 = area + aRow0
            let bRow1 = area + bRow0
            for x in 0..<inner {
                let d0 = a[aRow0 + x] - b[bRow0 + x]
                let d1 = a[aRow1 + x] - b[bRow1 + x]
                sumCh0 += d0 * d0
                sumCh1 += d1 * d1
            }
        }
        return (0.28 * sumCh0 + 0.72 * sumCh1) / Float(inner * inner)
    }

    private func upsertThemeBank(
        protos: [Character: [[Float]]],
        ori: String,
        whiteL: Float = .nan,
        blackL: Float = .nan
    ) {
        let mv = meanProtoVec(protos)
        if let idx = themeBank.firstIndex(where: { profile in
            var diff: Float = 0
            for i in 0..<mv.count {
                let d = mv[i] - profile.meanVec[i]
                diff += d * d
            }
            return (diff / Float(mv.count)) < 0.0045 && profile.orientation == ori
        }) {
            themeBank.remove(at: idx)
        }
        themeBank.insert(ThemeProfile(prototypes: protos, orientation: ori, meanVec: mv, whiteL: whiteL, blackL: blackL), at: 0)
        while themeBank.count > DuckVisionEngine.maxThemeBank {
            themeBank.removeLast()
        }
    }

    private func meanProtoVec(_ protos: [Character: [[Float]]]) -> [Float] {
        var out = [Float](repeating: 0, count: 2 * DuckVisionEngine.sigArea)
        var count = 0
        for (k, list) in protos where k != "." {
            for v in list {
                for i in 0..<out.count { out[i] += v[i] }
                count += 1
            }
        }
        if count > 0 {
            for i in 0..<out.count { out[i] /= Float(count) }
        }
        return out
    }

    private func saveThemeBank() {
        guard let url = themeBankUrl else { return }
        var arr: [[String: Any]] = []
        for profile in themeBank {
            var pObj: [String: [[Double]]] = [:]
            for (ch, list) in profile.prototypes {
                pObj[String(ch)] = list.map { vec in vec.map { Double($0) } }
            }
            var item: [String: Any] = ["orientation": profile.orientation, "prototypes": pObj]
            if !profile.whiteL.isNaN && profile.whiteL.isFinite {
                item["whiteL"] = Double(profile.whiteL)
            }
            if !profile.blackL.isNaN && profile.blackL.isFinite {
                item["blackL"] = Double(profile.blackL)
            }
            arr.append(item)
        }
        if let data = try? JSONSerialization.data(withJSONObject: ["themes": arr]) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url)
        }
    }

    private func loadThemeBank() {
        guard let url = themeBankUrl,
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["themes"] as? [[String: Any]] else { return }

        themeBank.removeAll()
        for obj in arr {
            let ori = (obj["orientation"] as? String) == "black" ? "black" : "white"
            guard let pObj = obj["prototypes"] as? [String: [[Double]]] else { continue }
            var protos: [Character: [[Float]]] = [:]
            for (kStr, pArr) in pObj {
                guard let ch = kStr.first else { continue }
                let list = pArr.compactMap { vec -> [Float]? in
                    guard vec.count == 2 * DuckVisionEngine.sigArea else { return nil }
                    return vec.map { Float($0) }
                }
                if !list.isEmpty { protos[ch] = list }
            }
            if !protos.isEmpty {
                let wL = (obj["whiteL"] as? NSNumber)?.floatValue ?? .nan
                let bL = (obj["blackL"] as? NSNumber)?.floatValue ?? .nan
                themeBank.append(ThemeProfile(prototypes: protos, orientation: ori, meanVec: meanProtoVec(protos), whiteL: wL, blackL: bL))
            }
        }
        if let first = themeBank.first {
            activePrototypes = first.prototypes
            orientation = first.orientation
            calibratedWhiteL = first.whiteL
            calibratedBlackL = first.blackL
        }
    }

    private func loadBuiltInThemeProfiles() -> [ThemeProfile] {
        let resourceUrl = Bundle.main.url(forResource: "duckchess_builtin_themes", withExtension: "bin", subdirectory: "Vision")
            ?? Bundle.main.url(forResource: "duckchess_builtin_themes", withExtension: "bin")
        guard let url = resourceUrl, let data = try? Data(contentsOf: url), data.count > 16 else { return [] }

        let bytes = [UInt8](data)
        guard bytes[0] == 0x44, bytes[1] == 0x43, bytes[2] == 0x42, bytes[3] == 0x54 else { return [] } // "DCBT"
        var pos = 4

        func readU16() -> Int? {
            guard pos + 2 <= bytes.count else { return nil }
            let v = (Int(bytes[pos]) << 8) | Int(bytes[pos + 1])
            pos += 2
            return v
        }

        func readU8() -> Int? {
            guard pos < bytes.count else { return nil }
            let v = Int(bytes[pos])
            pos += 1
            return v
        }

        guard let version = readU16(), version == 1, let themeCount = readU16() else { return [] }
        let vecLen = 2 * DuckVisionEngine.sigArea
        var out: [ThemeProfile] = []

        for _ in 0..<themeCount {
            guard let oriByte = readU8(), let classCount = readU8() else { break }
            let ori = oriByte == 1 ? "black" : "white"
            var protos: [Character: [[Float]]] = [:]
            for _ in 0..<classCount {
                guard let chCode = readU8(), let vecCount = readU8(), let scalar = UnicodeScalar(chCode) else { break }
                let ch = Character(scalar)
                var vecs: [[Float]] = []
                vecs.reserveCapacity(vecCount)
                for _ in 0..<vecCount {
                    guard pos + vecLen * 2 <= bytes.count else { break }
                    var vec = [Float](repeating: 0, count: vecLen)
                    for i in 0..<vecLen {
                        let q = (Int(bytes[pos]) << 8) | Int(bytes[pos + 1])
                        pos += 2
                        vec[i] = Float(q) / 10000.0
                    }
                    vecs.append(vec)
                }
                if !vecs.isEmpty {
                    protos[ch] = vecs
                }
            }
            if !protos.isEmpty {
                out.append(ThemeProfile(prototypes: protos, orientation: ori, meanVec: meanProtoVec(protos)))
            }
        }
        return out
    }

    private func cosineSim(_ a: [Float], _ normA: Float, _ b: [Float], _ normB: Float) -> Float {
        return (a[0] * b[0] + a[1] * b[1] + a[2] * b[2]) / (normA * normB + 1e-8)
    }

    private func medianOf(_ vals: [Float]) -> Float {
        guard !vals.isEmpty else { return 0 }
        let s = vals.sorted()
        let mid = s.count / 2
        return s.count % 2 == 0 ? 0.5 * (s[mid - 1] + s[mid]) : s[mid]
    }

    private func medianSlice(_ arr: [Float], count: Int) -> Float {
        guard count > 0 else { return 0 }
        var slice = Array(arr.prefix(count))
        slice.sort()
        let mid = count >> 1
        return (count & 1) == 0 ? 0.5 * (slice[mid - 1] + slice[mid]) : slice[mid]
    }

    static func computeSquareSignature(grayTile: [Float], side: Int) -> [Float] {
        var tmp = [Float](repeating: 0, count: side * side)
        var blurred = [Float](repeating: 0, count: side * side)
        for y in 0..<side {
            let rOff = y * side
            for x in 0..<side {
                var acc: Float = 0
                for k in -2...2 {
                    let sx = max(0, min(side - 1, x + k))
                    acc += grayTile[rOff + sx] * gaussKernel[k + 2]
                }
                tmp[rOff + x] = acc
            }
        }
        for y in 0..<side {
            for x in 0..<side {
                var acc: Float = 0
                for k in -2...2 {
                    let sy = max(0, min(side - 1, y + k))
                    acc += tmp[sy * side + x] * gaussKernel[k + 2]
                }
                blurred[y * side + x] = acc
            }
        }

        var signed = [Float](repeating: 0, count: side * side)
        var edge = [Float](repeating: 0, count: side * side)
        for i in 0..<grayTile.count {
            let rawLc = grayTile[i] - blurred[i]
            let lc: Float = abs(rawLc) <= woodGrainDeadzone ? 0 : rawLc
            signed[i] = max(0, min(1, lc * 4.0 + 0.5))
            edge[i] = max(0, min(1, abs(lc) * 4.0))
        }

        var out = [Float](repeating: 0, count: 2 * sigArea)
        let ratio = Float(side) / Float(sigSize)
        for dy in 0..<sigSize {
            let sy = min(side - 1, Int(Float(dy) * ratio))
            for dx in 0..<sigSize {
                let sx = min(side - 1, Int(Float(dx) * ratio))
                let sIdx = sy * side + sx
                let dIdx = dy * sigSize + dx
                out[dIdx] = signed[sIdx]
                out[sigArea + dIdx] = edge[sIdx]
            }
        }
        return out
    }
}
