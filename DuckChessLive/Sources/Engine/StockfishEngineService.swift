import Foundation
import UIKit
import WebKit

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(_ delegate: WKScriptMessageHandler) { self.delegate = delegate }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

private final class EngineBundleSchemeHandler: NSObject, WKURLSchemeHandler {
    private static let allowedAssets: Set<String> = [
        "engine-worker.html",
        "stockfish.wasm.js",
        "stockfish.wasm",
        "stockfish.js"
    ]

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              url.scheme?.lowercased() == "duckengine" else {
            urlSchemeTask.didFailWithError(NSError(domain: "DuckEngine", code: 400))
            return
        }
        var fileName = url.lastPathComponent
        if fileName.isEmpty || fileName == "/" { fileName = "engine-worker.html" }

        guard EngineBundleSchemeHandler.allowedAssets.contains(fileName) else {
            urlSchemeTask.didFailWithError(NSError(domain: "DuckEngine", code: 403))
            return
        }

        let nsName = fileName as NSString
        let base = nsName.deletingPathExtension
        let ext = nsName.pathExtension

        let resourceUrl = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "Engine")
            ?? Bundle.main.url(forResource: base, withExtension: ext)

        guard let fileUrl = resourceUrl, let data = try? Data(contentsOf: fileUrl) else {
            urlSchemeTask.didFailWithError(NSError(domain: "DuckEngine", code: 404))
            return
        }

        let mime: String
        switch ext.lowercased() {
        case "html": mime = "text/html"
        case "js": mime = "application/javascript"
        case "wasm": mime = "application/wasm"
        default: mime = "application/octet-stream"
        }

        let resp = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": mime,
                "Content-Length": "\(data.count)",
                "Access-Control-Allow-Origin": "*",
                "Cross-Origin-Opener-Policy": "same-origin",
                "Cross-Origin-Embedder-Policy": "require-corp"
            ]
        )!
        urlSchemeTask.didReceive(resp)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}

/// Runs Stockfish WASM (with automatic Blob WASM & ASM.js fallback) inside an air-gapped 1x1 WKWebView
/// on Apple's Nitro JIT, synchronized with a strict `isready` / `readyok` UCI barrier, `Skill Level 0..20`
/// mapping, `MultiPV >= 2` Brilliant detection support, and a 64-entry 0ms LRU analysis cache.
final class StockfishEngineService: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private static let maxCacheEntries = 64

    private var webView: WKWebView?
    private let schemeHandler = EngineBundleSchemeHandler()
    private let fallback = FallbackTacticalEngine()
    private let queue = DispatchQueue(label: "com.duckchess.live.engine", qos: .userInitiated)

    private var uciReady = false
    private var wasmFailed = false
    private var configuredSkill: Int = -1
    private var pendingReadyOkCount: Int = 0

    private var activeGen: UInt64 = 0
    private var awaitingReadyOk = false
    private var pendingGoMovetimeMs: Int = 250
    private var activeRequestedMultipv: Int = 3
    private var activeCacheKey: String?
    private var activePos: ChessPosition?
    private var activePvMap: [Int: EngineLine] = [:]
    private var activeCompletion: ((AnalysisSnapshot) -> Void)?
    private var activeTimeoutWork: DispatchWorkItem?

    private var cacheMap: [String: AnalysisSnapshot] = [:]
    private var cacheOrder: [String] = []

    func attach(to hostView: UIView) {
        if webView != nil { return }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.setURLSchemeHandler(schemeHandler, forURLScheme: "duckengine")
        config.userContentController.add(WeakScriptMessageHandler(self), name: "engineOut")

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: config)
        wv.navigationDelegate = self
        wv.alpha = 0.01
        wv.isUserInteractionEnabled = false
        hostView.addSubview(wv)
        self.webView = wv

        if let url = URL(string: "duckengine://app/engine-worker.html") {
            wv.load(URLRequest(url: url))
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if navigationAction.request.url?.scheme != "duckengine" {
            decisionHandler(.cancel)
        } else {
            decisionHandler(.allow)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.uciReady = false
            self.configuredSkill = -1
            self.pendingReadyOkCount = 0
            self.awaitingReadyOk = false
        }
        if let url = URL(string: "duckengine://app/engine-worker.html") {
            webView.load(URLRequest(url: url))
        }
    }

    func stopCurrentSearch() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.activeGen &+= 1
            self.awaitingReadyOk = false
            self.activeTimeoutWork?.cancel()
            self.activeTimeoutWork = nil
            self.activeCompletion = nil
            self.activePos = nil
            self.activeCacheKey = nil
            self.sendUci("stop")
        }
    }

    /// Fast synchronous tactical lookup used for 1-legal-reply Smart Premove calculation.
    func analyzeTacticalQuick(pos: ChessPosition, movetimeMs: Int = 140) -> AnalysisSnapshot {
        return fallback.analyze(pos: pos, movetimeMs: movetimeMs, multipv: 1)
    }

    func analyzeAsync(
        pos: ChessPosition,
        movetimeMs: Int,
        multipv: Int,
        elo: Int?,
        completion: @escaping (AnalysisSnapshot) -> Void
    ) {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.activeGen &+= 1
            let reqGen = self.activeGen
            self.activeTimeoutWork?.cancel()
            self.activeTimeoutWork = nil

            let legal = pos.legalMoves()
            if legal.isEmpty {
                if self.activePos != nil || self.awaitingReadyOk {
                    self.sendUci("stop")
                }
                self.awaitingReadyOk = false
                self.activeCompletion = nil
                self.activePos = nil
                self.activeCacheKey = nil
                let eval = pos.isInCheck()
                    ? EvalScore(type: .mate, value: pos.whiteToMove ? -1 : 1)
                    : EvalScore(type: .cp, value: 0)
                completion(AnalysisSnapshot(
                    fen: pos.toFen(),
                    bestMove: nil,
                    bestSan: nil,
                    evaluation: eval,
                    depth: 0,
                    suggestions: []
                ))
                return
            }

            let cacheKey = "\(pos.toFen())|\(movetimeMs)|\(multipv)|\(elo ?? 3200)"
            if let cached = self.getCachedSnapshot(cacheKey) {
                if self.activePos != nil || self.awaitingReadyOk {
                    self.sendUci("stop")
                }
                self.awaitingReadyOk = false
                self.activeCompletion = nil
                self.activePos = nil
                self.activeCacheKey = nil
                completion(cached)
                return
            }

            let searchPv = (multipv >= 1 && legal.count >= 2)
                ? max(2, min(4, min(multipv, legal.count)))
                : max(1, min(4, min(multipv, legal.count)))

            if !self.uciReady || self.wasmFailed || self.webView == nil {
                let rawSnap = self.fallback.analyze(pos: pos, movetimeMs: movetimeMs, multipv: searchPv)
                let snap = AnalysisSnapshot(
                    fen: rawSnap.fen,
                    bestMove: rawSnap.bestMove,
                    bestSan: rawSnap.bestSan,
                    evaluation: rawSnap.evaluation,
                    depth: rawSnap.depth,
                    suggestions: Array(rawSnap.suggestions.prefix(max(1, multipv))),
                    isPremove: rawSnap.isPremove
                )
                if reqGen == self.activeGen {
                    completion(snap)
                }
                return
            }

            // Stop any running search and wait for `readyok` barrier so stale `bestmove` lines are drained first!
            self.sendUci("stop")
            self.activePos = pos
            self.activePvMap.removeAll()
            self.activeCompletion = completion
            self.activeRequestedMultipv = max(1, multipv)
            self.activeCacheKey = cacheKey
            self.pendingGoMovetimeMs = max(50, min(30_000, movetimeMs))
            self.awaitingReadyOk = true

            // Bundled stockfish.wasm supports Skill Level (0..20), NOT UCI_LimitStrength / UCI_Elo
            let targetSkill: Int
            if let e = elo {
                let clamped = max(1320, min(3190, e))
                let skill = max(0, min(19, ((clamped - 1320) * 19) / (3190 - 1320)))
                targetSkill = skill
            } else {
                targetSkill = 20
            }
            if targetSkill != self.configuredSkill {
                self.sendUci("setoption name Skill Level value \(targetSkill)")
                self.configuredSkill = targetSkill
            }

            self.sendUci("setoption name MultiPV value \(searchPv)")
            self.pendingReadyOkCount += 1
            self.sendUci("isready")

            let work = DispatchWorkItem { [weak self] in
                guard let self = self, reqGen == self.activeGen else { return }
                self.sendUci("stop")
                if self.activePvMap.isEmpty, let p = self.activePos {
                    let rawFb = self.fallback.analyze(pos: p, movetimeMs: min(250, movetimeMs), multipv: searchPv)
                    let fb = AnalysisSnapshot(
                        fen: rawFb.fen,
                        bestMove: rawFb.bestMove,
                        bestSan: rawFb.bestSan,
                        evaluation: rawFb.evaluation,
                        depth: rawFb.depth,
                        suggestions: Array(rawFb.suggestions.prefix(max(1, multipv))),
                        isPremove: rawFb.isPremove
                    )
                    let cb = self.activeCompletion
                    self.activeCompletion = nil
                    self.activePos = nil
                    self.activeCacheKey = nil
                    self.awaitingReadyOk = false
                    cb?(fb)
                } else {
                    self.finishActiveSearch(bestMove: nil, shouldCache: false)
                }
            }
            self.activeTimeoutWork = work
            self.queue.asyncAfter(deadline: .now() + .milliseconds(movetimeMs + 1600), execute: work)
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let raw = message.body as? String,
              let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["type"] as? String else { return }

        queue.async { [weak self] in
            guard let self = self else { return }
            if type == "booted" {
                self.uciReady = false
                self.configuredSkill = -1
                self.pendingReadyOkCount = 0
                self.sendUci("uci")
            } else if type == "error" {
                if !self.uciReady {
                    self.wasmFailed = true
                }
            } else if type == "uci", let line = json["line"] as? String {
                self.handleUciLine(line)
            }
        }
    }

    private func handleUciLine(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("uciok") {
            uciReady = true
            wasmFailed = false
            configuredSkill = -1
            sendUci("setoption name Hash value 16")
            pendingReadyOkCount += 1
            sendUci("isready")
            return
        }

        if trimmed == "readyok" {
            if pendingReadyOkCount > 0 {
                pendingReadyOkCount -= 1
            }
            if pendingReadyOkCount == 0, awaitingReadyOk, let pos = activePos {
                awaitingReadyOk = false
                activePvMap.removeAll()
                sendUci("position fen \(pos.toFen())")
                sendUci("go movetime \(pendingGoMovetimeMs)")
            }
            return
        }

        // Ignore stale `info` / `bestmove` emitted by a cancelled search prior to `readyok`!
        if awaitingReadyOk { return }
        guard let pos = activePos else { return }

        if trimmed.hasPrefix("info ") && trimmed.contains(" pv ") {
            let turnSign = pos.whiteToMove ? 1 : -1
            if let parsed = parseInfoLine(pos: pos, line: trimmed, turnSign: turnSign) {
                activePvMap[parsed.rank] = parsed
            }
        } else if trimmed.hasPrefix("bestmove ") {
            activeTimeoutWork?.cancel()
            activeTimeoutWork = nil
            let parts = trimmed.split(separator: " ")
            let bm = (parts.count >= 2 && parts[1] != "(none)") ? String(parts[1]) : nil
            finishActiveSearch(bestMove: bm, shouldCache: true)
        }
    }

    private func finishActiveSearch(bestMove: String?, shouldCache: Bool) {
        guard let pos = activePos, let completion = activeCompletion else { return }
        let requestedMultipv = activeRequestedMultipv
        let cacheKey = activeCacheKey
        activeCompletion = nil
        activePos = nil
        activeCacheKey = nil
        awaitingReadyOk = false

        let ordered = activePvMap.sorted { $0.key < $1.key }.map { $0.value }
        let rawSuggestions = MoveQualityClassifier.buildMoveSuggestions(pos: pos, lines: ordered)
        let suggestions = Array(rawSuggestions.prefix(max(1, requestedMultipv)))
        let top = ordered.first
        let validBest = bestMove.flatMap { uci in pos.parseUciMove(uci)?.uci() }
        let chosenBest = validBest ?? top?.move
        let chosenSan = chosenBest.flatMap { uci in pos.parseUciMove(uci).map { pos.toSan($0) } } ?? top?.san

        let snapshot = AnalysisSnapshot(
            fen: pos.toFen(),
            bestMove: chosenBest,
            bestSan: chosenSan,
            evaluation: top?.evaluation,
            depth: top?.depth ?? 0,
            suggestions: suggestions
        )
        if shouldCache, let key = cacheKey, snapshot.bestMove != nil {
            putCachedSnapshot(key, snapshot)
        }
        completion(snapshot)
    }

    private func getCachedSnapshot(_ key: String) -> AnalysisSnapshot? {
        guard let snap = cacheMap[key] else { return nil }
        if let idx = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: idx)
        }
        cacheOrder.append(key)
        return snap
    }

    private func putCachedSnapshot(_ key: String, _ snap: AnalysisSnapshot) {
        if cacheMap[key] != nil, let idx = cacheOrder.firstIndex(of: key) {
            cacheOrder.remove(at: idx)
        }
        cacheMap[key] = snap
        cacheOrder.append(key)
        while cacheOrder.count > StockfishEngineService.maxCacheEntries {
            let oldest = cacheOrder.removeFirst()
            cacheMap.removeValue(forKey: oldest)
        }
    }

    private func parseInfoLine(pos: ChessPosition, line: String, turnSign: Int) -> EngineLine? {
        let tokens = line.split(separator: " ").map(String.init)
        var depth = 0
        var multipv = 1
        var eval: EvalScore? = nil
        var pvStart = -1
        var i = 1
        while i < tokens.count {
            switch tokens[i] {
            case "depth":
                if i + 1 < tokens.count { depth = Int(tokens[i + 1]) ?? depth; i += 1 }
            case "multipv":
                if i + 1 < tokens.count { multipv = Int(tokens[i + 1]) ?? 1; i += 1 }
            case "score":
                if i + 2 < tokens.count {
                    let kind = tokens[i + 1]
                    if let rawVal = Int(tokens[i + 2]) {
                        if kind == "mate" { eval = EvalScore(type: .mate, value: rawVal * turnSign) }
                        else if kind == "cp" { eval = EvalScore(type: .cp, value: rawVal * turnSign) }
                    }
                    i += 2
                }
            case "pv":
                pvStart = i + 1
                i = tokens.count
            default:
                break
            }
            i += 1
        }
        guard pvStart >= 0 && pvStart < tokens.count else { return nil }
        let pvMoves = tokens[pvStart...].filter { $0.count >= 4 }
        guard let firstUci = pvMoves.first, let mv = pos.parseUciMove(firstUci) else { return nil }
        return EngineLine(rank: multipv, move: mv.uci(), san: pos.toSan(mv), evaluation: eval, depth: depth, pv: Array(pvMoves))
    }

    private func sendUci(_ cmd: String) {
        let escaped = cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript("window.sendUciCommand && window.sendUciCommand('\(escaped)');", completionHandler: nil)
        }
    }
}
