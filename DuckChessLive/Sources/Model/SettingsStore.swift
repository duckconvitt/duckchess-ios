import Foundation

protocol SettingsObserver: AnyObject {
    func settingsDidChange(_ settings: LiveSettings)
}

final class SettingsStore {
    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard
    private(set) var settings: LiveSettings
    private var observers: [WeakObserver] = []

    private final class WeakObserver {
        weak var value: SettingsObserver?
        init(_ value: SettingsObserver) { self.value = value }
    }

    private enum Keys {
        static let elo = "duckchess_elo"
        static let movetimeMs = "duckchess_movetime_ms"
        static let moveCount = "duckchess_move_count"
        static let whiteOpening = "duckchess_white_opening"
        static let blackOpening = "duckchess_black_opening"
        static let arrowOpacity = "duckchess_arrow_opacity"
        static let showArrows = "duckchess_show_arrows"
        static let showEvalBar = "duckchess_show_eval_bar"
        static let customUrl = "duckchess_custom_url"
    }

    private init() {
        let rawElo = defaults.object(forKey: Keys.elo) as? Int ?? 3200
        let movetime = defaults.object(forKey: Keys.movetimeMs) as? Int ?? 400
        let moveCount = defaults.object(forKey: Keys.moveCount) as? Int ?? 3
        let whiteKey = defaults.string(forKey: Keys.whiteOpening) ?? ""
        let blackKey = defaults.string(forKey: Keys.blackOpening) ?? ""
        let opacity = defaults.object(forKey: Keys.arrowOpacity) as? Int ?? 88
        let showArrows = defaults.object(forKey: Keys.showArrows) as? Bool ?? true
        let showEval = defaults.object(forKey: Keys.showEvalBar) as? Bool ?? true
        let url = defaults.string(forKey: Keys.customUrl) ?? "https://www.chess.com/play/online"

        self.settings = LiveSettings(
            elo: rawElo >= 3200 ? nil : max(1320, min(3190, rawElo)),
            movetimeMs: max(100, min(30_000, movetime)),
            moveCount: max(1, min(4, moveCount)),
            whiteOpeningKey: whiteKey,
            blackOpeningKey: blackKey,
            arrowOpacityPercent: max(20, min(100, opacity)),
            showOverlayArrows: showArrows,
            showOverlayEvalBar: showEval,
            customUrl: url
        )
    }

    @discardableResult
    func update(_ transform: (inout LiveSettings) -> Void) -> LiveSettings {
        var next = settings
        transform(&next)
        settings = next

        defaults.set(next.elo ?? 3200, forKey: Keys.elo)
        defaults.set(next.movetimeMs, forKey: Keys.movetimeMs)
        defaults.set(next.moveCount, forKey: Keys.moveCount)
        defaults.set(next.whiteOpeningKey, forKey: Keys.whiteOpening)
        defaults.set(next.blackOpeningKey, forKey: Keys.blackOpening)
        defaults.set(next.arrowOpacityPercent, forKey: Keys.arrowOpacity)
        defaults.set(next.showOverlayArrows, forKey: Keys.showArrows)
        defaults.set(next.showOverlayEvalBar, forKey: Keys.showEvalBar)
        defaults.set(next.customUrl, forKey: Keys.customUrl)

        observers.removeAll { $0.value == nil }
        for obs in observers {
            obs.value?.settingsDidChange(next)
        }
        return next
    }

    func addObserver(_ observer: SettingsObserver) {
        observers.removeAll { $0.value == nil || $0.value === observer }
        observers.append(WeakObserver(observer))
        observer.settingsDidChange(settings)
    }

    func removeObserver(_ observer: SettingsObserver) {
        observers.removeAll { $0.value == nil || $0.value === observer }
    }
}
