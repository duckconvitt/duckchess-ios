import Foundation

/// Pure-Swift tactical alpha-beta fallback used only if WASM engine has not finished booting or errors.
final class FallbackTacticalEngine {
    func analyze(pos: ChessPosition, movetimeMs: Int, multipv: Int) -> AnalysisSnapshot {
        let legal = pos.legalMoves()
        if legal.isEmpty {
            let eval = pos.isInCheck()
                ? EvalScore(type: .mate, value: pos.whiteToMove ? -1 : 1)
                : EvalScore(type: .cp, value: 0)
            return AnalysisSnapshot(fen: pos.toFen(), bestMove: nil, bestSan: nil, evaluation: eval, depth: 0, suggestions: [])
        }

        let deadline = Date().timeIntervalSince1970 + Double(max(100, min(1000, movetimeMs))) / 1000.0
        let depth = movetimeMs >= 600 ? 4 : 3
        var scored: [(ChessPosition.Move, Int)] = []
        scored.reserveCapacity(legal.count)
        let rootOrdered = legal.sorted { m1, m2 in
            scoreMoveOrder(pos, m1) > scoreMoveOrder(pos, m2)
        }

        for mv in rootOrdered {
            if Date().timeIntervalSince1970 > deadline && !scored.isEmpty { break }
            let next = pos.applyMove(mv)
            let s = -negamax(next, depth: depth - 1, alpha: -100_000, beta: 100_000, deadline: deadline)
            scored.append((mv, s))
        }
        scored.sort { $0.1 > $1.1 }

        let sign = pos.whiteToMove ? 1 : -1
        let lines = scored.prefix(max(1, min(4, multipv))).enumerated().map { idx, pair -> EngineLine in
            let whiteCp = pair.1 * sign
            let eval = abs(whiteCp) > 90_000
                ? EvalScore(type: .mate, value: whiteCp > 0 ? 1 : -1)
                : EvalScore(type: .cp, value: whiteCp)
            return EngineLine(
                rank: idx + 1,
                move: pair.0.uci(),
                san: pos.toSan(pair.0),
                evaluation: eval,
                depth: depth,
                pv: [pair.0.uci()]
            )
        }

        let suggestions = MoveQualityClassifier.buildMoveSuggestions(pos: pos, lines: lines)
        let best = lines.first
        return AnalysisSnapshot(
            fen: pos.toFen(),
            bestMove: best?.move,
            bestSan: best?.san,
            evaluation: best?.evaluation,
            depth: depth,
            suggestions: suggestions
        )
    }

    private func negamax(_ pos: ChessPosition, depth: Int, alpha alpha0: Int, beta: Int, deadline: TimeInterval) -> Int {
        if depth <= 0 || Date().timeIntervalSince1970 > deadline {
            return evaluate(pos)
        }
        let moves = pos.legalMoves()
        if moves.isEmpty {
            return pos.isInCheck() ? (-95_000 - depth) : 0
        }
        let ordered = moves.sorted { m1, m2 in
            scoreMoveOrder(pos, m1) > scoreMoveOrder(pos, m2)
        }
        var alpha = alpha0
        var best = -100_000
        for mv in ordered {
            let s = -negamax(pos.applyMove(mv), depth: depth - 1, alpha: -beta, beta: -alpha, deadline: deadline)
            if s > best { best = s }
            if s > alpha { alpha = s }
            if alpha >= beta { break }
        }
        return best
    }

    private func scoreMoveOrder(_ pos: ChessPosition, _ m: ChessPosition.Move) -> Int {
        let cap = pos.pieceAt(m.to)
        let capVal = cap != "." ? pieceVal(cap) : 0
        let promoVal = m.promotion != "\0" ? 800 : 0
        return capVal * 10 + promoVal
    }

    private func evaluate(_ pos: ChessPosition) -> Int {
        var whiteScore = 0
        for sq in 0..<64 {
            let ch = pos.board[sq]
            if ch == "." { continue }
            let v = pieceVal(ch)
            if ch.isUppercase { whiteScore += v } else { whiteScore -= v }
        }
        return pos.whiteToMove ? whiteScore : -whiteScore
    }

    private func pieceVal(_ ch: Character) -> Int {
        switch ch.lowercased() {
        case "p": return 100
        case "n": return 320
        case "b": return 330
        case "r": return 500
        case "q": return 900
        default: return 0
        }
    }
}
