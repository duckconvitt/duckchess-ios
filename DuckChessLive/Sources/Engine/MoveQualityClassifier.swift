import Foundation

/// Exact port of Desktop duckchess v1.2 move quality classification:
/// - Sacrificial Brilliant (!!) with depth >= 12 & decisive PV1-PV2 gap
/// - Best (★ / ✓) & Good (✓) tiers
/// - Forced-reply & all-replies-mate Premove finder
enum MoveQualityClassifier {
    private static let pieceValues: [String: Int] = [
        "p": 1, "n": 3, "b": 3, "r": 5, "q": 9, "k": 20
    ]

    static func scoreForSideToMove(pos: ChessPosition, eval: EvalScore?) -> Int? {
        guard let eval = eval else { return nil }
        let sign = pos.whiteToMove ? 1 : -1
        if eval.type == .mate {
            let relMate = eval.value * sign
            if relMate > 0 { return 100_000 - min(9_000, abs(relMate) * 100) }
            if relMate < 0 { return -100_000 + min(9_000, abs(relMate) * 100) }
            return 0
        }
        return eval.value * sign
    }

    static func classifyBestMoveQuality(pos: ChessPosition, lines: [EngineLine]) -> (MoveCategory, String?) {
        guard lines.count >= 2, !lines[0].move.isEmpty else { return (.best, nil) }
        let minDepth = min(lines[0].depth, lines[1].depth)
        guard minDepth >= 12 else { return (.best, nil) }
        guard let topScore = scoreForSideToMove(pos: pos, eval: lines[0].evaluation) else {
            return (.best, nil)
        }
        guard isSacrifice(pos: pos, moveUci: lines[0].move) else { return (.best, nil) }

        let bestNonSacAlt = lines.dropFirst()
            .filter { !$0.move.isEmpty && $0.evaluation != nil && !isSacrifice(pos: pos, moveUci: $0.move) }
            .max { a, b in
                (scoreForSideToMove(pos: pos, eval: a.evaluation) ?? Int.min) <
                    (scoreForSideToMove(pos: pos, eval: b.evaluation) ?? Int.min)
            }
        let compareLine = bestNonSacAlt ?? lines[1]
        guard let compareScore = scoreForSideToMove(pos: pos, eval: compareLine.evaluation) else {
            return (.best, nil)
        }

        if topScore >= 90_000 && compareScore < 90_000 {
            return (.brilliant, "Thí quân ép chiếu hết bắt buộc")
        }
        if topScore >= -15 && compareScore < 400 {
            if topScore >= 80 && (topScore - compareScore >= 60 || compareScore <= 30) {
                return (.brilliant, "Thí quân chính xác tạo ưu thế quyết định")
            }
            if topScore >= -15 && compareScore <= -150 {
                return (.brilliant, "Thí quân thiên tài cứu ván cờ")
            }
        }
        if topScore >= 400 && (topScore - compareScore) >= 220 {
            return (.brilliant, "Thí quân chính xác tạo ưu thế thắng lợi")
        }
        return (.best, nil)
    }

    static func buildMoveSuggestions(pos: ChessPosition, lines: [EngineLine]) -> [MoveSuggestion] {
        guard let first = lines.first, !first.move.isEmpty else { return [] }
        let (bestCategory, qualityReason) = classifyBestMoveQuality(pos: pos, lines: lines)
        let bestScore = scoreForSideToMove(pos: pos, eval: first.evaluation)

        var top: [MoveSuggestion] = []
        var good: [MoveSuggestion] = []
        var used = Set<String>()
        var hasBrilliant = bestCategory == .brilliant

        for (index, line) in lines.enumerated() {
            let move = line.move
            if move.isEmpty || used.contains(move) { continue }
            used.insert(move)

            let score = scoreForSideToMove(pos: pos, eval: line.evaluation)
            let loss: Int? = if index == 0 {
                0
            } else if let s = score, let bs = bestScore {
                max(0, bs - s)
            } else {
                nil
            }
            guard let validLoss = loss, validLoss <= 100 else { continue }

            let category: MoveCategory
            var reason: String? = nil

            if index == 0 && hasBrilliant {
                category = .brilliant
                reason = qualityReason
            } else if !hasBrilliant && top.count < 3 && index > 0 && validLoss <= 25 &&
                        (score ?? -999) >= 100 && (bestScore ?? 999) < 600 &&
                        line.depth >= 14 && isSacrifice(pos: pos, moveUci: move) && isForcingLine(pos: pos, pv: line.pv) {
                category = .brilliant
                reason = "Hy sinh buộc, gần như ngang nước máy tốt nhất"
                hasBrilliant = true
            } else if validLoss <= 20 && top.count < 3 {
                category = .best
            } else if validLoss > 0 && good.count < 3 {
                category = .good
            } else {
                continue
            }

            let item = MoveSuggestion(
                move: move,
                san: line.san,
                category: category,
                evaluation: line.evaluation,
                depth: line.depth,
                lossCp: validLoss,
                reason: reason
            )
            if category == .good { good.append(item) } else { top.append(item) }
        }
        return top + good
    }

    static func isSacrifice(pos: ChessPosition, moveUci: String) -> Bool {
        guard let move = pos.parseUciMove(moveUci) else { return false }
        let piece = pos.pieceAt(move.from)
        if piece == "." { return false }
        let kind = piece.lowercased()

        let moverIsWhite = pos.whiteToMove
        let captured = pos.pieceAt(move.to)
        let capturedValue: Int
        if captured != "." {
            capturedValue = pieceValues[captured.lowercased()] ?? 0
        } else if pos.isCapture(move) {
            capturedValue = 1
        } else {
            capturedValue = 0
        }
        let movedValue = pieceValues[kind] ?? 0

        let after = pos.applyMove(move)
        if after.isCheckmate() { return false }

        let replies = after.legalMoves()
        let directCandidate = kind != "p" && kind != "k" &&
            movedValue >= 3 && (movedValue - capturedValue >= 2 || capturedValue == 0)
        if directCandidate {
            for reply in replies {
                if reply.to != move.to || !after.isCapture(reply) { continue }
                let attacker = after.pieceAt(reply.from)
                let attackerVal = pieceValues[attacker.lowercased()] ?? 99
                if !after.isAttackedBy(move.to, byWhite: moverIsWhite) ||
                    (attackerVal < movedValue && movedValue - capturedValue - attackerVal >= -1) {
                    return true
                }
            }
        }

        for sq in 0..<64 {
            let victim = after.pieceAt(sq)
            if victim == "." || victim.isUppercase != moverIsWhite || sq == move.to || victim.lowercased() == "k" { continue }
            let victimValue = pieceValues[victim.lowercased()] ?? 0
            if victimValue < 3 || capturedValue >= victimValue - 1 { continue }

            let attacked = replies.contains { reply in
                if reply.to != sq || !after.isCapture(reply) { return false }
                if !after.isAttackedBy(sq, byWhite: moverIsWhite) { return true }
                let attacker = after.pieceAt(reply.from)
                let attackerVal = pieceValues[attacker.lowercased()] ?? 99
                return attackerVal <= victimValue - 2
            }
            if !attacked { continue }

            let savedBefore = pos.legalMoves().contains { alt in
                if alt == move { return false }
                let altAfter = pos.applyMove(alt)
                return !altAfter.legalMoves().contains { resp in resp.to == sq && altAfter.isCapture(resp) }
            }
            if savedBefore { return true }
        }
        return false
    }

    static func isForcingLine(pos: ChessPosition, pv: [String]) -> Bool {
        var cur = pos
        var forcing = 0
        for uci in pv.prefix(5) {
            guard let move = cur.parseUciMove(uci) else { break }
            if cur.givesCheck(move) || cur.isCapture(move) || move.promotion != "\0" {
                forcing += 1
            }
            cur = cur.applyMove(move)
        }
        return forcing >= 2
    }

    static func findMatingPremove(pos: ChessPosition) -> (String, String)? {
        let replies = pos.legalMoves()
        guard !replies.isEmpty else { return nil }
        var candidates: [ChessPosition.Move]? = nil
        for reply in replies {
            let after = pos.applyMove(reply)
            if after.isGameOver() { return nil }
            let pool = candidates ?? after.legalMoves()
            var mates: [ChessPosition.Move] = []
            for mv in pool {
                if candidates != nil && !after.isLegal(mv) { continue }
                if !after.givesCheck(mv) { continue }
                if after.applyMove(mv).isCheckmate() {
                    mates.append(mv)
                }
            }
            if mates.isEmpty { return nil }
            candidates = mates
        }
        guard let chosen = candidates?.first else { return nil }
        let sampleAfter = pos.applyMove(replies[0])
        return (chosen.uci(), "Premove \(sampleAfter.toSan(chosen)) · chiếu hết sau mọi nước đáp")
    }
}
