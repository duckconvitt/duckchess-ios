import Foundation

/// Complete legal chess position & UInt64 bitboard representation.
/// Square index: sq = rank * 8 + file (a1=0, b1=1, ..., h8=63).
final class ChessPosition {
    struct Move: Equatable, Hashable {
        let from: Int
        let to: Int
        let promotion: Character

        init(from: Int, to: Int, promotion: Character = "\0") {
            self.from = from
            self.to = to
            self.promotion = promotion
        }

        func uci() -> String {
            let base = ChessPosition.squareName(from) + ChessPosition.squareName(to)
            return promotion != "\0" ? "\(base)\(promotion)" : base
        }
    }

    static let startingFen = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
    static let startingBoardFen = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR"

    static let castleWK = 1
    static let castleWQ = 2
    static let castleBK = 4
    static let castleBQ = 8

    private static let knightDeltas = [(-2, -1), (-2, 1), (-1, -2), (-1, 2), (1, -2), (1, 2), (2, -1), (2, 1)]
    private static let orthoDirs = [(-1, 0), (1, 0), (0, -1), (0, 1)]
    private static let diagDirs = [(-1, -1), (-1, 1), (1, -1), (1, 1)]

    let board: [Character]
    let whiteToMove: Bool
    let castlingMask: Int
    let epSquare: Int
    let halfmoveClock: Int
    let fullmoveNumber: Int

    let whiteBitboard: UInt64
    let blackBitboard: UInt64
    let occupiedBitboard: UInt64
    let pawnsBitboard: UInt64
    let knightsBitboard: UInt64
    let bishopsBitboard: UInt64
    let rooksBitboard: UInt64
    let queensBitboard: UInt64
    let kingsBitboard: UInt64

    init(
        board: [Character],
        whiteToMove: Bool,
        castlingMask: Int,
        epSquare: Int,
        halfmoveClock: Int,
        fullmoveNumber: Int
    ) {
        self.board = board
        self.whiteToMove = whiteToMove
        self.castlingMask = castlingMask
        self.epSquare = epSquare
        self.halfmoveClock = halfmoveClock
        self.fullmoveNumber = fullmoveNumber

        var w: UInt64 = 0
        var b: UInt64 = 0
        var p: UInt64 = 0
        var n: UInt64 = 0
        var bi: UInt64 = 0
        var r: UInt64 = 0
        var q: UInt64 = 0
        var k: UInt64 = 0

        for sq in 0..<64 {
            let ch = board[sq]
            if ch == "." { continue }
            let bit: UInt64 = 1 << UInt64(sq)
            if ch.isUppercase { w |= bit } else { b |= bit }
            switch ch.lowercased() {
            case "p": p |= bit
            case "n": n |= bit
            case "b": bi |= bit
            case "r": r |= bit
            case "q": q |= bit
            case "k": k |= bit
            default: break
            }
        }
        self.whiteBitboard = w
        self.blackBitboard = b
        self.occupiedBitboard = w | b
        self.pawnsBitboard = p
        self.knightsBitboard = n
        self.bishopsBitboard = bi
        self.rooksBitboard = r
        self.queensBitboard = q
        self.kingsBitboard = k
    }

    static func start() -> ChessPosition {
        return fromFen(startingFen)!
    }

    static func inferHomeCastlingMask(_ board: [Character]) -> Int {
        var mask = 0
        if board.count >= 64 {
            if board[4] == "K" {
                if board[7] == "R" { mask |= castleWK }
                if board[0] == "R" { mask |= castleWQ }
            }
            if board[60] == "k" {
                if board[63] == "r" { mask |= castleBK }
                if board[56] == "r" { mask |= castleBQ }
            }
        }
        return mask
    }

    static func inferHomeCastlingFen(_ board: [Character]) -> String {
        let mask = inferHomeCastlingMask(board)
        if mask == 0 { return "-" }
        var out = ""
        if (mask & castleWK) != 0 { out.append("K") }
        if (mask & castleWQ) != 0 { out.append("Q") }
        if (mask & castleBK) != 0 { out.append("k") }
        if (mask & castleBQ) != 0 { out.append("q") }
        return out
    }

    func withInferredHomeCastlingRights() -> ChessPosition {
        let inferred = castlingMask | ChessPosition.inferHomeCastlingMask(board)
        if inferred == castlingMask { return self }
        return ChessPosition(
            board: board,
            whiteToMove: whiteToMove,
            castlingMask: inferred,
            epSquare: epSquare,
            halfmoveClock: halfmoveClock,
            fullmoveNumber: fullmoveNumber
        )
    }

    func withTurn(_ newWhiteToMove: Bool) -> ChessPosition {
        if newWhiteToMove == whiteToMove { return self }
        return ChessPosition(
            board: board,
            whiteToMove: newWhiteToMove,
            castlingMask: castlingMask,
            epSquare: -1,
            halfmoveClock: halfmoveClock,
            fullmoveNumber: fullmoveNumber
        )
    }

    func isPlausiblePieceCounts() -> Bool {
        var wk = 0
        var bk = 0
        var wkSq = -1
        var bkSq = -1
        var wp = 0
        var bp = 0
        var wTotal = 0
        var bTotal = 0
        for sq in 0..<64 {
            let ch = board[sq]
            if ch == "." { continue }
            if ch.isUppercase { wTotal += 1 } else { bTotal += 1 }
            switch ch {
            case "K":
                wk += 1
                wkSq = sq
            case "k":
                bk += 1
                bkSq = sq
            case "P":
                let rank = sq >> 3
                if rank == 0 || rank == 7 { return false }
                wp += 1
            case "p":
                let rank = sq >> 3
                if rank == 0 || rank == 7 { return false }
                bp += 1
            default:
                break
            }
        }
        guard wk == 1 && bk == 1 && wp <= 8 && bp <= 8 && wTotal <= 16 && bTotal <= 16 else {
            return false
        }
        let kingChebyshevDist = max(abs((wkSq / 8) - (bkSq / 8)), abs((wkSq % 8) - (bkSq % 8)))
        return kingChebyshevDist >= 2
    }

    static func fromFen(_ fen: String) -> ChessPosition? {
        let parts = fen.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: { $0.isWhitespace })
        guard !parts.isEmpty else { return nil }
        var board = [Character](repeating: ".", count: 64)
        let ranks = parts[0].split(separator: "/")
        guard ranks.count == 8 else { return nil }

        let validPieces = Set("PNBRQKpnbrqk")
        for rIdx in 0..<8 {
            let rank = 7 - rIdx
            var file = 0
            for ch in ranks[rIdx] {
                if let digit = ch.wholeNumberValue, digit >= 1 && digit <= 8 {
                    file += digit
                } else if validPieces.contains(ch) {
                    if file >= 8 { return nil }
                    board[rank * 8 + file] = ch
                    file += 1
                } else {
                    return nil
                }
            }
            if file != 8 { return nil }
        }

        let whiteToMove = parts.count >= 2 ? parts[1] != "b" : true
        var castle = 0
        if parts.count >= 3 && parts[2] != "-" {
            for ch in parts[2] {
                switch ch {
                case "K": castle |= castleWK
                case "Q": castle |= castleWQ
                case "k": castle |= castleBK
                case "q": castle |= castleBQ
                default: break
                }
            }
        }
        let ep = (parts.count >= 4 && parts[3] != "-") ? parseSquare(String(parts[3])) : -1
        let half = parts.count >= 5 ? (Int(parts[4]) ?? 0) : 0
        let full = parts.count >= 6 ? max(1, Int(parts[5]) ?? 1) : 1

        return ChessPosition(
            board: board,
            whiteToMove: whiteToMove,
            castlingMask: castle,
            epSquare: ep,
            halfmoveClock: half,
            fullmoveNumber: full
        )
    }

    func pieceAt(_ sq: Int) -> Character {
        return board[sq]
    }

    func matchesMoveGeometry(piece: Character, from: Int, to: Int) -> Bool {
        return ChessPosition.matchesMoveGeometry(piece: piece, from: from, to: to, board: board)
    }

    func boardFen() -> String {
        var out = ""
        for rank in stride(from: 7, through: 0, by: -1) {
            var empty = 0
            for file in 0..<8 {
                let ch = board[rank * 8 + file]
                if ch == "." {
                    empty += 1
                } else {
                    if empty > 0 {
                        out.append(String(empty))
                        empty = 0
                    }
                    out.append(ch)
                }
            }
            if empty > 0 { out.append(String(empty)) }
            if rank > 0 { out.append("/") }
        }
        return out
    }

    func toFen() -> String {
        let turn = whiteToMove ? "w" : "b"
        var castle = ""
        if (castlingMask & ChessPosition.castleWK) != 0 { castle.append("K") }
        if (castlingMask & ChessPosition.castleWQ) != 0 { castle.append("Q") }
        if (castlingMask & ChessPosition.castleBK) != 0 { castle.append("k") }
        if (castlingMask & ChessPosition.castleBQ) != 0 { castle.append("q") }
        if castle.isEmpty { castle = "-" }
        let ep = (epSquare >= 0 && epSquare < 64) ? ChessPosition.squareName(epSquare) : "-"
        return "\(boardFen()) \(turn) \(castle) \(ep) \(halfmoveClock) \(fullmoveNumber)"
    }

    func posKey() -> String {
        return "\(boardFen()) \(whiteToMove ? "w" : "b")"
    }

    func kingSquare(white: Bool) -> Int {
        let target: Character = white ? "K" : "k"
        for sq in 0..<64 where board[sq] == target {
            return sq
        }
        return -1
    }

    func isAttackedBy(_ sq: Int, byWhite: Bool) -> Bool {
        let targetRank = sq >> 3
        let targetFile = sq & 7

        let enemyPawn: Character = byWhite ? "P" : "p"
        let pawnSourceRank = byWhite ? targetRank - 1 : targetRank + 1
        if pawnSourceRank >= 0 && pawnSourceRank < 8 {
            if targetFile - 1 >= 0 && board[pawnSourceRank * 8 + targetFile - 1] == enemyPawn { return true }
            if targetFile + 1 < 8 && board[pawnSourceRank * 8 + targetFile + 1] == enemyPawn { return true }
        }

        let enemyKnight: Character = byWhite ? "N" : "n"
        for d in ChessPosition.knightDeltas {
            let nr = targetRank + d.0
            let nf = targetFile + d.1
            if nr >= 0 && nr < 8 && nf >= 0 && nf < 8 && board[nr * 8 + nf] == enemyKnight { return true }
        }

        let enemyKing: Character = byWhite ? "K" : "k"
        for dr in -1...1 {
            for df in -1...1 {
                if dr == 0 && df == 0 { continue }
                let nr = targetRank + dr
                let nf = targetFile + df
                if nr >= 0 && nr < 8 && nf >= 0 && nf < 8 && board[nr * 8 + nf] == enemyKing { return true }
            }
        }

        let enemyRook: Character = byWhite ? "R" : "r"
        let enemyQueen: Character = byWhite ? "Q" : "q"
        for dir in ChessPosition.orthoDirs {
            var nr = targetRank + dir.0
            var nf = targetFile + dir.1
            while nr >= 0 && nr < 8 && nf >= 0 && nf < 8 {
                let ch = board[nr * 8 + nf]
                if ch != "." {
                    if ch == enemyRook || ch == enemyQueen { return true }
                    break
                }
                nr += dir.0
                nf += dir.1
            }
        }

        let enemyBishop: Character = byWhite ? "B" : "b"
        for dir in ChessPosition.diagDirs {
            var nr = targetRank + dir.0
            var nf = targetFile + dir.1
            while nr >= 0 && nr < 8 && nf >= 0 && nf < 8 {
                let ch = board[nr * 8 + nf]
                if ch != "." {
                    if ch == enemyBishop || ch == enemyQueen { return true }
                    break
                }
                nr += dir.0
                nf += dir.1
            }
        }
        return false
    }

    func isInCheck(white: Bool? = nil) -> Bool {
        let side = white ?? whiteToMove
        let kSq = kingSquare(white: side)
        return kSq >= 0 && isAttackedBy(kSq, byWhite: !side)
    }

    func isValid() -> Bool {
        var wk = 0
        var bk = 0
        for sq in 0..<64 {
            let ch = board[sq]
            if ch == "K" { wk += 1 }
            else if ch == "k" { bk += 1 }
            else if ch == "P" || ch == "p" {
                let rank = sq >> 3
                if rank == 0 || rank == 7 { return false }
            }
        }
        if wk != 1 || bk != 1 { return false }
        if isInCheck(white: !whiteToMove) { return false }
        return true
    }

    func legalMoves() -> [Move] {
        var pseudo: [Move] = []
        pseudo.reserveCapacity(48)

        for sq in 0..<64 {
            let ch = board[sq]
            if ch == "." { continue }
            let isW = ch.isUppercase
            if isW != whiteToMove { continue }
            let rank = sq >> 3
            let file = sq & 7

            switch ch.lowercased() {
            case "p":
                let dir = isW ? 1 : -1
                let startRank = isW ? 1 : 6
                let promoRank = isW ? 7 : 0
                let r1 = rank + dir
                if r1 >= 0 && r1 < 8 {
                    let fSq = r1 * 8 + file
                    if board[fSq] == "." {
                        if r1 == promoRank {
                            addPromotions(&pseudo, from: sq, to: fSq)
                        } else {
                            pseudo.append(Move(from: sq, to: fSq))
                            if rank == startRank {
                                let r2 = rank + 2 * dir
                                let fSq2 = r2 * 8 + file
                                if board[fSq2] == "." {
                                    pseudo.append(Move(from: sq, to: fSq2))
                                }
                            }
                        }
                    }
                    for df in [-1, 1] {
                        let nf = file + df
                        if nf < 0 || nf >= 8 { continue }
                        let cSq = r1 * 8 + nf
                        let target = board[cSq]
                        if target != "." && target.isUppercase != isW {
                            if r1 == promoRank {
                                addPromotions(&pseudo, from: sq, to: cSq)
                            } else {
                                pseudo.append(Move(from: sq, to: cSq))
                            }
                        } else if cSq == epSquare {
                            pseudo.append(Move(from: sq, to: cSq))
                        }
                    }
                }
            case "n":
                for d in ChessPosition.knightDeltas {
                    let nr = rank + d.0
                    let nf = file + d.1
                    if nr >= 0 && nr < 8 && nf >= 0 && nf < 8 {
                        let tSq = nr * 8 + nf
                        let target = board[tSq]
                        if target == "." || target.isUppercase != isW {
                            pseudo.append(Move(from: sq, to: tSq))
                        }
                    }
                }
            case "b":
                addSliding(&pseudo, sq: sq, rank: rank, file: file, isW: isW, dirs: ChessPosition.diagDirs)
            case "r":
                addSliding(&pseudo, sq: sq, rank: rank, file: file, isW: isW, dirs: ChessPosition.orthoDirs)
            case "q":
                addSliding(&pseudo, sq: sq, rank: rank, file: file, isW: isW, dirs: ChessPosition.diagDirs)
                addSliding(&pseudo, sq: sq, rank: rank, file: file, isW: isW, dirs: ChessPosition.orthoDirs)
            case "k":
                for dr in -1...1 {
                    for df in -1...1 {
                        if dr == 0 && df == 0 { continue }
                        let nr = rank + dr
                        let nf = file + df
                        if nr >= 0 && nr < 8 && nf >= 0 && nf < 8 {
                            let tSq = nr * 8 + nf
                            let target = board[tSq]
                            if target == "." || target.isUppercase != isW {
                                pseudo.append(Move(from: sq, to: tSq))
                            }
                        }
                    }
                }
                if isW && sq == 4 {
                    if (castlingMask & ChessPosition.castleWK) != 0 &&
                        board[5] == "." && board[6] == "." && board[7] == "R" &&
                        !isAttackedBy(4, byWhite: false) && !isAttackedBy(5, byWhite: false) && !isAttackedBy(6, byWhite: false) {
                        pseudo.append(Move(from: 4, to: 6))
                    }
                    if (castlingMask & ChessPosition.castleWQ) != 0 &&
                        board[3] == "." && board[2] == "." && board[1] == "." && board[0] == "R" &&
                        !isAttackedBy(4, byWhite: false) && !isAttackedBy(3, byWhite: false) && !isAttackedBy(2, byWhite: false) {
                        pseudo.append(Move(from: 4, to: 2))
                    }
                } else if !isW && sq == 60 {
                    if (castlingMask & ChessPosition.castleBK) != 0 &&
                        board[61] == "." && board[62] == "." && board[63] == "r" &&
                        !isAttackedBy(60, byWhite: true) && !isAttackedBy(61, byWhite: true) && !isAttackedBy(62, byWhite: true) {
                        pseudo.append(Move(from: 60, to: 62))
                    }
                    if (castlingMask & ChessPosition.castleBQ) != 0 &&
                        board[59] == "." && board[58] == "." && board[57] == "." && board[56] == "r" &&
                        !isAttackedBy(60, byWhite: true) && !isAttackedBy(59, byWhite: true) && !isAttackedBy(58, byWhite: true) {
                        pseudo.append(Move(from: 60, to: 58))
                    }
                }
            default:
                break
            }
        }

        var legal: [Move] = []
        legal.reserveCapacity(pseudo.count)
        for m in pseudo {
            let next = applyMoveUnchecked(m)
            if !next.isInCheck(white: whiteToMove) {
                legal.append(m)
            }
        }
        return legal
    }

    private func addPromotions(_ list: inout [Move], from: Int, to: Int) {
        list.append(Move(from: from, to: to, promotion: "q"))
        list.append(Move(from: from, to: to, promotion: "r"))
        list.append(Move(from: from, to: to, promotion: "b"))
        list.append(Move(from: from, to: to, promotion: "n"))
    }

    private func addSliding(_ list: inout [Move], sq: Int, rank: Int, file: Int, isW: Bool, dirs: [(Int, Int)]) {
        for dir in dirs {
            var nr = rank + dir.0
            var nf = file + dir.1
            while nr >= 0 && nr < 8 && nf >= 0 && nf < 8 {
                let tSq = nr * 8 + nf
                let target = board[tSq]
                if target == "." {
                    list.append(Move(from: sq, to: tSq))
                } else {
                    if target.isUppercase != isW {
                        list.append(Move(from: sq, to: tSq))
                    }
                    break
                }
                nr += dir.0
                nf += dir.1
            }
        }
    }

    func parseUciMove(_ uci: String) -> Move? {
        guard uci.count >= 4 else { return nil }
        let chars = Array(uci)
        let from = ChessPosition.parseSquare(String(chars[0...1]))
        let to = ChessPosition.parseSquare(String(chars[2...3]))
        guard from >= 0 && to >= 0 else { return nil }
        let promo: Character = chars.count >= 5 ? Character(chars[4].lowercased()) : "\0"
        let cand = Move(from: from, to: to, promotion: promo)
        return legalMoves().first { $0 == cand }
    }

    func isLegal(_ move: Move) -> Bool {
        return legalMoves().contains(move)
    }

    func isCapture(_ move: Move) -> Bool {
        if board[move.to] != "." { return true }
        let moving = board[move.from]
        return moving.lowercased() == "p" && move.to == epSquare
    }

    func givesCheck(_ move: Move) -> Bool {
        return applyMoveUnchecked(move).isInCheck(white: !whiteToMove)
    }

    func isCheckmate() -> Bool {
        return isInCheck(white: whiteToMove) && legalMoves().isEmpty
    }

    func isStalemate() -> Bool {
        return !isInCheck(white: whiteToMove) && legalMoves().isEmpty
    }

    func isGameOver() -> Bool {
        return legalMoves().isEmpty
    }

    func applyMove(_ move: Move) -> ChessPosition {
        return applyMoveUnchecked(move)
    }

    func applyUci(_ uci: String) -> ChessPosition? {
        guard let m = parseUciMove(uci) else { return nil }
        return applyMoveUnchecked(m)
    }

    func applyMoveUnchecked(_ move: Move) -> ChessPosition {
        var nextBoard = board
        let moving = nextBoard[move.from]
        let captured = nextBoard[move.to]
        var nextCastle = castlingMask
        var nextEp = -1

        if moving.lowercased() == "p" && move.to == epSquare && captured == "." {
            let capSq = whiteToMove ? move.to - 8 : move.to + 8
            nextBoard[capSq] = "."
        }

        if moving == "K" && move.from == 4 {
            if move.to == 6 {
                nextBoard[7] = "."
                nextBoard[5] = "R"
            } else if move.to == 2 {
                nextBoard[0] = "."
                nextBoard[3] = "R"
            }
        } else if moving == "k" && move.from == 60 {
            if move.to == 62 {
                nextBoard[63] = "."
                nextBoard[61] = "r"
            } else if move.to == 58 {
                nextBoard[56] = "."
                nextBoard[59] = "r"
            }
        }

        if moving.lowercased() == "p" && abs(move.to - move.from) == 16 {
            nextEp = (move.from + move.to) >> 1
        }

        nextBoard[move.from] = "."
        if move.promotion != "\0" {
            let pStr = String(move.promotion)
            nextBoard[move.to] = whiteToMove ? Character(pStr.uppercased()) : Character(pStr.lowercased())
        } else {
            nextBoard[move.to] = moving
        }

        if moving == "K" { nextCastle &= ~(ChessPosition.castleWK | ChessPosition.castleWQ) }
        if moving == "k" { nextCastle &= ~(ChessPosition.castleBK | ChessPosition.castleBQ) }
        if move.from == 0 || move.to == 0 { nextCastle &= ~ChessPosition.castleWQ }
        if move.from == 7 || move.to == 7 { nextCastle &= ~ChessPosition.castleWK }
        if move.from == 56 || move.to == 56 { nextCastle &= ~ChessPosition.castleBQ }
        if move.from == 63 || move.to == 63 { nextCastle &= ~ChessPosition.castleBK }

        let resetClock = moving.lowercased() == "p" || captured != "."
        let nextHalf = resetClock ? 0 : halfmoveClock + 1
        let nextFull = whiteToMove ? fullmoveNumber : fullmoveNumber + 1

        return ChessPosition(
            board: nextBoard,
            whiteToMove: !whiteToMove,
            castlingMask: nextCastle,
            epSquare: nextEp,
            halfmoveClock: nextHalf,
            fullmoveNumber: nextFull
        )
    }

    func toSan(_ move: Move) -> String {
        let moving = board[move.from]
        if moving == "." { return move.uci() }
        let kind = moving.lowercased()
        if kind == "k" && abs((move.to & 7) - (move.from & 7)) == 2 {
            let base = (move.to & 7) == 6 ? "O-O" : "O-O-O"
            return base + checkSuffix(applyMoveUnchecked(move))
        }

        var san = ""
        let isCap = isCapture(move)
        if kind == "p" {
            if isCap {
                san.append(Character(UnicodeScalar(97 + (move.from & 7))!))
                san.append("x")
            }
            san.append(ChessPosition.squareName(move.to))
            if move.promotion != "\0" {
                san.append("=")
                san.append(Character(String(move.promotion).uppercased()))
            }
        } else {
            san.append(Character(kind.uppercased()))
            let peers = legalMoves().filter { $0.to == move.to && $0.from != move.from && board[$0.from] == moving }
            if !peers.isEmpty {
                let ff = move.from & 7
                let fr = move.from >> 3
                let sameFile = peers.contains { ($0.from & 7) == ff }
                let sameRank = peers.contains { ($0.from >> 3) == fr }
                if !sameFile {
                    san.append(Character(UnicodeScalar(97 + ff)!))
                } else if !sameRank {
                    san.append(Character(UnicodeScalar(49 + fr)!))
                } else {
                    san.append(Character(UnicodeScalar(97 + ff)!))
                    san.append(Character(UnicodeScalar(49 + fr)!))
                }
            }
            if isCap { san.append("x") }
            san.append(ChessPosition.squareName(move.to))
        }
        return san + checkSuffix(applyMoveUnchecked(move))
    }

    private func checkSuffix(_ after: ChessPosition) -> String {
        if !after.isInCheck(white: after.whiteToMove) { return "" }
        return after.legalMoves().isEmpty ? "#" : "+"
    }

    static func squareName(_ sq: Int) -> String {
        let f = Character(UnicodeScalar(97 + (sq & 7))!)
        let r = Character(UnicodeScalar(49 + (sq >> 3))!)
        return "\(f)\(r)"
    }

    static func parseSquare(_ name: String) -> Int {
        guard name.count == 2 else { return -1 }
        let scalars = Array(name.unicodeScalars)
        let f = Int(scalars[0].value) - 97
        let r = Int(scalars[1].value) - 49
        guard f >= 0 && f < 8 && r >= 0 && r < 8 else { return -1 }
        return r * 8 + f
    }

    static func visualIndexToSquare(_ visIdx: Int, orientation: String) -> Int {
        let vRow = visIdx / 8
        let vCol = visIdx % 8
        if orientation == "black" {
            return vRow * 8 + (7 - vCol)
        } else {
            return (7 - vRow) * 8 + vCol
        }
    }

    static func squareToVisualIndex(_ sq: Int, orientation: String) -> Int {
        let rank = sq >> 3
        let file = sq & 7
        if orientation == "black" {
            return rank * 8 + (7 - file)
        } else {
            return (7 - rank) * 8 + file
        }
    }

    private static func isRayClear(_ board: [Character]?, from: Int, to: Int) -> Bool {
        guard let board = board, board.count >= 64 else { return true }
        let srcFile = from & 7
        let srcRank = from >> 3
        let dstFile = to & 7
        let dstRank = to >> 3
        let stepFile = max(-1, min(1, dstFile - srcFile))
        let stepRank = max(-1, min(1, dstRank - srcRank))
        var r = srcRank + stepRank
        var f = srcFile + stepFile
        while r != dstRank || f != dstFile {
            if board[r * 8 + f] != "." { return false }
            r += stepRank
            f += stepFile
        }
        return true
    }

    static func matchesMoveGeometry(piece: Character, from: Int, to: Int) -> Bool {
        return matchesMoveGeometry(piece: piece, from: from, to: to, board: nil)
    }

    static func matchesMoveGeometry(piece: Character, from: Int, to: Int, board: [Character]?) -> Bool {
        if piece == "." || from < 0 || from >= 64 || to < 0 || to >= 64 || from == to { return false }
        let srcFile = from & 7
        let srcRank = from >> 3
        let dstFile = to & 7
        let dstRank = to >> 3
        let fileDelta = abs(dstFile - srcFile)
        let rankDelta = dstRank - srcRank
        let absRankDelta = abs(rankDelta)
        let isWhite = piece.isUppercase

        switch piece.lowercased() {
        case "p":
            if srcRank == 0 || srcRank == 7 { return false }
            let dir = isWhite ? 1 : -1
            let startRank = isWhite ? 1 : 6
            if rankDelta == dir && fileDelta <= 1 {
                return true
            }
            if srcRank == startRank && rankDelta == 2 * dir && fileDelta == 0 {
                return isRayClear(board, from: from, to: to)
            }
            return false
        case "n":
            return (fileDelta == 1 && absRankDelta == 2) || (fileDelta == 2 && absRankDelta == 1)
        case "b":
            return fileDelta == absRankDelta && fileDelta > 0 && isRayClear(board, from: from, to: to)
        case "r":
            return ((fileDelta == 0) != (absRankDelta == 0)) && isRayClear(board, from: from, to: to)
        case "q":
            return ((fileDelta == absRankDelta && fileDelta > 0) || ((fileDelta == 0) != (absRankDelta == 0))) &&
                isRayClear(board, from: from, to: to)
        case "k":
            if max(fileDelta, absRankDelta) == 1 { return true }
            if isWhite {
                // White O-O: e1+g1 (4->6) or Lichess e1+h1 (4<->7)
                if (from == 4 && to == 6) || (from == 4 && to == 7) || (from == 7 && to == 4) {
                    guard let b = board, b.count >= 64 else { return true }
                    return (b[6] == "K" && b[5] == "R" && b[4] == ".") ||
                        (b[4] == "K" && b[5] == "." && b[6] == "." && b[7] == "R")
                }
                // White O-O-O: e1+c1 (4->2) or Lichess e1+a1 (4<->0)
                if (from == 4 && to == 2) || (from == 4 && to == 0) || (from == 0 && to == 4) {
                    guard let b = board, b.count >= 64 else { return true }
                    return (b[2] == "K" && b[3] == "R" && b[4] == ".") ||
                        (b[4] == "K" && b[3] == "." && b[2] == "." && b[1] == "." && b[0] == "R")
                }
                return false
            } else {
                // Black O-O: e8+g8 (60->62) or Lichess e8+h8 (60<->63)
                if (from == 60 && to == 62) || (from == 60 && to == 63) || (from == 63 && to == 60) {
                    guard let b = board, b.count >= 64 else { return true }
                    return (b[62] == "k" && b[61] == "r" && b[60] == ".") ||
                        (b[60] == "k" && b[61] == "." && b[62] == "." && b[63] == "r")
                }
                // Black O-O-O: e8+c8 (60->58) or Lichess e8+a8 (60<->56)
                if (from == 60 && to == 58) || (from == 60 && to == 56) || (from == 56 && to == 60) {
                    guard let b = board, b.count >= 64 else { return true }
                    return (b[58] == "k" && b[59] == "r" && b[60] == ".") ||
                        (b[60] == "k" && b[59] == "." && b[58] == "." && b[57] == "." && b[56] == "r")
                }
                return false
            }
        default:
            return false
        }
    }
}
