import Foundation

enum MoveCategory: String {
    case brilliant
    case best
    case good
    case premove
}

enum EvalType {
    case cp
    case mate
}

/// Score normalized from White's point of view (+ favors White, - favors Black).
struct EvalScore: Equatable {
    let type: EvalType
    let value: Int

    func formatText() -> String {
        if type == .mate {
            return value >= 0 ? "M\(abs(value))" : "-M\(abs(value))"
        } else {
            let pawns = Double(value) / 100.0
            return value >= 0
                ? String(format: "+%.1f", pawns)
                : String(format: "%.1f", pawns)
        }
    }

    func whiteFraction() -> Double {
        if type == .mate {
            return value >= 0 ? 0.98 : 0.02
        }
        let clamped = Double(max(-1000, min(1000, value)))
        let frac = 1.0 / (1.0 + exp(-clamped / 250.0))
        return max(0.02, min(0.98, frac))
    }
}

struct MoveSuggestion: Equatable {
    let move: String
    let san: String
    let category: MoveCategory
    let evaluation: EvalScore?
    let depth: Int
    let lossCp: Int
    let reason: String?

    init(
        move: String,
        san: String,
        category: MoveCategory,
        evaluation: EvalScore? = nil,
        depth: Int = 0,
        lossCp: Int = 0,
        reason: String? = nil
    ) {
        self.move = move
        self.san = san
        self.category = category
        self.evaluation = evaluation
        self.depth = depth
        self.lossCp = lossCp
        self.reason = reason
    }

    func promotionPieceChar() -> Character? {
        guard move.count >= 5 else { return nil }
        let idx = move.index(move.startIndex, offsetBy: 4)
        let ch = Character(String(move[idx]).lowercased())
        return (ch == "q" || ch == "n" || ch == "r" || ch == "b") ? ch : nil
    }

    func promotionBadgeLabel() -> String? {
        switch promotionPieceChar() {
        case "q": return "=Q"
        case "n": return "=N"
        case "r": return "=R"
        case "b": return "=B"
        default: return nil
        }
    }

    func promotionVietnameseLabel() -> String? {
        switch promotionPieceChar() {
        case "q": return "Phong Hậu"
        case "n": return "Phong Mã"
        case "r": return "Phong Xe"
        case "b": return "Phong Tượng"
        default: return nil
        }
    }
}

struct EngineLine {
    let rank: Int
    let move: String
    let san: String
    let evaluation: EvalScore?
    let depth: Int
    let pv: [String]
}

struct AnalysisSnapshot {
    let fen: String
    let bestMove: String?
    let bestSan: String?
    let evaluation: EvalScore?
    let depth: Int
    let suggestions: [MoveSuggestion]
    let isPremove: Bool

    init(
        fen: String,
        bestMove: String?,
        bestSan: String?,
        evaluation: EvalScore?,
        depth: Int,
        suggestions: [MoveSuggestion],
        isPremove: Bool = false
    ) {
        self.fen = fen
        self.bestMove = bestMove
        self.bestSan = bestSan
        self.evaluation = evaluation
        self.depth = depth
        self.suggestions = suggestions
        self.isPremove = isPremove
    }
}

struct NormalizedRect: Equatable {
    var left: Double
    var top: Double
    var right: Double
    var bottom: Double

    var width: Double { max(0.0, right - left) }
    var height: Double { max(0.0, bottom - top) }
}

struct LiveSettings: Equatable {
    var elo: Int? = nil // nil = Max strength, else 1320..3190
    var movetimeMs: Int = 400
    var moveCount: Int = 3
    var whiteOpeningKey: String = ""
    var blackOpeningKey: String = ""
    var arrowOpacityPercent: Int = 88
    var showOverlayArrows: Bool = true
    var showOverlayEvalBar: Bool = true
    var customUrl: String = "https://www.chess.com/play/online"

    func requiresEngineReanalysis(previous: LiveSettings?) -> Bool {
        guard let prev = previous else { return true }
        return elo != prev.elo ||
            movetimeMs != prev.movetimeMs ||
            moveCount != prev.moveCount ||
            whiteOpeningKey != prev.whiteOpeningKey ||
            blackOpeningKey != prev.blackOpeningKey
    }
}

struct LiveStatusSnapshot {
    var isTracking: Bool = false
    var isPiPActive: Bool = false
    var fen: String = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
    var boardFen: String = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR"
    var orientation: String = "white"
    var whiteToMove: Bool = true
    var fullmoveNumber: Int = 1
    var lastMoveUci: String? = nil
    var checkSquare: String? = nil
    var statusMessage: String = "Bấm ↻ để tự tìm bàn cờ và đồng bộ"
    var analysis: AnalysisSnapshot? = nil
    var learnedThemeCount: Int = 0
    var boardNormRect: NormalizedRect? = nil
}

protocol LiveStateObserver: AnyObject {
    func liveStateDidChange(_ snapshot: LiveStatusSnapshot)
}

final class LiveStateStore {
    static let shared = LiveStateStore()

    private let lock = NSLock()
    private var _current = LiveStatusSnapshot()
    var current: LiveStatusSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return _current
    }
    private var observers: [WeakObserver] = []

    private final class WeakObserver {
        weak var value: LiveStateObserver?
        init(_ value: LiveStateObserver) { self.value = value }
    }

    private init() {}

    func addObserver(_ observer: LiveStateObserver) {
        let snap = current
        observers.removeAll { $0.value == nil || $0.value === observer }
        observers.append(WeakObserver(observer))
        observer.liveStateDidChange(snap)
    }

    func removeObserver(_ observer: LiveStateObserver) {
        observers.removeAll { $0.value == nil || $0.value === observer }
    }

    func update(_ transform: (inout LiveStatusSnapshot) -> Void) {
        lock.lock()
        var next = _current
        transform(&next)
        _current = next
        lock.unlock()
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.observers.removeAll { $0.value == nil }
            for obs in self.observers {
                obs.value?.liveStateDidChange(next)
            }
        }
    }
}
