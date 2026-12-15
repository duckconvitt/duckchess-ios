import Foundation

/// Tracks legal game state, reconciles noisy 1..4 ply board observations (with bitboard Hamming pruning),
/// protects both own-turn and opponent-turn lifted/dragged pieces and visual premoves,
/// repairs wrong side-to-move from 2-square highlights (including Lichess castling),
/// resolves mid-game ambiguous-turn syncs, and gates mid-game auto-resync safely.
final class GameStateTracker {
    enum Outcome {
        case unchanged
        case advanced
        case holdingPiece
        case premoveQueued
        case ambiguous
        case rejected
    }

    struct ReconciliationResult {
        let outcome: Outcome
        let position: ChessPosition
        let lastMoveUci: String?
        let lastMoveSan: String?
        let detail: String?
        let plyCount: Int
        let wasFuzzy: Bool
        let needsSecondConfirmation: Bool

        init(
            outcome: Outcome,
            position: ChessPosition,
            lastMoveUci: String? = nil,
            lastMoveSan: String? = nil,
            detail: String? = nil,
            plyCount: Int = 0,
            wasFuzzy: Bool = false,
            needsSecondConfirmation: Bool = false
        ) {
            self.outcome = outcome
            self.position = position
            self.lastMoveUci = lastMoveUci
            self.lastMoveSan = lastMoveSan
            self.detail = detail
            self.plyCount = plyCount
            self.wasFuzzy = wasFuzzy
            self.needsSecondConfirmation = needsSecondConfirmation
        }
    }

    private struct SearchNode {
        let pos: ChessPosition
        let moves: [ChessPosition.Move]
        let lastMovingPiece: Character
        let usedCastling: Bool
        let diff: Int

        init(
            pos: ChessPosition,
            moves: [ChessPosition.Move],
            lastMovingPiece: Character = ".",
            usedCastling: Bool = false,
            diff: Int = 0
        ) {
            self.pos = pos
            self.moves = moves
            self.lastMovingPiece = lastMovingPiece
            self.usedCastling = usedCastling
            self.diff = diff
        }
    }

    private(set) var position: ChessPosition = ChessPosition.start()
    private(set) var lastMoveUci: String? = nil
    private(set) var lastMoveSan: String? = nil

    private var stuckTicks: Int = 0
    private var lastRejectedBoardFen: String? = nil
    private var sameRejectedCount: Int = 0
    private var sameRejectedSinceSec: TimeInterval = 0
    private var turnAmbiguousAfterSync: Bool = false
    private var pendingConfirmTargetBoardFen: String? = nil
    private var unconfirmedWobbleStreak: Int = 0
    private var rejectionsSinceConfirmCandidate: Int = 0
    private let lock = NSRecursiveLock()

    func reset(_ pos: ChessPosition, lastMove: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        position = pos
        lastMoveUci = lastMove
        lastMoveSan = nil
        turnAmbiguousAfterSync = false
        clearRejectionState()
    }

    func resetToStart() {
        reset(ChessPosition.start(), lastMove: nil)
    }

    private func clearRejectionState() {
        stuckTicks = 0
        lastRejectedBoardFen = nil
        sameRejectedCount = 0
        sameRejectedSinceSec = 0
        pendingConfirmTargetBoardFen = nil
        unconfirmedWobbleStreak = 0
        rejectionsSinceConfirmCandidate = 0
    }

    private func recordRejection() {
        stuckTicks += 1
        rejectionsSinceConfirmCandidate += 1
        if rejectionsSinceConfirmCandidate >= 2 {
            pendingConfirmTargetBoardFen = nil
            unconfirmedWobbleStreak = 0
        }
    }

    func reconcilePiecePlacement(
        observedBoardFen: String,
        highlightedSquares: (Int, Int)? = nil,
        singleHighlightSquare: Int? = nil,
        observedWhiteMask: UInt64 = 0,
        observedBlackMask: UInt64 = 0,
        maxSquareMismatches: Int = 1,
        maxPlies: Int = 4,
        allowFuzzyOrMultiPlyCommit: Bool = true
    ) -> ReconciliationResult {
        lock.lock()
        defer { lock.unlock() }

        guard let observed = ChessPosition.fromFen("\(observedBoardFen) w - - 0 1") else {
            return ReconciliationResult(
                outcome: .rejected,
                position: position,
                lastMoveUci: lastMoveUci,
                lastMoveSan: lastMoveSan,
                detail: "Bố trí quân không hợp lệ"
            )
        }

        if observedBoardFen == position.boardFen() {
            clearRejectionState()
            return ReconciliationResult(
                outcome: .unchanged,
                position: position,
                lastMoveUci: lastMoveUci,
                lastMoveSan: lastMoveSan
            )
        }

        // 1. Mid-drag / lifted piece / finger occlusion guard (works on BOTH own turn & opponent turn!)
        if isFingerHoldingOrOccluding(
            cur: position,
            obs: observed,
            obsWhiteMask: observedWhiteMask,
            obsBlackMask: observedBlackMask
        ) {
            clearRejectionState()
            return ReconciliationResult(
                outcome: .holdingPiece,
                position: position,
                lastMoveUci: lastMoveUci,
                lastMoveSan: lastMoveSan,
                detail: "Đang cầm quân — chờ thả quân để nhận diện…"
            )
        }

        let targetSig = placementTuple(observed)
        let targetWhiteBb = observed.whiteBitboard
        let targetBlackBb = observed.blackBitboard
        let hlSet: Set<Int> = highlightedSquares != nil ? [highlightedSquares!.0, highlightedSquares!.1] : []
        let depthLimit = max(1, min(4, maxPlies))

        let activeSideHighlightedLast: Bool = {
            guard let hl = highlightedSquares else { return false }
            let p1 = observed.pieceAt(hl.0)
            let p2 = observed.pieceAt(hl.1)
            if (p1 == ".") != (p2 == ".") {
                let occupiedPiece = p1 != "." ? p1 : p2
                return occupiedPiece.isUppercase == position.whiteToMove
            } else if p1 == "." && p2 == "." {
                if let castleSideWhite = inferLichessEmptyCastlingMoverIsWhite(obs: observed, hlSet: hlSet) {
                    return castleSideWhite == position.whiteToMove
                }
                return false
            }
            return false
        }()

        var startPos = position
        var frontier = [SearchNode(pos: startPos, moves: [])]
        var depth1Candidates: [SearchNode] = []
        var matches: [SearchNode] = []
        var fallbackShorterMatches: [SearchNode]? = nil
        var usedFuzzy = false

        for depth in 1...depthLimit {
            // Check 1-ply out-of-turn Visual Premove Preview BEFORE depth >= 3 so a fake 3-ply
            // triangulation (e.g. 1...Nf6 2.Nf3 Ng8) can never swallow a 1-ply premove preview!
            if depth == 3 && matches.isEmpty && fallbackShorterMatches == nil && !activeSideHighlightedLast {
                if isQueuedPremovePreview(
                    cur: position,
                    obs: observed,
                    targetSig: targetSig,
                    obsWhiteMask: observedWhiteMask,
                    obsBlackMask: observedBlackMask
                ) {
                    clearRejectionState()
                    return ReconciliationResult(
                        outcome: .premoveQueued,
                        position: position,
                        lastMoveUci: lastMoveUci,
                        lastMoveSan: lastMoveSan,
                        detail: "Đã đặt Premove — chờ đối thủ đi…"
                    )
                }
            }

            let rem = depthLimit - depth
            var nextFrontier: [SearchNode] = []
            var depthMatches: [SearchNode] = []
            for parent in frontier {
                for m in parent.pos.legalMoves() {
                    let movingPiece = parent.pos.pieceAt(m.from)
                    let isCastle = isCastlingMove(movingPiece: movingPiece, move: m)
                    let nextPos = parent.pos.applyMove(m)
                    let item = SearchNode(
                        pos: nextPos,
                        moves: parent.moves + [m],
                        lastMovingPiece: movingPiece,
                        usedCastling: parent.usedCastling || isCastle
                    )
                    if depth == 1 {
                        depth1Candidates.append(item)
                    }
                    let armyDiff = (nextPos.whiteBitboard ^ targetWhiteBb).nonzeroBitCount +
                        (nextPos.blackBitboard ^ targetBlackBb).nonzeroBitCount
                    if armyDiff == 0 && placementTuple(nextPos) == targetSig {
                        depthMatches.append(item)
                    } else if rem > 0 && armyDiff <= 4 * rem && nextFrontier.count < 4500 {
                        nextFrontier.append(item)
                    }
                }
            }

            // Opposite-turn yellow/olive-highlighted 1-ply commit (#10 unstick) & ambiguous-sync recovery
            if depth == 1 && depthMatches.isEmpty && (!hlSet.isEmpty || turnAmbiguousAfterSync) {
                if let oppResolved = tryResolveOppositeTurnOnePly(targetSig: targetSig, hlSet: hlSet) {
                    return oppResolved
                }
            }

            if !depthMatches.isEmpty {
                if !hlSet.isEmpty {
                    let hlMatches = depthMatches.filter { node in
                        guard let lm = node.moves.last else { return false }
                        return highlightMatchesMove(move: lm, movingPiece: node.lastMovingPiece, hlSet: hlSet)
                    }
                    if !hlMatches.isEmpty {
                        matches = hlMatches
                        break
                    } else if depth < depthLimit && !nextFrontier.isEmpty {
                        if fallbackShorterMatches == nil {
                            fallbackShorterMatches = depthMatches
                        }
                        frontier = nextFrontier
                        continue
                    }
                } else if let shl = singleHighlightSquare, depthMatches.count > 1 {
                    let singleMatches = depthMatches.filter { node in
                        guard let lm = node.moves.last else { return false }
                        return lm.from == shl || lm.to == shl
                    }
                    if !singleMatches.isEmpty {
                        matches = singleMatches
                        break
                    }
                }
                matches = depthMatches
                break
            }
            frontier = nextFrontier
            if frontier.isEmpty { break }
        }

        if matches.isEmpty, let shorter = fallbackShorterMatches {
            matches = shorter
        }

        // Fallback ONLY if normal position couldn't match an actual castling move due to missing castling rights
        if matches.isEmpty {
            let inferredStart = position.withInferredHomeCastlingRights()
            if inferredStart.castlingMask != position.castlingMask {
                let castleFallbackMatches = searchCastlingFallbackExact(
                    inferredStart: inferredStart,
                    targetSig: targetSig,
                    targetWhiteBb: targetWhiteBb,
                    targetBlackBb: targetBlackBb,
                    hlSet: hlSet,
                    singleHighlightSquare: singleHighlightSquare,
                    depthLimit: depthLimit
                )
                if !castleFallbackMatches.isEmpty {
                    startPos = inferredStart
                    matches = castleFallbackMatches
                }
            }
        }

        // 2. Visual Premove Preview fallback (when depthLimit <= 2)
        if matches.isEmpty && isQueuedPremovePreview(
            cur: position,
            obs: observed,
            targetSig: targetSig,
            obsWhiteMask: observedWhiteMask,
            obsBlackMask: observedBlackMask
        ) {
            clearRejectionState()
            return ReconciliationResult(
                outcome: .premoveQueued,
                position: position,
                lastMoveUci: lastMoveUci,
                lastMoveSan: lastMoveSan,
                detail: "Đã đặt Premove — chờ đối thủ đi…"
            )
        }

        // 3. Strict 1-ply fuzzy fallback: NEVER allow premature detection when m.from is still occupied!
        if matches.isEmpty && maxSquareMismatches > 0 {
            let hasBb = (observedWhiteMask | observedBlackMask) != 0
            let obsOcc = hasBb ? (observedWhiteMask | observedBlackMask) : observed.occupiedBitboard
            let obsMoverArmy = hasBb
                ? (position.whiteToMove ? observedWhiteMask : observedBlackMask)
                : (position.whiteToMove ? observed.whiteBitboard : observed.blackBitboard)
            let obsOccCount = obsOcc.nonzeroBitCount

            var bestDist = Int.max
            var bestList: [SearchNode] = []
            for cand in depth1Candidates {
                guard let mv = cand.moves.first else { continue }
                let fromBit: UInt64 = UInt64(1) << UInt64(mv.from)
                let toBit: UInt64 = UInt64(1) << UInt64(mv.to)

                if observed.pieceAt(mv.from) != "." || (obsOcc & fromBit) != 0 { continue }
                let obsToPiece = observed.pieceAt(mv.to)
                if obsToPiece == "." || obsToPiece.isUppercase != position.whiteToMove { continue }
                if (obsMoverArmy & toBit) == 0 { continue }
                if obsOccCount != cand.pos.occupiedBitboard.nonzeroBitCount { continue }

                let d = boardDiff(observed, cand.pos)
                if d < bestDist {
                    bestDist = d
                    bestList = [cand]
                } else if d == bestDist {
                    bestList.append(cand)
                }
            }
            if bestDist <= maxSquareMismatches && bestList.count == 1 {
                matches = [bestList[0]]
                usedFuzzy = true
            }
        }

        if matches.isEmpty {
            recordRejection()
            return ReconciliationResult(
                outcome: .rejected,
                position: position,
                lastMoveUci: lastMoveUci,
                lastMoveSan: lastMoveSan,
                detail: "Chưa khớp nước hợp lệ (\(stuckTicks))"
            )
        }

        var uniqueKeys: [String] = []
        var uniqueMap: [String: SearchNode] = [:]
        for m in matches {
            let k = "\(m.pos.boardFen())|\(m.pos.whiteToMove)|\(m.pos.castlingMask)|\(m.pos.epSquare)"
            if uniqueMap[k] == nil {
                uniqueKeys.append(k)
                uniqueMap[k] = m
            }
        }
        if uniqueKeys.count > 1 {
            recordRejection()
            return ReconciliationResult(
                outcome: .ambiguous,
                position: position,
                lastMoveUci: lastMoveUci,
                lastMoveSan: lastMoveSan,
                detail: "Có \(uniqueKeys.count) thế cờ khớp"
            )
        }

        let chosen = uniqueMap[uniqueKeys[0]]!
        let targetBoardFen = chosen.pos.boardFen()
        let confirmedByTarget = (pendingConfirmTargetBoardFen != nil && pendingConfirmTargetBoardFen == targetBoardFen)

        if usedFuzzy && !allowFuzzyOrMultiPlyCommit && !confirmedByTarget {
            unconfirmedWobbleStreak += 1
            if unconfirmedWobbleStreak >= 6 {
                pendingConfirmTargetBoardFen = nil
                unconfirmedWobbleStreak = 0
                recordRejection()
                return ReconciliationResult(
                    outcome: .rejected,
                    position: position,
                    lastMoveUci: lastMoveUci,
                    lastMoveSan: lastMoveSan,
                    detail: "Nhiễu kéo dài (\(stuckTicks))"
                )
            }
            pendingConfirmTargetBoardFen = targetBoardFen
            rejectionsSinceConfirmCandidate = 0
            return ReconciliationResult(
                outcome: .unchanged,
                position: position,
                lastMoveUci: lastMoveUci,
                lastMoveSan: lastMoveSan,
                detail: "Đang xác nhận nước đi…",
                plyCount: chosen.moves.count,
                wasFuzzy: true,
                needsSecondConfirmation: true
            )
        }

        return commitChosenNode(
            startPos: startPos,
            chosen: chosen,
            highlightedSquares: highlightedSquares,
            hlSet: hlSet,
            usedFuzzy: usedFuzzy
        )
    }

    func reconcileOccupancyAndColors(
        whiteMask: UInt64,
        blackMask: UInt64,
        highlightedSquares: (Int, Int)? = nil,
        singleHighlightSquare: Int? = nil,
        maxPlies: Int = 4,
        maxMismatches: Int = 1,
        allowFuzzyOrMultiPlyCommit: Bool = true
    ) -> ReconciliationResult {
        lock.lock()
        defer { lock.unlock() }

        let curW = position.whiteBitboard
        let curB = position.blackBitboard
        if whiteMask == curW && blackMask == curB {
            clearRejectionState()
            return ReconciliationResult(
                outcome: .unchanged,
                position: position,
                lastMoveUci: lastMoveUci,
                lastMoveSan: lastMoveSan
            )
        }

        let obsOcc = whiteMask | blackMask
        let obsMoverMask = position.whiteToMove ? whiteMask : blackMask

        let missingW = curW & ~whiteMask
        let missingB = curB & ~blackMask
        let addedW = whiteMask & ~curW
        let addedB = blackMask & ~curB
        if addedW == 0 && addedB == 0 {
            let mw = missingW.nonzeroBitCount
            let mb = missingB.nonzeroBitCount
            if ((1...2).contains(mw) && mb == 0) || ((1...2).contains(mb) && mw == 0) || (mw == 1 && mb == 1) {
                clearRejectionState()
                return ReconciliationResult(
                    outcome: .holdingPiece,
                    position: position,
                    lastMoveUci: lastMoveUci,
                    lastMoveSan: lastMoveSan,
                    detail: "Đang cầm quân — chờ thả quân…"
                )
            }
        }

        let hlSet: Set<Int> = highlightedSquares != nil ? [highlightedSquares!.0, highlightedSquares!.1] : []
        let depthLimit = max(1, min(4, maxPlies))
        var startPos = position
        var frontier = [SearchNode(pos: startPos, moves: [], diff: 64)]
        var bestExact: [SearchNode] = []
        var fallbackShorterExact: [SearchNode]? = nil
        var bestFuzzy: [SearchNode] = []
        var bestFuzzyDiff = Int.max

        let activeSideBitboardHighlightedLast: Bool = {
            guard let hl = highlightedSquares else { return false }
            let b1: UInt64 = UInt64(1) << UInt64(hl.0)
            let b2: UInt64 = UInt64(1) << UInt64(hl.1)
            let occ1 = (obsOcc & b1) != 0
            let occ2 = (obsOcc & b2) != 0
            if occ1 != occ2 {
                let dstBit = occ1 ? b1 : b2
                return (obsMoverMask & dstBit) != 0
            } else if !occ1 && !occ2 {
                if let castleSideWhite = inferLichessEmptyCastlingBitboardsMoverIsWhite(
                    whiteMask: whiteMask,
                    blackMask: blackMask,
                    hlSet: hlSet
                ) {
                    return castleSideWhite == position.whiteToMove
                }
                return false
            }
            return false
        }()

        for depth in 1...depthLimit {
            if depth == 3 && bestExact.isEmpty && fallbackShorterExact == nil && !activeSideBitboardHighlightedLast {
                if isQueuedPremoveBitboards(cur: position, whiteMask: whiteMask, blackMask: blackMask) {
                    clearRejectionState()
                    return ReconciliationResult(
                        outcome: .premoveQueued,
                        position: position,
                        lastMoveUci: lastMoveUci,
                        lastMoveSan: lastMoveSan,
                        detail: "Đã đặt Premove — chờ đối thủ đi…"
                    )
                }
            }

            let rem = depthLimit - depth
            var nextFrontier: [SearchNode] = []
            var depthExact: [SearchNode] = []
            for parent in frontier {
                for m in parent.pos.legalMoves() {
                    let movingPiece = parent.pos.pieceAt(m.from)
                    let isCastle = isCastlingMove(movingPiece: movingPiece, move: m)
                    let nextPos = parent.pos.applyMove(m)
                    let diff = (nextPos.whiteBitboard ^ whiteMask).nonzeroBitCount +
                        (nextPos.blackBitboard ^ blackMask).nonzeroBitCount
                    let node = SearchNode(
                        pos: nextPos,
                        moves: parent.moves + [m],
                        lastMovingPiece: movingPiece,
                        usedCastling: parent.usedCastling || isCastle,
                        diff: diff
                    )
                    if diff == 0 {
                        depthExact.append(node)
                    } else {
                        if diff <= maxMismatches && depth == 1 {
                            let fromVacated = (obsOcc & (UInt64(1) << UInt64(m.from))) == 0
                            let toOccupiedByMover = (obsMoverMask & (UInt64(1) << UInt64(m.to))) != 0
                            let countMatches = obsOcc.nonzeroBitCount == nextPos.occupiedBitboard.nonzeroBitCount
                            if fromVacated && toOccupiedByMover && countMatches {
                                if diff < bestFuzzyDiff {
                                    bestFuzzyDiff = diff
                                    bestFuzzy = [node]
                                } else if diff == bestFuzzyDiff {
                                    bestFuzzy.append(node)
                                }
                            }
                        }
                        if rem > 0 && diff <= 4 * rem && nextFrontier.count < 4000 {
                            nextFrontier.append(node)
                        }
                    }
                }
            }

            if depth == 1 && depthExact.isEmpty && (!hlSet.isEmpty || turnAmbiguousAfterSync) {
                if let oppResolved = tryResolveOppositeTurnOnePlyBitboards(
                    whiteMask: whiteMask,
                    blackMask: blackMask,
                    hlSet: hlSet
                ) {
                    return oppResolved
                }
            }

            if !depthExact.isEmpty {
                if !hlSet.isEmpty {
                    let hl = depthExact.filter { node in
                        guard let lm = node.moves.last else { return false }
                        return highlightMatchesMove(move: lm, movingPiece: node.lastMovingPiece, hlSet: hlSet)
                    }
                    if !hl.isEmpty {
                        bestExact = hl
                        break
                    } else if depth < depthLimit && !nextFrontier.isEmpty {
                        if fallbackShorterExact == nil { fallbackShorterExact = depthExact }
                        frontier = nextFrontier
                        continue
                    }
                } else if let shl = singleHighlightSquare, depthExact.count > 1 {
                    let single = depthExact.filter { node in
                        guard let lm = node.moves.last else { return false }
                        return lm.from == shl || lm.to == shl
                    }
                    if !single.isEmpty {
                        bestExact = single
                        break
                    }
                }
                bestExact = depthExact
                break
            }
            frontier = nextFrontier
            if frontier.isEmpty { break }
        }

        if bestExact.isEmpty, let shorter = fallbackShorterExact {
            bestExact = shorter
        }

        if bestExact.isEmpty {
            let inferredStart = position.withInferredHomeCastlingRights()
            if inferredStart.castlingMask != position.castlingMask {
                let castleBitboardMatches = searchCastlingFallbackBitboards(
                    inferredStart: inferredStart,
                    whiteMask: whiteMask,
                    blackMask: blackMask,
                    hlSet: hlSet,
                    singleHighlightSquare: singleHighlightSquare,
                    depthLimit: depthLimit
                )
                if !castleBitboardMatches.isEmpty {
                    startPos = inferredStart
                    bestExact = castleBitboardMatches
                }
            }
        }

        if bestExact.isEmpty && bestFuzzy.isEmpty &&
            isQueuedPremoveBitboards(cur: position, whiteMask: whiteMask, blackMask: blackMask) {
            clearRejectionState()
            return ReconciliationResult(
                outcome: .premoveQueued,
                position: position,
                lastMoveUci: lastMoveUci,
                lastMoveSan: lastMoveSan,
                detail: "Đã đặt Premove — chờ đối thủ đi…"
            )
        }

        let usedFuzzy = bestExact.isEmpty
        let chosenList = !bestExact.isEmpty ? bestExact : bestFuzzy
        if chosenList.isEmpty {
            recordRejection()
            return ReconciliationResult(
                outcome: .rejected,
                position: position,
                lastMoveUci: lastMoveUci,
                lastMoveSan: lastMoveSan
            )
        }

        // Collapse promotion siblings (q, r, b, n) on the exact same (from, to) sequence by preferring Queen "q"
        let collapsedPromotions = collapseBitboardPromotionCandidates(chosenList)
        var uniqueKeys: [String] = []
        var uniqueMap: [String: SearchNode] = [:]
        for n in collapsedPromotions {
            let k = "\(n.pos.boardFen())|\(n.pos.whiteToMove)"
            if uniqueMap[k] == nil {
                uniqueKeys.append(k)
                uniqueMap[k] = n
            }
        }
        if uniqueKeys.count > 1 {
            recordRejection()
            return ReconciliationResult(
                outcome: .ambiguous,
                position: position,
                lastMoveUci: lastMoveUci,
                lastMoveSan: lastMoveSan
            )
        }

        let chosen = uniqueMap[uniqueKeys[0]]!
        let targetBoardFen = chosen.pos.boardFen()
        let confirmedByTarget = (pendingConfirmTargetBoardFen != nil && pendingConfirmTargetBoardFen == targetBoardFen)

        if usedFuzzy && !allowFuzzyOrMultiPlyCommit && !confirmedByTarget {
            unconfirmedWobbleStreak += 1
            if unconfirmedWobbleStreak >= 6 {
                pendingConfirmTargetBoardFen = nil
                unconfirmedWobbleStreak = 0
                recordRejection()
                return ReconciliationResult(
                    outcome: .rejected,
                    position: position,
                    lastMoveUci: lastMoveUci,
                    lastMoveSan: lastMoveSan
                )
            }
            pendingConfirmTargetBoardFen = targetBoardFen
            rejectionsSinceConfirmCandidate = 0
            return ReconciliationResult(
                outcome: .unchanged,
                position: position,
                lastMoveUci: lastMoveUci,
                lastMoveSan: lastMoveSan,
                plyCount: chosen.moves.count,
                wasFuzzy: true,
                needsSecondConfirmation: true
            )
        }

        return commitChosenNode(
            startPos: startPos,
            chosen: chosen,
            highlightedSquares: highlightedSquares,
            hlSet: hlSet,
            usedFuzzy: usedFuzzy
        )
    }

    private func commitChosenNode(
        startPos: ChessPosition,
        chosen: SearchNode,
        highlightedSquares: (Int, Int)?,
        hlSet: Set<Int>,
        usedFuzzy: Bool
    ) -> ReconciliationResult {
        let originalCastlingMask = position.castlingMask
        var cur = startPos
        var lastSan = ""
        var whiteCastled = false
        var blackCastled = false
        for mv in chosen.moves {
            let movingPiece = cur.pieceAt(mv.from)
            if isCastlingMove(movingPiece: movingPiece, move: mv) {
                if movingPiece == "K" { whiteCastled = true }
                if movingPiece == "k" { blackCastled = true }
            }
            lastSan = cur.toSan(mv)
            cur = cur.applyMove(mv)
        }

        // Ensure fallback home-castling inference never re-grants lost castling rights to a side that didn't castle
        if startPos.castlingMask != originalCastlingMask {
            var allowedMask = originalCastlingMask
            if whiteCastled { allowedMask |= (ChessPosition.castleWK | ChessPosition.castleWQ) }
            if blackCastled { allowedMask |= (ChessPosition.castleBK | ChessPosition.castleBQ) }
            let cleanCastleMask = cur.castlingMask & allowedMask
            if cleanCastleMask != cur.castlingMask {
                cur = rebuildWithCastlingMask(pos: cur, castlingMask: cleanCastleMask)
            }
        }

        position = cur
        lastMoveUci = chosen.moves.last?.uci()
        lastMoveSan = lastSan
        turnAmbiguousAfterSync = false
        clearRejectionState()

        // Fix #10 (fallbackShorterMatches out-of-order 2-ply swallow):
        // If a 2-ply [m1, m2] match committed where highlightedSquares clearly belongs to m1
        // (empty m1.from + m1's piece color still sitting on m1.to, while m2 moved a different piece and is NOT highlighted),
        // repair position.whiteToMove via correctTurnFromHighlight so we are never left inverted on "Chờ đối thủ"!
        if chosen.moves.count == 2, let hl = highlightedSquares {
            let m1 = chosen.moves[0]
            let m2 = chosen.moves[1]
            let m1MovingPiece = startPos.pieceAt(m1.from)
            let m1IsWhite = startPos.whiteToMove
            let afterM1 = startPos.applyMove(m1)
            let m2MovingPiece = afterM1.pieceAt(m2.from)
            let m1MatchesHl = highlightMatchesMove(move: m1, movingPiece: m1MovingPiece, hlSet: hlSet)
            let m2MatchesHl = highlightMatchesMove(move: m2, movingPiece: m2MovingPiece, hlSet: hlSet)
            let m1OriginEmpty = position.pieceAt(m1.from) == "."
            let m1DestPiece = position.pieceAt(m1.to)
            let m1ColorStillOnDest = m1DestPiece != "." && m1DestPiece.isUppercase == m1IsWhite
            let m2MovedDifferentPiece = m2.from != m1.to && m2.to != m1.to
            if m1MatchesHl && !m2MatchesHl && m1OriginEmpty && m1ColorStillOnDest && m2MovedDifferentPiece {
                if correctTurnFromHighlightUnlocked(hl, singleHighlightSquare: nil) {
                    let reorderedAfterM2 = startPos.withTurn(!m1IsWhite).applyMove(m2)
                    if let m1InOrder = reorderedAfterM2.parseUciMove(m1.uci()) {
                        lastMoveUci = m1InOrder.uci()
                        lastMoveSan = reorderedAfterM2.toSan(m1InOrder)
                    }
                }
            }
        }

        return ReconciliationResult(
            outcome: .advanced,
            position: position,
            lastMoveUci: lastMoveUci,
            lastMoveSan: lastMoveSan,
            plyCount: chosen.moves.count,
            wasFuzzy: usedFuzzy
        )
    }

    private func tryResolveOppositeTurnOnePly(
        targetSig: [UInt64],
        hlSet: Set<Int>
    ) -> ReconciliationResult? {
        let oppTurn = !position.whiteToMove
        let oppBase = position.withTurn(oppTurn)
        guard oppBase.isValid() else { return nil }

        var candidates: [(ChessPosition, ChessPosition.Move)] = []
        for m in oppBase.legalMoves() {
            let after = oppBase.applyMove(m)
            if placementTuple(after) == targetSig {
                candidates.append((oppBase, m))
            }
        }
        if candidates.isEmpty {
            let oppInferred = position.withInferredHomeCastlingRights().withTurn(oppTurn)
            if oppInferred.castlingMask != oppBase.castlingMask && oppInferred.isValid() {
                for m in oppInferred.legalMoves() {
                    let movingPiece = oppInferred.pieceAt(m.from)
                    if !isCastlingMove(movingPiece: movingPiece, move: m) { continue }
                    let after = oppInferred.applyMove(m)
                    if placementTuple(after) == targetSig {
                        candidates.append((oppInferred, m))
                    }
                }
            }
        }
        if candidates.isEmpty { return nil }

        if !hlSet.isEmpty {
            let hlMatched = candidates.filter { start, mv in
                highlightMatchesMove(move: mv, movingPiece: start.pieceAt(mv.from), hlSet: hlSet)
            }
            var uniqueHlKeys: [String] = []
            var uniqueHlMap: [String: (ChessPosition, ChessPosition.Move)] = [:]
            for pair in hlMatched {
                let after = pair.0.applyMove(pair.1)
                let key = after.boardFen()
                if uniqueHlMap[key] == nil {
                    uniqueHlKeys.append(key)
                    uniqueHlMap[key] = pair
                }
            }
            if uniqueHlKeys.count == 1, let (start, mv) = uniqueHlMap[uniqueHlKeys[0]] {
                let movingPiece = start.pieceAt(mv.from)
                let node = SearchNode(
                    pos: start.applyMove(mv),
                    moves: [mv],
                    lastMovingPiece: movingPiece,
                    usedCastling: isCastlingMove(movingPiece: movingPiece, move: mv)
                )
                return commitChosenNode(startPos: start, chosen: node, highlightedSquares: nil, hlSet: [], usedFuzzy: false)
            }
        }

        if turnAmbiguousAfterSync {
            var uniqueOppKeys: [String] = []
            var uniqueOppMap: [String: (ChessPosition, ChessPosition.Move)] = [:]
            for pair in candidates {
                let after = pair.0.applyMove(pair.1)
                let key = after.boardFen()
                if uniqueOppMap[key] == nil {
                    uniqueOppKeys.append(key)
                    uniqueOppMap[key] = pair
                }
            }
            if uniqueOppKeys.count == 1, let (start, mv) = uniqueOppMap[uniqueOppKeys[0]] {
                let movingPiece = start.pieceAt(mv.from)
                let node = SearchNode(
                    pos: start.applyMove(mv),
                    moves: [mv],
                    lastMovingPiece: movingPiece,
                    usedCastling: isCastlingMove(movingPiece: movingPiece, move: mv)
                )
                return commitChosenNode(startPos: start, chosen: node, highlightedSquares: nil, hlSet: [], usedFuzzy: false)
            }
        }
        return nil
    }

    private func tryResolveOppositeTurnOnePlyBitboards(
        whiteMask: UInt64,
        blackMask: UInt64,
        hlSet: Set<Int>
    ) -> ReconciliationResult? {
        let oppTurn = !position.whiteToMove
        let oppBase = position.withTurn(oppTurn)
        guard oppBase.isValid() else { return nil }

        var rawNodes: [(ChessPosition, SearchNode)] = []
        for m in oppBase.legalMoves() {
            let movingPiece = oppBase.pieceAt(m.from)
            let after = oppBase.applyMove(m)
            if after.whiteBitboard == whiteMask && after.blackBitboard == blackMask {
                rawNodes.append((
                    oppBase,
                    SearchNode(
                        pos: after,
                        moves: [m],
                        lastMovingPiece: movingPiece,
                        usedCastling: isCastlingMove(movingPiece: movingPiece, move: m)
                    )
                ))
            }
        }
        if rawNodes.isEmpty {
            let oppInferred = position.withInferredHomeCastlingRights().withTurn(oppTurn)
            if oppInferred.castlingMask != oppBase.castlingMask && oppInferred.isValid() {
                for m in oppInferred.legalMoves() {
                    let movingPiece = oppInferred.pieceAt(m.from)
                    if !isCastlingMove(movingPiece: movingPiece, move: m) { continue }
                    let after = oppInferred.applyMove(m)
                    if after.whiteBitboard == whiteMask && after.blackBitboard == blackMask {
                        rawNodes.append((
                            oppInferred,
                            SearchNode(
                                pos: after,
                                moves: [m],
                                lastMovingPiece: movingPiece,
                                usedCastling: true
                            )
                        ))
                    }
                }
            }
        }
        if rawNodes.isEmpty { return nil }

        if !hlSet.isEmpty {
            let hlPairs = rawNodes.filter { _, node in
                guard let firstMv = node.moves.first else { return false }
                return highlightMatchesMove(move: firstMv, movingPiece: node.lastMovingPiece, hlSet: hlSet)
            }
            let collapsed = collapsePairedPromotionCandidates(hlPairs)
            if collapsed.count == 1 {
                let (start, node) = collapsed[0]
                return commitChosenNode(startPos: start, chosen: node, highlightedSquares: nil, hlSet: [], usedFuzzy: false)
            }
        }

        if turnAmbiguousAfterSync {
            let collapsed = collapsePairedPromotionCandidates(rawNodes)
            if collapsed.count == 1 {
                let (start, node) = collapsed[0]
                return commitChosenNode(startPos: start, chosen: node, highlightedSquares: nil, hlSet: [], usedFuzzy: false)
            }
        }
        return nil
    }

    private func searchCastlingFallbackExact(
        inferredStart: ChessPosition,
        targetSig: [UInt64],
        targetWhiteBb: UInt64,
        targetBlackBb: UInt64,
        hlSet: Set<Int>,
        singleHighlightSquare: Int?,
        depthLimit: Int
    ) -> [SearchNode] {
        var frontier = [SearchNode(pos: inferredStart, moves: [])]
        var fallbackShorter: [SearchNode]? = nil
        for depth in 1...depthLimit {
            let rem = depthLimit - depth
            var nextFrontier: [SearchNode] = []
            var depthCastleMatches: [SearchNode] = []
            for parent in frontier {
                for m in parent.pos.legalMoves() {
                    let movingPiece = parent.pos.pieceAt(m.from)
                    let isCastle = isCastlingMove(movingPiece: movingPiece, move: m)
                    let nextPos = parent.pos.applyMove(m)
                    let usedCastle = parent.usedCastling || isCastle
                    let item = SearchNode(
                        pos: nextPos,
                        moves: parent.moves + [m],
                        lastMovingPiece: movingPiece,
                        usedCastling: usedCastle
                    )
                    let armyDiff = (nextPos.whiteBitboard ^ targetWhiteBb).nonzeroBitCount +
                        (nextPos.blackBitboard ^ targetBlackBb).nonzeroBitCount
                    if usedCastle && armyDiff == 0 && placementTuple(nextPos) == targetSig {
                        depthCastleMatches.append(item)
                    } else if rem > 0 && armyDiff <= 4 * rem && nextFrontier.count < 4500 {
                        nextFrontier.append(item)
                    }
                }
            }
            if !depthCastleMatches.isEmpty {
                if !hlSet.isEmpty {
                    let hl = depthCastleMatches.filter { node in
                        guard let lm = node.moves.last else { return false }
                        return highlightMatchesMove(move: lm, movingPiece: node.lastMovingPiece, hlSet: hlSet)
                    }
                    if !hl.isEmpty { return hl }
                    if depth < depthLimit && !nextFrontier.isEmpty {
                        if fallbackShorter == nil { fallbackShorter = depthCastleMatches }
                        frontier = nextFrontier
                        continue
                    }
                } else if let shl = singleHighlightSquare, depthCastleMatches.count > 1 {
                    let single = depthCastleMatches.filter { node in
                        guard let lm = node.moves.last else { return false }
                        return lm.from == shl || lm.to == shl
                    }
                    if !single.isEmpty { return single }
                }
                return depthCastleMatches
            }
            frontier = nextFrontier
            if frontier.isEmpty { break }
        }
        return fallbackShorter ?? []
    }

    private func searchCastlingFallbackBitboards(
        inferredStart: ChessPosition,
        whiteMask: UInt64,
        blackMask: UInt64,
        hlSet: Set<Int>,
        singleHighlightSquare: Int?,
        depthLimit: Int
    ) -> [SearchNode] {
        var frontier = [SearchNode(pos: inferredStart, moves: [], diff: 64)]
        var fallbackShorter: [SearchNode]? = nil
        for depth in 1...depthLimit {
            let rem = depthLimit - depth
            var nextFrontier: [SearchNode] = []
            var depthCastleMatches: [SearchNode] = []
            for parent in frontier {
                for m in parent.pos.legalMoves() {
                    let movingPiece = parent.pos.pieceAt(m.from)
                    let isCastle = isCastlingMove(movingPiece: movingPiece, move: m)
                    let nextPos = parent.pos.applyMove(m)
                    let usedCastle = parent.usedCastling || isCastle
                    let diff = (nextPos.whiteBitboard ^ whiteMask).nonzeroBitCount +
                        (nextPos.blackBitboard ^ blackMask).nonzeroBitCount
                    let item = SearchNode(
                        pos: nextPos,
                        moves: parent.moves + [m],
                        lastMovingPiece: movingPiece,
                        usedCastling: usedCastle,
                        diff: diff
                    )
                    if usedCastle && diff == 0 {
                        depthCastleMatches.append(item)
                    } else if rem > 0 && diff <= 4 * rem && nextFrontier.count < 4000 {
                        nextFrontier.append(item)
                    }
                }
            }
            if !depthCastleMatches.isEmpty {
                if !hlSet.isEmpty {
                    let hl = depthCastleMatches.filter { node in
                        guard let lm = node.moves.last else { return false }
                        return highlightMatchesMove(move: lm, movingPiece: node.lastMovingPiece, hlSet: hlSet)
                    }
                    if !hl.isEmpty { return hl }
                    if depth < depthLimit && !nextFrontier.isEmpty {
                        if fallbackShorter == nil { fallbackShorter = depthCastleMatches }
                        frontier = nextFrontier
                        continue
                    }
                } else if let shl = singleHighlightSquare, depthCastleMatches.count > 1 {
                    let single = depthCastleMatches.filter { node in
                        guard let lm = node.moves.last else { return false }
                        return lm.from == shl || lm.to == shl
                    }
                    if !single.isEmpty { return single }
                }
                return depthCastleMatches
            }
            frontier = nextFrontier
            if frontier.isEmpty { break }
        }
        return fallbackShorter ?? []
    }

    private func collapseBitboardPromotionCandidates(_ nodes: [SearchNode]) -> [SearchNode] {
        if nodes.count <= 1 { return nodes }
        var coordOrder: [[Int]] = []
        var byCoordPath: [[Int]: [SearchNode]] = [:]
        for n in nodes {
            let coordKey = n.moves.map { ($0.from << 6) | $0.to }
            if byCoordPath[coordKey] == nil {
                coordOrder.append(coordKey)
                byCoordPath[coordKey] = [n]
            } else {
                byCoordPath[coordKey]?.append(n)
            }
        }
        var collapsed: [SearchNode] = []
        collapsed.reserveCapacity(coordOrder.count)
        for key in coordOrder {
            guard let group = byCoordPath[key], !group.isEmpty else { continue }
            let preferred = group.first { cand in
                cand.moves.allSatisfy { $0.promotion == "\0" || $0.promotion == "q" }
            } ?? group[0]
            collapsed.append(preferred)
        }
        return collapsed
    }

    private func collapsePairedPromotionCandidates(
        _ pairs: [(ChessPosition, SearchNode)]
    ) -> [(ChessPosition, SearchNode)] {
        if pairs.count <= 1 { return pairs }
        var coordOrder: [[Int]] = []
        var byCoordPath: [[Int]: [(ChessPosition, SearchNode)]] = [:]
        for p in pairs {
            let coordKey = p.1.moves.map { ($0.from << 6) | $0.to }
            if byCoordPath[coordKey] == nil {
                coordOrder.append(coordKey)
                byCoordPath[coordKey] = [p]
            } else {
                byCoordPath[coordKey]?.append(p)
            }
        }
        var dedupKeys: [String] = []
        var dedupMap: [String: (ChessPosition, SearchNode)] = [:]
        for key in coordOrder {
            guard let group = byCoordPath[key], !group.isEmpty else { continue }
            let preferred = group.first { _, cand in
                cand.moves.allSatisfy { $0.promotion == "\0" || $0.promotion == "q" }
            } ?? group[0]
            let fenKey = "\(preferred.1.pos.boardFen())|\(preferred.1.pos.whiteToMove)"
            if dedupMap[fenKey] == nil {
                dedupKeys.append(fenKey)
                dedupMap[fenKey] = preferred
            }
        }
        return dedupKeys.compactMap { dedupMap[$0] }
    }

    @discardableResult
    func correctTurnFromHighlight(_ highlightedSquares: (Int, Int)?, singleHighlightSquare: Int? = nil) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return correctTurnFromHighlightUnlocked(highlightedSquares, singleHighlightSquare: singleHighlightSquare)
    }

    @discardableResult
    private func correctTurnFromHighlightUnlocked(
        _ highlightedSquares: (Int, Int)?,
        singleHighlightSquare: Int?
    ) -> Bool {
        var expectedWhiteToMove: Bool? = nil
        var inferredUci: String? = nil
        var epName = "-"
        var clearWhiteCastle = false
        var clearBlackCastle = false

        if let hl = highlightedSquares {
            let s1 = hl.0
            let s2 = hl.1
            if s1 >= 0 && s1 < 64 && s2 >= 0 && s2 < 64 && s1 != s2 {
                let p1 = position.pieceAt(s1)
                let p2 = position.pieceAt(s2)
                if p1 == "." && p2 == "." {
                    let pairSet: Set<Int> = [s1, s2]
                    if pairSet == Set([60, 63]) && position.pieceAt(62) == "k" && position.pieceAt(61) == "r" {
                        expectedWhiteToMove = true
                        inferredUci = "e8g8"
                        clearBlackCastle = true
                    } else if pairSet == Set([60, 56]) && position.pieceAt(58) == "k" && position.pieceAt(59) == "r" {
                        expectedWhiteToMove = true
                        inferredUci = "e8c8"
                        clearBlackCastle = true
                    } else if pairSet == Set([4, 7]) && position.pieceAt(6) == "K" && position.pieceAt(5) == "R" {
                        expectedWhiteToMove = false
                        inferredUci = "e1g1"
                        clearWhiteCastle = true
                    } else if pairSet == Set([4, 0]) && position.pieceAt(2) == "K" && position.pieceAt(3) == "R" {
                        expectedWhiteToMove = false
                        inferredUci = "e1c1"
                        clearWhiteCastle = true
                    }
                } else if (p1 == ".") != (p2 == ".") {
                    let src = (p1 == ".") ? s1 : s2
                    let dst = (p1 == ".") ? s2 : s1
                    let movedPiece = position.pieceAt(dst)
                    if position.matchesMoveGeometry(piece: movedPiece, from: src, to: dst) {
                        expectedWhiteToMove = !movedPiece.isUppercase
                        inferredUci = "\(ChessPosition.squareName(src))\(ChessPosition.squareName(dst))"
                        if movedPiece == "K" { clearWhiteCastle = true }
                        if movedPiece == "k" { clearBlackCastle = true }
                        if movedPiece.lowercased() == "p" && (src & 7) == (dst & 7) && abs((src >> 3) - (dst >> 3)) == 2 {
                            epName = ChessPosition.squareName((src + dst) >> 1)
                        }
                    }
                }
            }
        }

        if expectedWhiteToMove == nil, let shl = singleHighlightSquare, shl >= 0 && shl < 64 {
            if position.pieceAt(shl) == "." {
                var whiteCandidateDst = -1
                var whiteCount = 0
                var blackCandidateDst = -1
                var blackCount = 0
                for dst in 0..<64 {
                    let piece = position.pieceAt(dst)
                    if piece == "." { continue }
                    if position.matchesMoveGeometry(piece: piece, from: shl, to: dst) {
                        if piece.isUppercase {
                            whiteCount += 1
                            whiteCandidateDst = dst
                        } else {
                            blackCount += 1
                            blackCandidateDst = dst
                        }
                    }
                }
                if whiteCount > 0 && blackCount == 0 {
                    expectedWhiteToMove = false
                    if whiteCount == 1 {
                        inferredUci = "\(ChessPosition.squareName(shl))\(ChessPosition.squareName(whiteCandidateDst))"
                    }
                } else if blackCount > 0 && whiteCount == 0 {
                    expectedWhiteToMove = true
                    if blackCount == 1 {
                        inferredUci = "\(ChessPosition.squareName(shl))\(ChessPosition.squareName(blackCandidateDst))"
                    }
                }
            }
        }

        guard let nextTurn = expectedWhiteToMove else { return false }
        if nextTurn == position.whiteToMove {
            turnAmbiguousAfterSync = false
            return false
        }

        var nextCastleMask = position.castlingMask
        if clearWhiteCastle { nextCastleMask &= ~(ChessPosition.castleWK | ChessPosition.castleWQ) }
        if clearBlackCastle { nextCastleMask &= ~(ChessPosition.castleBK | ChessPosition.castleBQ) }

        let turnChar = nextTurn ? "w" : "b"
        let castleStr = formatCastlingMask(nextCastleMask)
        let bfen = position.boardFen()
        var repaired = ChessPosition.fromFen("\(bfen) \(turnChar) \(castleStr) \(epName) 0 \(position.fullmoveNumber)")
        if repaired == nil || !(repaired!.isValid()) {
            repaired = ChessPosition.fromFen("\(bfen) \(turnChar) \(castleStr) - 0 \(position.fullmoveNumber)")
        }
        guard let valid = repaired, valid.isValid() else { return false }

        position = valid
        if let uci = inferredUci {
            lastMoveUci = uci
        }
        lastMoveSan = nil
        turnAmbiguousAfterSync = false
        clearRejectionState()
        return true
    }

    func shouldAutoResync(observedBoardFen: String, isPlausible: Bool, nowSec: TimeInterval) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        if !isPlausible {
            lastRejectedBoardFen = nil
            sameRejectedCount = 0
            sameRejectedSinceSec = 0
            return false
        }
        if observedBoardFen != lastRejectedBoardFen {
            lastRejectedBoardFen = observedBoardFen
            sameRejectedCount = 1
            sameRejectedSinceSec = nowSec
            return false
        }
        sameRejectedCount += 1
        return sameRejectedCount >= 16 && (nowSec - sameRejectedSinceSec) >= 1.25
    }

    @discardableResult
    func resyncPiecePlacement(
        boardFen: String,
        whiteToMove: Bool,
        lastMove: String? = nil,
        turnAmbiguous: Bool = false
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard let observed = ChessPosition.fromFen("\(boardFen) w - - 0 1") else { return false }
        let castleStr = ChessPosition.inferHomeCastlingFen(observed.board)
        let totalPieces = observed.occupiedBitboard.nonzeroBitCount
        let estimatedFullmove = (boardFen == ChessPosition.startingBoardFen)
            ? 1
            : max(2, 1 + (32 - totalPieces))

        for candidateTurn in [whiteToMove, !whiteToMove] {
            var epName = "-"
            if let lm = lastMove, lm.count >= 4 {
                let chars = Array(lm)
                let from = ChessPosition.parseSquare(String(chars[0...1]))
                let to = ChessPosition.parseSquare(String(chars[2...3]))
                if from >= 0 && to >= 0 {
                    let moved = observed.pieceAt(to)
                    if moved.lowercased() == "p" && moved.isUppercase != candidateTurn &&
                        (from & 7) == (to & 7) && abs((from >> 3) - (to >> 3)) == 2 {
                        epName = ChessPosition.squareName((from + to) >> 1)
                    }
                }
            }
            let turnChar = candidateTurn ? "w" : "b"
            var recovered = ChessPosition.fromFen("\(boardFen) \(turnChar) \(castleStr) \(epName) 0 \(estimatedFullmove)")
            if recovered == nil || !(recovered!.isValid()) {
                recovered = ChessPosition.fromFen("\(boardFen) \(turnChar) \(castleStr) - 0 \(estimatedFullmove)")
            }
            if recovered == nil || !(recovered!.isValid()) {
                recovered = ChessPosition.fromFen("\(boardFen) \(turnChar) - - 0 \(estimatedFullmove)")
            }
            if let valid = recovered, valid.isValid() {
                position = valid
                lastMoveUci = lastMove
                lastMoveSan = nil
                turnAmbiguousAfterSync = (candidateTurn == whiteToMove) &&
                    turnAmbiguous &&
                    !valid.isInCheck(white: true) &&
                    !valid.isInCheck(white: false)
                clearRejectionState()
                return true
            }
        }
        return false
    }

    private func isCastlingMove(movingPiece: Character, move: ChessPosition.Move) -> Bool {
        return (movingPiece == "K" || movingPiece == "k") && abs((move.to & 7) - (move.from & 7)) == 2
    }

    private func highlightMatchesMove(
        move: ChessPosition.Move,
        movingPiece: Character,
        hlSet: Set<Int>
    ) -> Bool {
        guard hlSet.count == 2 else { return false }
        if hlSet.contains(move.from) && hlSet.contains(move.to) { return true }
        switch movingPiece {
        case "K":
            return (move.from == 4 && move.to == 6 && hlSet == Set([4, 7])) ||
                (move.from == 4 && move.to == 2 && hlSet == Set([4, 0]))
        case "k":
            return (move.from == 60 && move.to == 62 && hlSet == Set([60, 63])) ||
                (move.from == 60 && move.to == 58 && hlSet == Set([60, 56]))
        default:
            return false
        }
    }

    private func inferLichessEmptyCastlingMoverIsWhite(obs: ChessPosition, hlSet: Set<Int>) -> Bool? {
        guard hlSet.count == 2 else { return nil }
        if hlSet == Set([4, 7]) && obs.pieceAt(6) == "K" && obs.pieceAt(5) == "R" { return true }
        if hlSet == Set([4, 0]) && obs.pieceAt(2) == "K" && obs.pieceAt(3) == "R" { return true }
        if hlSet == Set([60, 63]) && obs.pieceAt(62) == "k" && obs.pieceAt(61) == "r" { return false }
        if hlSet == Set([60, 56]) && obs.pieceAt(58) == "k" && obs.pieceAt(59) == "r" { return false }
        return nil
    }

    private func inferLichessEmptyCastlingBitboardsMoverIsWhite(
        whiteMask: UInt64,
        blackMask: UInt64,
        hlSet: Set<Int>
    ) -> Bool? {
        guard hlSet.count == 2 else { return nil }
        let wOO: UInt64 = (UInt64(1) << 5) | (UInt64(1) << 6)
        let wOOO: UInt64 = (UInt64(1) << 2) | (UInt64(1) << 3)
        let bOO: UInt64 = (UInt64(1) << 61) | (UInt64(1) << 62)
        let bOOO: UInt64 = (UInt64(1) << 58) | (UInt64(1) << 59)
        if hlSet == Set([4, 7]) && (whiteMask & wOO) == wOO { return true }
        if hlSet == Set([4, 0]) && (whiteMask & wOOO) == wOOO { return true }
        if hlSet == Set([60, 63]) && (blackMask & bOO) == bOO { return false }
        if hlSet == Set([60, 56]) && (blackMask & bOOO) == bOOO { return false }
        return nil
    }

    private func formatCastlingMask(_ mask: Int) -> String {
        if mask == 0 { return "-" }
        var out = ""
        if (mask & ChessPosition.castleWK) != 0 { out.append("K") }
        if (mask & ChessPosition.castleWQ) != 0 { out.append("Q") }
        if (mask & ChessPosition.castleBK) != 0 { out.append("k") }
        if (mask & ChessPosition.castleBQ) != 0 { out.append("q") }
        return out.isEmpty ? "-" : out
    }

    private func rebuildWithCastlingMask(pos: ChessPosition, castlingMask: Int) -> ChessPosition {
        let turnChar = pos.whiteToMove ? "w" : "b"
        let castleStr = formatCastlingMask(castlingMask)
        let ep = (pos.epSquare >= 0 && pos.epSquare < 64) ? ChessPosition.squareName(pos.epSquare) : "-"
        return ChessPosition.fromFen(
            "\(pos.boardFen()) \(turnChar) \(castleStr) \(ep) \(pos.halfmoveClock) \(pos.fullmoveNumber)"
        ) ?? pos
    }

    private func isFingerHoldingOrOccluding(
        cur: ChessPosition,
        obs: ChessPosition,
        obsWhiteMask: UInt64,
        obsBlackMask: UInt64
    ) -> Bool {
        let hasBb = (obsWhiteMask | obsBlackMask) != 0
        let obsW = hasBb ? obsWhiteMask : obs.whiteBitboard
        let obsB = hasBb ? obsBlackMask : obs.blackBitboard
        let curW = cur.whiteBitboard
        let curB = cur.blackBitboard

        let missingW = curW & ~obsW
        let missingB = curB & ~obsB
        let addedW = obsW & ~curW
        let addedB = obsB & ~curB

        if addedW == 0 && addedB == 0 {
            let mw = missingW.nonzeroBitCount
            let mb = missingB.nonzeroBitCount
            if ((1...2).contains(mw) && mb == 0) || ((1...2).contains(mb) && mw == 0) || (mw == 1 && mb == 1) {
                return true
            }
        }

        var missingWhiteBoard = 0
        var missingBlackBoard = 0
        var otherBoardDiffs = 0
        for sq in 0..<64 {
            let c = cur.pieceAt(sq)
            let o = obs.pieceAt(sq)
            if c == o { continue }
            if c != "." && o == "." {
                if c.isUppercase { missingWhiteBoard += 1 } else { missingBlackBoard += 1 }
            } else {
                otherBoardDiffs += 1
            }
        }
        if otherBoardDiffs == 0 &&
            (((1...2).contains(missingWhiteBoard) && missingBlackBoard == 0) ||
                ((1...2).contains(missingBlackBoard) && missingWhiteBoard == 0) ||
                (missingWhiteBoard == 1 && missingBlackBoard == 1)) {
            return true
        }
        return false
    }

    private func isQueuedPremovePreview(
        cur: ChessPosition,
        obs: ChessPosition,
        targetSig: [UInt64],
        obsWhiteMask: UInt64,
        obsBlackMask: UInt64
    ) -> Bool {
        let waitingSideWhite = !cur.whiteToMove
        let waitingStart = cur.withInferredHomeCastlingRights().withTurn(waitingSideWhite)
        for m in waitingStart.legalMoves() {
            let after = waitingStart.applyMove(m)
            if placementTuple(after) == targetSig {
                return true
            }
        }

        let dir = waitingSideWhite ? 1 : -1
        let pawnChar: Character = waitingSideWhite ? "P" : "p"
        for sq in 0..<64 where cur.pieceAt(sq) == pawnChar {
            let r = sq >> 3
            let f = sq & 7
            let nr = r + dir
            if nr < 0 || nr >= 8 { continue }
            for df in [-1, 1] {
                let nf = f + df
                if nf < 0 || nf >= 8 { continue }
                let dst = nr * 8 + nf
                if cur.pieceAt(dst) != "." { continue }
                let promo: Character = (nr == 0 || nr == 7) ? "q" : "\0"
                let after = waitingStart.applyMoveUnchecked(ChessPosition.Move(from: sq, to: dst, promotion: promo))
                if placementTuple(after) == targetSig {
                    return true
                }
            }
        }

        if (obsWhiteMask | obsBlackMask) != 0 &&
            isQueuedPremoveBitboards(cur: cur, whiteMask: obsWhiteMask, blackMask: obsBlackMask) {
            if boardDiff(cur, obs) <= 2 { return true }
        }
        return false
    }

    private func isQueuedPremoveBitboards(cur: ChessPosition, whiteMask: UInt64, blackMask: UInt64) -> Bool {
        let waitingSideWhite = !cur.whiteToMove
        let waitingStart = cur.withInferredHomeCastlingRights().withTurn(waitingSideWhite)
        for m in waitingStart.legalMoves() {
            let after = waitingStart.applyMove(m)
            if after.whiteBitboard == whiteMask && after.blackBitboard == blackMask {
                return true
            }
        }
        let dir = waitingSideWhite ? 1 : -1
        let pawnChar: Character = waitingSideWhite ? "P" : "p"
        for sq in 0..<64 where cur.pieceAt(sq) == pawnChar {
            let r = sq >> 3
            let f = sq & 7
            let nr = r + dir
            if nr < 0 || nr >= 8 { continue }
            for df in [-1, 1] {
                let nf = f + df
                if nf < 0 || nf >= 8 { continue }
                let dst = nr * 8 + nf
                if cur.pieceAt(dst) != "." { continue }
                let after = waitingStart.applyMoveUnchecked(ChessPosition.Move(from: sq, to: dst))
                if after.whiteBitboard == whiteMask && after.blackBitboard == blackMask {
                    return true
                }
            }
        }
        return false
    }

    private func boardDiff(_ a: ChessPosition, _ b: ChessPosition) -> Int {
        var d = 0
        for sq in 0..<64 where a.board[sq] != b.board[sq] { d += 1 }
        return d
    }

    private func placementTuple(_ p: ChessPosition) -> [UInt64] {
        return [
            p.pawnsBitboard, p.knightsBitboard, p.bishopsBitboard,
            p.rooksBitboard, p.queensBitboard, p.kingsBitboard,
            p.whiteBitboard, p.blackBitboard
        ]
    }
}
