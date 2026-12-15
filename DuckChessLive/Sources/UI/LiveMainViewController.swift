import ReplayKit
import UIKit
import WebKit

/// Main iPhone/iPad 100% Auto Live-Only Workspace (v2.3 parity with Android v2.3):
/// - Mode 1: In-App Live Chess Browser (Chess.com / Lichess / Custom URL) with full click-through arrow & EvalBar overlay
/// - Mode 2: Floating PiP Window + ReplayKit Screen Broadcast companion for external App Store chess apps
final class LiveMainViewController: UIViewController, SettingsObserver, LiveStateObserver, FloatingHudUIView.Delegate, WKNavigationDelegate, UIScrollViewDelegate {
    private struct ReleaseUpdateInfo {
        let cleanVersion: String
        let downloadUrl: URL
    }

    private struct SmartPremove {
        let uci: String
        let san: String
        let reason: String
    }

    private static let githubLatestReleaseApi = "https://api.github.com/repos/duckconvitt/duckchess-ios/releases/latest"
    private static let updateLock = NSLock()
    private static var didStartUpdateCheck = false
    private static var cachedUpdateInfo: ReleaseUpdateInfo?

    private let settingsStore = SettingsStore.shared
    private let stateStore = LiveStateStore.shared
    private let engine = StockfishEngineService()
    private let gameTracker = GameStateTracker()
    private lazy var vision: DuckVisionEngine = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let url = dir?.appendingPathComponent("duckchess_theme_bank_v1.json")
        return DuckVisionEngine(themeBankUrl: url)
    }()
    private let pipController = PiPController()
    private let loopbackReceiver = LoopbackFrameReceiver()

    private let headerStack = UIStackView()
    private let topBar = UIStackView()
    private let updateBannerButton = UIButton(type: .system)
    private let workspaceContainer = UIView()
    private var chessWebView: WKWebView!
    private let boardOverlayView = BoardOverlayUIView()
    private let floatingHudView = FloatingHudUIView()

    private var scanTimer: Timer?
    private var scrollSettleWorkItem: DispatchWorkItem?
    private var isCapturingSnapshot = false
    private let visionQueue = DispatchQueue(label: "com.duckchess.live.vision", qos: .userInitiated)

    private var lastAppliedSettings: LiveSettings?
    private var latestUpdateUrl: URL?

    private var pendingSync = false
    private var pendingManualSync = false
    private var pendingScrollRelocate = false
    private var hasValidBoardSync = false
    private var detectedNormRect: NormalizedRect?
    private var cachedDetectedRegion: BoardDetector.DetectedRegion?
    private var currentSuggestions: [MoveSuggestion] = []
    private var currentArrowMask: [Bool]?

    private var prevFrameThumb: [UInt32]?
    private var lastEvaluatedThumb: [UInt32]?
    private var pendingConfirmFen: String?
    private var holdingPieceSinceSec: TimeInterval = 0
    private var liveFrameVerifyCounter: Int = 0
    private var needsFollowUpCheck = false
    private var staticSinceSec: TimeInterval = Date().timeIntervalSince1970
    private var lastAutoProbeSec: TimeInterval = 0
    private var lastHeartbeatSec: TimeInterval = 0
    private var lastFrameTickSec: TimeInterval = 0
    private var lastExternalBroadcastSec: TimeInterval = 0

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 15/255.0, green: 18/255.0, blue: 13/255.0, alpha: 1.0)

        setupTopBar()
        setupWorkspace()

        engine.attach(to: view)
        pipController.attach(to: view)

        lastAppliedSettings = settingsStore.settings
        settingsStore.addObserver(self)
        stateStore.addObserver(self)

        startLoopbackForExternalBroadcast()
        loadUrl(settingsStore.settings.customUrl)
        startAdaptiveScanLoop()
        checkForGitHubUpdateOnce()
    }

    deinit {
        scanTimer?.invalidate()
        scrollSettleWorkItem?.cancel()
        loopbackReceiver.stop()
        settingsStore.removeObserver(self)
        stateStore.removeObserver(self)
    }

    private func setupTopBar() {
        headerStack.axis = .vertical
        headerStack.spacing = 4
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(headerStack)

        topBar.axis = .horizontal
        topBar.alignment = .center
        topBar.spacing = 6
        topBar.translatesAutoresizingMaskIntoConstraints = false

        let chessComBtn = makeSitePill("Chess.com") { [weak self] in
            self?.loadUrl("https://www.chess.com/play/online")
        }
        let lichessBtn = makeSitePill("Lichess") { [weak self] in
            self?.loadUrl("https://lichess.org/")
        }
        let pipBtn = makeSitePill("PiP Nổi") { [weak self] in
            self?.togglePiPAndBroadcast()
        }
        let gearBtn = makeSitePill("⚙") { [weak self] in
            self?.hudDidTapOpenFullSettings()
        }

        let spacer = UIView()
        let headerLogo = UIImageView(image: UIImage(named: "DuckLogo"))
        headerLogo.contentMode = .scaleAspectFit
        headerLogo.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            headerLogo.widthAnchor.constraint(equalToConstant: 26),
            headerLogo.heightAnchor.constraint(equalToConstant: 26)
        ])

        let titleLbl = UILabel()
        titleLbl.text = "duckchess"
        titleLbl.font = UIFont.boldSystemFont(ofSize: 15)
        titleLbl.textColor = UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)

        [headerLogo, titleLbl, spacer, chessComBtn, lichessBtn, pipBtn, gearBtn].forEach {
            topBar.addArrangedSubview($0)
        }

        updateBannerButton.isHidden = true
        updateBannerButton.setTitleColor(UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0), for: .normal)
        updateBannerButton.titleLabel?.font = UIFont.boldSystemFont(ofSize: 12)
        updateBannerButton.titleLabel?.lineBreakMode = .byTruncatingTail
        updateBannerButton.contentHorizontalAlignment = .center
        updateBannerButton.backgroundColor = UIColor(red: 31/255.0, green: 42/255.0, blue: 20/255.0, alpha: 1.0)
        updateBannerButton.layer.cornerRadius = 9
        updateBannerButton.layer.borderWidth = 1
        updateBannerButton.layer.borderColor = UIColor(red: 164/255.0, green: 204/255.0, blue: 66/255.0, alpha: 1.0).cgColor
        updateBannerButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        updateBannerButton.addTarget(self, action: #selector(updateBannerTapped), for: .touchUpInside)
        let bannerHeight = updateBannerButton.heightAnchor.constraint(equalToConstant: 32)
        bannerHeight.priority = UILayoutPriority(999)

        headerStack.addArrangedSubview(topBar)
        headerStack.addArrangedSubview(updateBannerButton)

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 4),
            headerStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            headerStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            topBar.heightAnchor.constraint(equalToConstant: 36),
            bannerHeight
        ])
    }

    private func setupWorkspace() {
        workspaceContainer.translatesAutoresizingMaskIntoConstraints = false
        workspaceContainer.clipsToBounds = true
        view.addSubview(workspaceContainer)

        let wvConfig = WKWebViewConfiguration()
        wvConfig.preferences.javaScriptCanOpenWindowsAutomatically = false
        wvConfig.allowsInlineMediaPlayback = true
        wvConfig.websiteDataStore = .default()
        chessWebView = WKWebView(frame: .zero, configuration: wvConfig)
        chessWebView.translatesAutoresizingMaskIntoConstraints = false
        chessWebView.allowsBackForwardNavigationGestures = true
        chessWebView.navigationDelegate = self
        chessWebView.scrollView.delegate = self
        chessWebView.scrollView.contentInsetAdjustmentBehavior = .never
        workspaceContainer.addSubview(chessWebView)

        boardOverlayView.translatesAutoresizingMaskIntoConstraints = false
        workspaceContainer.addSubview(boardOverlayView)

        floatingHudView.delegate = self
        floatingHudView.frame = CGRect(x: 12, y: 12, width: 256, height: 46)
        workspaceContainer.addSubview(floatingHudView)

        NSLayoutConstraint.activate([
            workspaceContainer.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 4),
            workspaceContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            workspaceContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            workspaceContainer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),

            chessWebView.topAnchor.constraint(equalTo: workspaceContainer.topAnchor),
            chessWebView.leadingAnchor.constraint(equalTo: workspaceContainer.leadingAnchor),
            chessWebView.trailingAnchor.constraint(equalTo: workspaceContainer.trailingAnchor),
            chessWebView.bottomAnchor.constraint(equalTo: workspaceContainer.bottomAnchor),

            boardOverlayView.topAnchor.constraint(equalTo: workspaceContainer.topAnchor),
            boardOverlayView.leadingAnchor.constraint(equalTo: workspaceContainer.leadingAnchor),
            boardOverlayView.trailingAnchor.constraint(equalTo: workspaceContainer.trailingAnchor),
            boardOverlayView.bottomAnchor.constraint(equalTo: workspaceContainer.bottomAnchor)
        ])
    }

    private func loadUrl(_ rawUrl: String) {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let lower = trimmed.lowercased()
        let upgraded: String
        if lower.hasPrefix("https://") {
            upgraded = trimmed
        } else if lower.hasPrefix("http://") {
            upgraded = "https://" + String(trimmed.dropFirst(7))
        } else if trimmed.contains("://") || lower.hasPrefix("javascript:") || lower.hasPrefix("data:") || lower.hasPrefix("file:") {
            return
        } else {
            upgraded = "https://" + trimmed
        }

        guard var comps = URLComponents(string: upgraded),
              comps.scheme?.lowercased() == "https",
              let host = comps.host, !host.isEmpty,
              let targetUrl = comps.url else {
            return
        }

        // Strip query, fragment & credentials so OAuth tokens (?code=..., #access_token=...) never enter UserDefaults
        comps.scheme = "https"
        comps.user = nil
        comps.password = nil
        comps.query = nil
        comps.fragment = nil
        if comps.path.isEmpty {
            comps.path = "/"
        }
        let safePersistUrl = comps.url?.absoluteString ?? "https://\(host)/"
        if settingsStore.settings.customUrl != safePersistUrl {
            settingsStore.update { $0.customUrl = safePersistUrl }
        }

        hasValidBoardSync = false
        detectedNormRect = nil
        cachedDetectedRegion = nil
        currentSuggestions = []
        currentArrowMask = nil
        pendingScrollRelocate = false
        engine.stopCurrentSearch()
        resetLiveTrackingCache()
        boardOverlayView.setArrowsSuppressed(false)
        boardOverlayView.setBoardNormRect(nil)
        boardOverlayView.updateDisplay(
            suggestions: [],
            evaluation: nil,
            orientation: vision.orientation,
            showArrows: settingsStore.settings.showOverlayArrows,
            showEvalBar: false,
            arrowOpacityPercent: settingsStore.settings.arrowOpacityPercent
        )
        pendingSync = true
        chessWebView.load(URLRequest(url: targetUrl))
    }

    private func resetLiveTrackingCache() {
        prevFrameThumb = nil
        lastEvaluatedThumb = nil
        pendingConfirmFen = nil
        holdingPieceSinceSec = 0
        needsFollowUpCheck = false
    }

    private func isSensitiveAuthUrl(_ url: URL?) -> Bool {
        guard let url = url else { return false }
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        let sensitiveHosts = [
            "accounts.google.",
            "appleid.apple.com",
            "facebook.com",
            "auth0.com"
        ]
        if sensitiveHosts.contains(where: { host.contains($0) }) {
            return true
        }
        let sensitivePaths = [
            "/login",
            "/signin",
            "/sign-in",
            "/register",
            "/signup",
            "/auth",
            "/oauth",
            "/password",
            "/forgot",
            "/two-factor",
            "/2fa"
        ]
        return sensitivePaths.contains(where: { path.contains($0) })
    }

    private func clearWebSessionData() {
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        URLCache.shared.removeAllCachedResponses()
        let dataTypes = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: dataTypes, modifiedSince: .distantPast) { [weak self] in
            guard let self = self else { return }
            self.hasValidBoardSync = false
            self.detectedNormRect = nil
            self.cachedDetectedRegion = nil
            self.currentSuggestions = []
            self.currentArrowMask = nil
            self.engine.stopCurrentSearch()
            self.resetLiveTrackingCache()
            self.boardOverlayView.setArrowsSuppressed(false)
            self.boardOverlayView.setBoardNormRect(nil)
            self.boardOverlayView.updateDisplay(
                suggestions: [],
                evaluation: nil,
                orientation: self.vision.orientation,
                showArrows: self.settingsStore.settings.showOverlayArrows,
                showEvalBar: false,
                arrowOpacityPercent: self.settingsStore.settings.arrowOpacityPercent
            )
            self.stateStore.update {
                $0.boardNormRect = nil
                $0.analysis = nil
                $0.statusMessage = "Đã xoá phiên đăng nhập Web · Đang tải lại…"
            }
            self.pendingSync = true
            self.chessWebView.reload()
        }
    }

    private func togglePiPAndBroadcast() {
        if pipController.isActive {
            pipController.stopPiP()
            return
        }
        pipController.startPiP()

        // If Broadcast Extension is embedded (FullBroadcast build), show Apple's broadcast picker sheet
        if Bundle.main.builtInPlugInsURL.flatMap({ try? FileManager.default.contentsOfDirectory(atPath: $0.path) })?.isEmpty == false {
            let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
            picker.preferredExtension = "\(Bundle.main.bundleIdentifier ?? "com.duckchess.live").broadcast"
            picker.showsMicrophoneButton = false
            for sub in picker.subviews {
                if let btn = sub as? UIButton {
                    btn.sendActions(for: .touchUpInside)
                    break
                }
            }
        }
    }

    private func startLoopbackForExternalBroadcast() {
        loopbackReceiver.start { [weak self] jpegData in
            guard let self = self,
                  let img = UIImage(data: jpegData),
                  let raw = ImagePixelBuffer.extract(from: img) else { return }
            let now = Date().timeIntervalSince1970
            self.lastExternalBroadcastSec = now
            self.visionQueue.async {
                self.processFramePixels(raw.pixels, width: raw.width, height: raw.height, fromExternalBroadcast: true)
            }
        }
    }

    private func startAdaptiveScanLoop() {
        scanTimer?.invalidate()
        scanTimer = Timer.scheduledTimer(withTimeInterval: 0.055, repeats: true) { [weak self] _ in
            self?.tickWebSnapshot()
        }
    }

    private func tickWebSnapshot() {
        let now = Date().timeIntervalSince1970
        // Pause internal WKWebView snapshotting while external ReplayKit stream is actively feeding frames
        if (now - lastExternalBroadcastSec) < 1.5 {
            return
        }
        if pipController.isActive && UIApplication.shared.applicationState == .background {
            return
        }
        // Bank-grade privacy guard: never capture WKWebView pixels into RAM on Login / OAuth / Password / 2FA pages
        if isSensitiveAuthUrl(chessWebView.url) {
            return
        }

        let isGameOver = hasValidBoardSync && gameTracker.position.isGameOver()
        let idle = !needsFollowUpCheck && (now - staticSinceSec) > 2.0
        let minInterval: TimeInterval
        if pendingSync || pendingScrollRelocate {
            minInterval = 0.0
        } else if isGameOver {
            minInterval = 0.38
        } else if idle {
            minInterval = 0.11
        } else {
            minInterval = 0.055
        }
        if now - lastFrameTickSec < minInterval { return }
        if isCapturingSnapshot || chessWebView.bounds.width < 100 { return }

        lastFrameTickSec = now
        isCapturingSnapshot = true

        let snapConfig = WKSnapshotConfiguration()
        snapConfig.afterScreenUpdates = false
        snapConfig.snapshotWidth = NSNumber(value: Int(min(540, max(384, chessWebView.bounds.width))))

        chessWebView.takeSnapshot(with: snapConfig) { [weak self] image, _ in
            guard let self = self else { return }
            guard let image = image, let raw = ImagePixelBuffer.extract(from: image) else {
                self.isCapturingSnapshot = false
                return
            }
            self.visionQueue.async {
                self.processFramePixels(raw.pixels, width: raw.width, height: raw.height, fromExternalBroadcast: false)
                DispatchQueue.main.async {
                    self.isCapturingSnapshot = false
                }
            }
        }
    }

    private func currentRegionForFrame(width: Int, height: Int, norm: NormalizedRect) -> BoardDetector.DetectedRegion {
        let left = max(0, min(max(0, width - 1), Int((norm.left * Double(width)).rounded())))
        let top = max(0, min(max(0, height - 1), Int((norm.top * Double(height)).rounded())))
        let size = max(1, min(
            min(width - left, height - top),
            min(Int((norm.width * Double(width)).rounded()), Int((norm.height * Double(height)).rounded()))
        ))
        if let cached = cachedDetectedRegion,
           abs(cached.left - left) <= 2,
           abs(cached.top - top) <= 2,
           abs(cached.size - size) <= 2 {
            return cached
        }
        let reg = BoardDetector.DetectedRegion(left: left, top: top, size: size, confidence: 1.0)
        cachedDetectedRegion = reg
        return reg
    }

    private func processFramePixels(_ pixels: [UInt32], width: Int, height: Int, fromExternalBroadcast: Bool) {
        let now = Date().timeIntervalSince1970

        if pendingScrollRelocate && hasValidBoardSync && !pendingSync {
            pendingScrollRelocate = false
            if let norm = detectedNormRect {
                let curReg = currentRegionForFrame(width: width, height: height, norm: norm)
                if curReg.size >= 64 && BoardDetector.verifyCachedRegion(pixels: pixels, origW: width, origH: height, region: curReg) {
                    lastEvaluatedThumb = extractBoardThumb48(pixels, width: width, height: height, norm: norm)
                    DispatchQueue.main.async {
                        self.boardOverlayView.setArrowsSuppressed(false)
                    }
                    return
                }
            }
            if let relocated = BoardDetector.locateBoard(pixels: pixels, origW: width, origH: height), relocated.size >= 64 {
                cachedDetectedRegion = relocated
                let newNorm = NormalizedRect(
                    left: Double(relocated.left) / Double(width),
                    top: Double(relocated.top) / Double(height),
                    right: Double(relocated.left + relocated.size) / Double(width),
                    bottom: Double(relocated.top + relocated.size) / Double(height)
                )
                detectedNormRect = newNorm
                lastEvaluatedThumb = extractBoardThumb48(pixels, width: width, height: height, norm: newNorm)
                stateStore.update { $0.boardNormRect = newNorm }
                DispatchQueue.main.async {
                    self.boardOverlayView.setBoardNormRect(newNorm)
                    self.boardOverlayView.setArrowsSuppressed(false)
                    self.avoidHudOverlap(newNorm)
                }
                return
            } else {
                clearFailedSyncOverlay(norm: nil, statusMsg: "Đang tự tìm bàn cờ — hãy cuộn về bàn cờ…")
                return
            }
        }

        if pendingSync {
            let isManual = pendingManualSync
            pendingSync = false
            pendingManualSync = false
            pendingScrollRelocate = false
            handleSyncPixels(pixels, width: width, height: height, isManualUserSync: isManual)
            staticSinceSec = now
            return
        }

        if !hasValidBoardSync || detectedNormRect == nil {
            if now - lastAutoProbeSec >= 0.70 {
                lastAutoProbeSec = now
                if let probe = BoardDetector.locateBoard(pixels: pixels, origW: width, origH: height), probe.size >= 64 {
                    cachedDetectedRegion = probe
                    handleSyncPixels(pixels, width: width, height: height, isManualUserSync: false)
                    staticSinceSec = now
                }
            }
            return
        }

        guard let norm = detectedNormRect,
              let curThumb = extractBoardThumb48(pixels, width: width, height: height, norm: norm) else { return }

        let frameMotion: Float
        if let prevFrame = prevFrameThumb {
            frameMotion = maxSquareDiff48(prevFrame, curThumb)
        } else {
            frameMotion = 0
        }
        prevFrameThumb = curThumb

        // Wait for sliding piece / capture animation to settle completely before evaluating
        if frameMotion > 4.2 {
            staticSinceSec = now
            return
        }

        let deltaFromEvaluated: Float
        if let prevEval = lastEvaluatedThumb {
            deltaFromEvaluated = maxSquareDiff48(prevEval, curThumb)
        } else {
            deltaFromEvaluated = 999
        }
        let heartbeatDue = currentSuggestions.isEmpty && !gameTracker.position.isGameOver() && (now - lastHeartbeatSec) >= 0.60

        if deltaFromEvaluated > 2.4 || needsFollowUpCheck || heartbeatDue {
            handleLivePixels(
                pixels,
                width: width,
                height: height,
                norm: norm,
                curThumb: curThumb,
                nowSec: now,
                fromExternalBroadcast: fromExternalBroadcast
            )
        }
    }

    private func clearFailedSyncOverlay(norm: NormalizedRect?, statusMsg: String) {
        hasValidBoardSync = false
        detectedNormRect = norm
        if norm == nil {
            cachedDetectedRegion = nil
        }
        currentSuggestions = []
        currentArrowMask = nil
        engine.stopCurrentSearch()
        DispatchQueue.main.async {
            self.boardOverlayView.setArrowsSuppressed(false)
            self.boardOverlayView.setBoardNormRect(norm)
            self.boardOverlayView.updateDisplay(
                suggestions: [],
                evaluation: nil,
                orientation: self.vision.orientation,
                showArrows: self.settingsStore.settings.showOverlayArrows,
                showEvalBar: false,
                arrowOpacityPercent: self.settingsStore.settings.arrowOpacityPercent
            )
        }
        stateStore.update {
            $0.boardNormRect = norm
            $0.analysis = nil
            $0.learnedThemeCount = self.vision.learnedThemeCount
            $0.statusMessage = statusMsg
        }
    }

    private func handleSyncPixels(_ pixels: [UInt32], width: Int, height: Int, isManualUserSync: Bool) {
        let prevBoardFen = gameTracker.position.boardFen()
        let prevWhiteToMove = gameTracker.position.whiteToMove
        let wasSynced = hasValidBoardSync

        resetLiveTrackingCache()
        guard let reg = BoardDetector.locateBoard(pixels: pixels, origW: width, origH: height), reg.size >= 64 else {
            clearFailedSyncOverlay(norm: nil, statusMsg: "Đang tự tìm bàn cờ — hãy mở ván cờ…")
            return
        }

        cachedDetectedRegion = reg
        let norm = NormalizedRect(
            left: Double(reg.left) / Double(width),
            top: Double(reg.top) / Double(height),
            right: Double(reg.left + reg.size) / Double(width),
            bottom: Double(reg.top + reg.size) / Double(height)
        )
        detectedNormRect = norm

        let canonical = vision.cropAndCanonicalize(pixels: pixels, w: width, h: height, left: reg.left, top: reg.top, size: reg.size)
        if let opening = vision.inferOpeningPosition(canonicalPixels: canonical, maxPlies: 5, arrowMask: nil) {
            let pos = ChessPosition.fromFen(opening.fen) ?? ChessPosition.start()
            vision.calibrate(canonicalPixels: canonical, boardFen: pos.boardFen(), ori: opening.orientation, arrowMask: nil)
            gameTracker.reset(pos, lastMove: opening.movesUci.last)
            hasValidBoardSync = true
            lastEvaluatedThumb = extractBoardThumb48(pixels, width: width, height: height, norm: norm)
            let msg = opening.movesUci.isEmpty
                ? "Đã đồng bộ bàn đầu · Tự học bộ cờ"
                : "Đã đồng bộ (\(opening.movesUci.count) nước đầu) · Tự học bộ cờ"
            publishPositionUpdate(norm: norm, statusMsg: msg)
            runEngineForCurrentPosition()
            return
        }

        // Mid-game 100% auto sync: evaluate both White & Black orientations via recognizeBestOrientation
        let preferredOri: String? = (wasSynced && !isManualUserSync) ? vision.orientation : nil
        let rec = vision.recognizeBestOrientation(
            canonicalPixels: canonical,
            arrowMask: nil,
            preferredOrientation: preferredOri
        )
        let reconciled = gameTracker.reconcilePiecePlacement(
            observedBoardFen: rec.boardFen,
            highlightedSquares: rec.highlightedPair,
            singleHighlightSquare: rec.singleHighlightSquare,
            observedWhiteMask: rec.whiteBitboard,
            observedBlackMask: rec.blackBitboard,
            maxSquareMismatches: 1,
            maxPlies: 4,
            allowFuzzyOrMultiPlyCommit: true
        )

        let needFullResync: Bool
        if isManualUserSync {
            needFullResync = reconciled.outcome != .advanced
        } else if reconciled.outcome == .unchanged {
            gameTracker.correctTurnFromHighlight(rec.highlightedPair, singleHighlightSquare: rec.singleHighlightSquare)
            needFullResync = false
        } else {
            needFullResync = reconciled.outcome != .advanced
        }

        if !needFullResync {
            gameTracker.correctTurnFromHighlight(rec.highlightedPair, singleHighlightSquare: rec.singleHighlightSquare)
        } else {
            let obsPos = ChessPosition.fromFen("\(rec.boardFen) w - - 0 1")
            let geoHl = obsPos.flatMap { inferGeometricHighlightMove(pos: $0, hl: rec.highlightedPair) }
            let inferredTurn = resolveSyncTurn(
                boardFen: rec.boardFen,
                hl: rec.highlightedPair,
                isManualUserSync: isManualUserSync,
                prevBoardFen: prevBoardFen,
                prevWhiteToMove: prevWhiteToMove,
                wasSynced: wasSynced
            )
            let synced = gameTracker.resyncPiecePlacement(
                boardFen: rec.boardFen,
                whiteToMove: inferredTurn,
                lastMove: geoHl?.0,
                turnAmbiguous: geoHl == nil
            )

            if !synced {
                clearFailedSyncOverlay(norm: norm, statusMsg: "Chưa rõ thế cờ — hãy mở bàn cờ rõ nét và bấm ↻")
                return
            }
        }

        hasValidBoardSync = true
        lastEvaluatedThumb = extractBoardThumb48(pixels, width: width, height: height, norm: norm)
        let turnLabel = gameTracker.position.whiteToMove ? "Lượt Trắng" : "Lượt Đen"
        let syncLabel = isManualUserSync
            ? "Đã đồng bộ lại (\(turnLabel))"
            : "Đã tự đồng bộ giữa ván"
        publishPositionUpdate(norm: norm, statusMsg: syncLabel)
        runEngineForCurrentPosition()
    }

    private func handleLivePixels(
        _ pixels: [UInt32],
        width: Int,
        height: Int,
        norm: NormalizedRect,
        curThumb: [UInt32],
        nowSec: TimeInterval,
        fromExternalBroadcast: Bool
    ) {
        lastHeartbeatSec = nowSec
        let region = currentRegionForFrame(width: width, height: height, norm: norm)
        guard region.size >= 64 else { return }

        liveFrameVerifyCounter &+= 1
        if liveFrameVerifyCounter % 8 == 0 {
            if !BoardDetector.verifyCachedRegion(pixels: pixels, origW: width, origH: height, region: region) {
                cachedDetectedRegion = nil
                pendingScrollRelocate = true
                return
            }
        }

        let canonical = vision.cropAndCanonicalize(
            pixels: pixels,
            w: width,
            h: height,
            left: region.left,
            top: region.top,
            size: region.size
        )
        let activeMask: [Bool]? = fromExternalBroadcast ? nil : nil
        let rec = vision.recognize(canonicalPixels: canonical, arrowMask: activeMask)

        // Instant detection of New Game / Board Reset (32 pieces restored after captures)
        let obsCount = rec.occupiedBitboard.nonzeroBitCount
        let curCount = gameTracker.position.occupiedBitboard.nonzeroBitCount
        if obsCount == 32 && curCount <= 29 {
            pendingSync = true
            return
        }

        let secondConfirmReady = (pendingConfirmFen != nil && pendingConfirmFen == rec.boardFen)
        var res = gameTracker.reconcilePiecePlacement(
            observedBoardFen: rec.boardFen,
            highlightedSquares: rec.highlightedPair,
            singleHighlightSquare: rec.singleHighlightSquare,
            observedWhiteMask: rec.whiteBitboard,
            observedBlackMask: rec.blackBitboard,
            maxSquareMismatches: 1,
            maxPlies: 4,
            allowFuzzyOrMultiPlyCommit: secondConfirmReady
        )

        if res.outcome == .holdingPiece {
            if holdingPieceSinceSec == 0 {
                holdingPieceSinceSec = nowSec
            }
            if nowSec - holdingPieceSinceSec <= 0.85 {
                // Never commit lastEvaluatedThumb on .holdingPiece; escalate after 0.85s so post-capture misreads never freeze!
                pendingConfirmFen = nil
                needsFollowUpCheck = true
                return
            } else {
                res = GameStateTracker.ReconciliationResult(
                    outcome: .rejected,
                    position: gameTracker.position,
                    lastMoveUci: gameTracker.lastMoveUci,
                    lastMoveSan: gameTracker.lastMoveSan,
                    detail: "Quá thời gian giữ quân (>0.85s)"
                )
            }
        } else {
            holdingPieceSinceSec = 0
        }

        if res.outcome == .premoveQueued {
            pendingConfirmFen = nil
            needsFollowUpCheck = false
            lastEvaluatedThumb = curThumb
            stateStore.update { $0.statusMessage = "Đã đặt Premove · Chờ đối thủ đi" }
            return
        }

        if res.outcome == .rejected && rec.occupiedBitboard != 0 {
            let occRes = gameTracker.reconcileOccupancyAndColors(
                whiteMask: rec.whiteBitboard,
                blackMask: rec.blackBitboard,
                highlightedSquares: rec.highlightedPair,
                singleHighlightSquare: rec.singleHighlightSquare,
                maxPlies: 4,
                maxMismatches: 1,
                allowFuzzyOrMultiPlyCommit: secondConfirmReady
            )
            if occRes.outcome == .holdingPiece {
                if holdingPieceSinceSec == 0 {
                    holdingPieceSinceSec = nowSec
                }
                if nowSec - holdingPieceSinceSec <= 0.85 {
                    pendingConfirmFen = nil
                    needsFollowUpCheck = true
                    return
                }
            } else if occRes.outcome == .premoveQueued {
                pendingConfirmFen = nil
                needsFollowUpCheck = false
                lastEvaluatedThumb = curThumb
                stateStore.update { $0.statusMessage = "Đã đặt Premove · Chờ đối thủ đi" }
                return
            } else {
                res = occRes
            }
        }

        // Fast auto-switch when starting a new game or flipping colors early (28..32 pieces)
        if res.outcome == .rejected && obsCount >= 28 {
            if let possibleNewGame = vision.inferOpeningPosition(canonicalPixels: canonical, maxPlies: 5, arrowMask: activeMask),
               (possibleNewGame.orientation != vision.orientation || possibleNewGame.boardFen != gameTracker.position.boardFen()),
               let newPos = ChessPosition.fromFen(possibleNewGame.fen) {
                vision.calibrate(canonicalPixels: canonical, boardFen: newPos.boardFen(), ori: possibleNewGame.orientation, arrowMask: activeMask)
                gameTracker.reset(newPos, lastMove: possibleNewGame.movesUci.last)
                pendingConfirmFen = nil
                holdingPieceSinceSec = 0
                needsFollowUpCheck = false
                lastEvaluatedThumb = curThumb
                staticSinceSec = nowSec
                let sideTxt = possibleNewGame.orientation == "white" ? "Quân Trắng" : "Quân Đen"
                publishPositionUpdate(
                    norm: norm,
                    statusMsg: "Tự nhận ván mới (\(sideTxt))"
                )
                runEngineForCurrentPosition()
                return
            }
        }

        if res.needsSecondConfirmation {
            pendingConfirmFen = rec.boardFen
            needsFollowUpCheck = true
            return
        }

        switch res.outcome {
        case .unchanged:
            pendingConfirmFen = nil
            holdingPieceSinceSec = 0
            needsFollowUpCheck = false
            lastEvaluatedThumb = curThumb
            if gameTracker.correctTurnFromHighlight(rec.highlightedPair, singleHighlightSquare: rec.singleHighlightSquare) {
                publishPositionUpdate(norm: norm, statusMsg: "Đã tự chuẩn hoá lượt đi")
                runEngineForCurrentPosition()
            }
        case .advanced:
            pendingConfirmFen = nil
            holdingPieceSinceSec = 0
            needsFollowUpCheck = false
            lastEvaluatedThumb = curThumb
            staticSinceSec = nowSec
            publishPositionUpdate(norm: norm, statusMsg: "Đã nhận \(res.lastMoveSan ?? res.lastMoveUci ?? "")")
            runEngineForCurrentPosition()
        default:
            pendingConfirmFen = nil
            needsFollowUpCheck = true
            if !BoardDetector.verifyCachedRegion(pixels: pixels, origW: width, origH: height, region: region) {
                cachedDetectedRegion = nil
                pendingScrollRelocate = true
                return
            }
            let obsPos = ChessPosition.fromFen("\(rec.boardFen) w - - 0 1")
            let isPlausible = obsPos != nil &&
                obsPos!.isPlausiblePieceCounts() &&
                (rec.occupiedBitboard == 0 || rec.occupiedBitboard == obsPos!.occupiedBitboard)
            if gameTracker.shouldAutoResync(observedBoardFen: rec.boardFen, isPlausible: isPlausible, nowSec: nowSec) {
                pendingSync = true
            }
        }
    }

    private func inferGeometricHighlightMove(pos: ChessPosition, hl: (Int, Int)?) -> (String, Bool)? {
        guard let hl = hl else { return nil }
        let p1 = pos.pieceAt(hl.0)
        let p2 = pos.pieceAt(hl.1)
        if (p1 == ".") == (p2 == ".") { return nil }
        let src = (p1 == ".") ? hl.0 : hl.1
        let dst = (p1 == ".") ? hl.1 : hl.0
        let movedPiece = pos.pieceAt(dst)
        guard ChessPosition.matchesMoveGeometry(piece: movedPiece, from: src, to: dst) else { return nil }
        let uci = "\(ChessPosition.squareName(src))\(ChessPosition.squareName(dst))"
        return (uci, !movedPiece.isUppercase)
    }

    private func resolveSyncTurn(
        boardFen: String,
        hl: (Int, Int)?,
        isManualUserSync: Bool,
        prevBoardFen: String,
        prevWhiteToMove: Bool,
        wasSynced: Bool
    ) -> Bool {
        guard let pos = ChessPosition.fromFen("\(boardFen) w - - 0 1") else { return true }
        if pos.isInCheck(white: true) { return true }
        if pos.isInCheck(white: false) { return false }

        let playerIsWhite = (vision.orientation == "white")
        if let geoHl = inferGeometricHighlightMove(pos: pos, hl: hl) {
            let hlNextTurn = geoHl.1
            if isManualUserSync && wasSynced && boardFen == prevBoardFen &&
                prevWhiteToMove == hlNextTurn && prevWhiteToMove != playerIsWhite {
                return playerIsWhite
            }
            return hlNextTurn
        }
        return playerIsWhite
    }

    private func publishPositionUpdate(norm: NormalizedRect, statusMsg: String) {
        let pos = gameTracker.position
        let checkSq: String? = pos.isInCheck() ? {
            let k = pos.kingSquare(white: pos.whiteToMove)
            return k >= 0 ? ChessPosition.squareName(k) : nil
        }() : nil

        currentSuggestions = []
        currentArrowMask = nil

        DispatchQueue.main.async {
            self.boardOverlayView.setBoardNormRect(norm)
            self.boardOverlayView.setArrowsSuppressed(false)
            self.boardOverlayView.updateDisplay(
                suggestions: [],
                evaluation: self.stateStore.current.analysis?.evaluation,
                orientation: self.vision.orientation,
                showArrows: self.settingsStore.settings.showOverlayArrows,
                showEvalBar: self.settingsStore.settings.showOverlayEvalBar,
                arrowOpacityPercent: self.settingsStore.settings.arrowOpacityPercent
            )
            self.avoidHudOverlap(norm)
        }

        stateStore.update {
            $0.isTracking = true
            $0.fen = pos.toFen()
            $0.boardFen = pos.boardFen()
            $0.orientation = self.vision.orientation
            $0.whiteToMove = pos.whiteToMove
            $0.fullmoveNumber = pos.fullmoveNumber
            $0.lastMoveUci = self.gameTracker.lastMoveUci
            $0.checkSquare = checkSq
            $0.statusMessage = statusMsg
            $0.learnedThemeCount = self.vision.learnedThemeCount
            $0.boardNormRect = norm
        }
    }

    private func runEngineForCurrentPosition() {
        let pos = gameTracker.position
        let expectedFen = pos.toFen()
        let cfg = settingsStore.settings

        if pos.isGameOver() {
            engine.stopCurrentSearch()
            let termEval: EvalScore = pos.isInCheck()
                ? EvalScore(type: .mate, value: pos.whiteToMove ? -1 : 1)
                : EvalScore(type: .cp, value: 0)
            let snap = AnalysisSnapshot(
                fen: expectedFen,
                bestMove: nil,
                bestSan: nil,
                evaluation: termEval,
                depth: 0,
                suggestions: []
            )
            currentSuggestions = []
            currentArrowMask = nil
            DispatchQueue.main.async {
                guard self.gameTracker.position.toFen() == expectedFen else { return }
                self.boardOverlayView.updateDisplay(
                    suggestions: [],
                    evaluation: termEval,
                    orientation: self.vision.orientation,
                    showArrows: cfg.showOverlayArrows,
                    showEvalBar: cfg.showOverlayEvalBar,
                    arrowOpacityPercent: cfg.arrowOpacityPercent
                )
                self.stateStore.update {
                    $0.analysis = snap
                    $0.statusMessage = pos.isCheckmate()
                        ? "Chiếu hết · Đang chờ ván mới…"
                        : "Hoà cờ · Đang chờ ván mới…"
                }
            }
            return
        }

        let playerIsWhite = (vision.orientation == "white")
        let isPlayerTurn = (pos.whiteToMove == playerIsWhite)

        let openingKey = pos.whiteToMove ? cfg.whiteOpeningKey : cfg.blackOpeningKey
        let movetime = isPlayerTurn ? cfg.movetimeMs : min(cfg.movetimeMs, 160)
        let multipv = isPlayerTurn ? cfg.moveCount : 1

        engine.analyzeAsync(pos: pos, movetimeMs: movetime, multipv: multipv, elo: cfg.elo) { [weak self] rawSnap in
            guard let self = self, self.gameTracker.position.toFen() == expectedFen else { return }

            let finalSnap: AnalysisSnapshot
            if isPlayerTurn {
                let withBook = !openingKey.isEmpty
                    ? OpeningBook.applyOpeningPreference(pos: pos, suggestions: rawSnap.suggestions, openingKey: openingKey)
                    : rawSnap.suggestions
                let clipped = Array(withBook.prefix(cfg.moveCount))
                finalSnap = AnalysisSnapshot(
                    fen: rawSnap.fen,
                    bestMove: clipped.first?.move ?? rawSnap.bestMove,
                    bestSan: clipped.first?.san ?? rawSnap.bestSan,
                    evaluation: rawSnap.evaluation,
                    depth: rawSnap.depth,
                    suggestions: clipped
                )
            } else {
                let premove = self.computeSmartPremove(pos: pos)
                let premoveList = premove.map {
                    [MoveSuggestion(move: $0.uci, san: $0.san, category: .premove, reason: $0.reason)]
                } ?? []
                finalSnap = AnalysisSnapshot(
                    fen: rawSnap.fen,
                    bestMove: premove?.uci ?? "Chờ đối thủ",
                    bestSan: premove?.san ?? "Chờ đối thủ",
                    evaluation: rawSnap.evaluation,
                    depth: rawSnap.depth,
                    suggestions: premoveList,
                    isPremove: premove != nil
                )
            }

            self.currentSuggestions = finalSnap.suggestions
            self.currentArrowMask = GeometricArrowMask.buildMask(
                boardSize: DuckVisionEngine.boardSize,
                orientation: self.vision.orientation,
                suggestions: finalSnap.suggestions,
                showArrows: cfg.showOverlayArrows
            )

            DispatchQueue.main.async {
                guard self.gameTracker.position.toFen() == expectedFen else { return }
                self.boardOverlayView.updateDisplay(
                    suggestions: finalSnap.suggestions,
                    evaluation: finalSnap.evaluation,
                    orientation: self.vision.orientation,
                    showArrows: cfg.showOverlayArrows,
                    showEvalBar: cfg.showOverlayEvalBar,
                    arrowOpacityPercent: cfg.arrowOpacityPercent
                )
                self.stateStore.update {
                    let topSuggestion = finalSnap.suggestions.first
                    let topReason = topSuggestion?.reason ?? ""
                    let baseMoveTxt = finalSnap.bestSan ?? finalSnap.bestMove ?? "-"
                    let moveTxt: String
                    if let promoVn = topSuggestion?.promotionVietnameseLabel() {
                        moveTxt = "\(baseMoveTxt) (\(promoVn))"
                    } else {
                        moveTxt = baseMoveTxt
                    }
                    $0.analysis = finalSnap
                    if isPlayerTurn {
                        if topReason.contains("Alien Gambit") {
                            $0.statusMessage = "\(topReason): \(moveTxt)"
                        } else if topReason == "Trong sách khai cuộc" {
                            $0.statusMessage = "Sách khai cuộc: \(moveTxt)"
                        } else {
                            $0.statusMessage = "Gợi ý: \(moveTxt)"
                        }
                    } else {
                        $0.statusMessage = finalSnap.isPremove
                            ? (topSuggestion?.reason ?? "Premove sẵn sàng")
                            : "Lượt đối thủ · Đang theo dõi"
                    }
                }
            }
        }
    }

    private func computeSmartPremove(pos: ChessPosition) -> SmartPremove? {
        let replies = pos.legalMoves()
        guard !replies.isEmpty else { return nil }
        if replies.count == 1 {
            let only = replies[0]
            let after = pos.applyMove(only)
            if after.isGameOver() { return nil }
            let quick = engine.analyzeTacticalQuick(pos: after, movetimeMs: 140)
            guard let bm = quick.bestMove, let mv = after.parseUciMove(bm) else { return nil }
            let san = after.toSan(mv)
            return SmartPremove(
                uci: bm,
                san: san,
                reason: "Premove \(san) · đối thủ chỉ có \(pos.toSan(only))"
            )
        }
        guard let mating = MoveQualityClassifier.findMatingPremove(pos: pos) else { return nil }
        let sampleAfter = pos.applyMove(replies[0])
        let san = sampleAfter.parseUciMove(mating.0).map { sampleAfter.toSan($0) } ?? mating.0
        return SmartPremove(
            uci: mating.0,
            san: san,
            reason: mating.1
        )
    }

    private func extractBoardThumb48(_ pixels: [UInt32], width: Int, height: Int, norm: NormalizedRect) -> [UInt32]? {
        let thumb = 48
        let l = max(0, min(width - 1, Int((norm.left * Double(width)).rounded())))
        let t = max(0, min(height - 1, Int((norm.top * Double(height)).rounded())))
        let rw = max(1, min(width - l, Int((norm.width * Double(width)).rounded())))
        let rh = max(1, min(height - t, Int((norm.height * Double(height)).rounded())))
        guard rw >= 32, rh >= 32 else { return nil }

        var small = [UInt32](repeating: 0, count: thumb * thumb)
        let stepX = Float(rw) / Float(thumb)
        let stepY = Float(rh) / Float(thumb)
        for y in 0..<thumb {
            let py = max(0, min(height - 1, t + Int((Float(y) + 0.5) * stepY)))
            let rowOff = py * width
            for x in 0..<thumb {
                let px = max(0, min(width - 1, l + Int((Float(x) + 0.5) * stepX)))
                small[y * thumb + x] = pixels[rowOff + px]
            }
        }
        return small
    }

    private func maxSquareDiff48(_ a: [UInt32], _ b: [UInt32]) -> Float {
        var maxSq: Float = 0
        for sr in 0..<8 {
            let yBase = sr * 6
            for sc in 0..<8 {
                let xBase = sc * 6
                var sqSum = 0
                for dy in 1...4 {
                    let rowOff = (yBase + dy) * 48 + xBase
                    for dx in 1...4 {
                        let c1 = a[rowOff + dx]
                        let c2 = b[rowOff + dx]
                        let r1 = Int((c1 >> 16) & 0xFF), g1 = Int((c1 >> 8) & 0xFF), b1 = Int(c1 & 0xFF)
                        let r2 = Int((c2 >> 16) & 0xFF), g2 = Int((c2 >> 8) & 0xFF), b2 = Int(c2 & 0xFF)
                        sqSum += abs(r1 - r2) + abs(g1 - g2) + abs(b1 - b2)
                    }
                }
                let sqMean = Float(sqSum) / 48.0
                if sqMean > maxSq { maxSq = sqMean }
            }
        }
        return maxSq
    }

    private func avoidHudOverlap(_ norm: NormalizedRect) {
        let bh = workspaceContainer.bounds.height
        guard bh > 0 else { return }
        let boardTop = CGFloat(norm.top) * bh
        let boardBot = CGFloat(norm.bottom) * bh
        let hudFrame = floatingHudView.frame
        if !(hudFrame.maxY <= boardTop || hudFrame.minY >= boardBot) {
            let targetY = boardTop >= hudFrame.height + 16
                ? (boardTop - hudFrame.height - 12)
                : min(max(6, bh - hudFrame.height - 8), boardBot + 10)
            floatingHudView.frame.origin.y = max(6, targetY)
        }
    }

    // MARK: - WKNavigationDelegate & UIScrollViewDelegate
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url,
              let scheme = url.scheme?.lowercased() else {
            decisionHandler(.cancel)
            return
        }
        if scheme == "https" {
            decisionHandler(.allow)
            return
        }
        if scheme == "http" {
            decisionHandler(.cancel)
            if navigationAction.targetFrame?.isMainFrame != false,
               var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                comps.scheme = "https"
                if let upgraded = comps.url, upgraded.host?.isEmpty == false {
                    webView.load(URLRequest(url: upgraded))
                }
            }
            return
        }
        if scheme == "about" && url.absoluteString == "about:blank" && navigationAction.targetFrame?.isMainFrame == false {
            decisionHandler(.allow)
            return
        }
        // Strictly block javascript:, file:, data:, itms-apps:, chesscom:, and custom deep-link schemes
        decisionHandler(.cancel)
    }

    func webView(
        _ webView: WKWebView,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        // Never bypass invalid or MITM TLS certificates on user accounts
        completionHandler(.performDefaultHandling, nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pendingSync = true
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === chessWebView?.scrollView else { return }
        boardOverlayView.setArrowsSuppressed(true)
        scrollSettleWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.boardOverlayView.setArrowsSuppressed(false)
            if self.hasValidBoardSync {
                self.pendingScrollRelocate = true
            } else {
                self.pendingSync = true
            }
        }
        scrollSettleWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    // MARK: - In-App GitHub Release Update Banner
    private func bindUpdateBanner(_ info: ReleaseUpdateInfo) {
        latestUpdateUrl = info.downloadUrl
        updateBannerButton.setTitle("🔔 Đã có bản mới v\(info.cleanVersion) · Bấm tải cập nhật", for: .normal)
        updateBannerButton.isHidden = false
    }

    @objc private func updateBannerTapped() {
        guard let url = latestUpdateUrl else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private func checkForGitHubUpdateOnce() {
        LiveMainViewController.updateLock.lock()
        if let cached = LiveMainViewController.cachedUpdateInfo {
            LiveMainViewController.updateLock.unlock()
            bindUpdateBanner(cached)
            return
        }
        if LiveMainViewController.didStartUpdateCheck {
            LiveMainViewController.updateLock.unlock()
            return
        }
        LiveMainViewController.didStartUpdateCheck = true
        LiveMainViewController.updateLock.unlock()

        let localVer = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "2.3"
        guard let apiUrl = URL(string: LiveMainViewController.githubLatestReleaseApi) else { return }

        var req = URLRequest(url: apiUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.0)
        req.httpMethod = "GET"
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("duckchess-ios/\(localVer)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            guard error == nil,
                  let http = response as? HTTPURLResponse,
                  http.statusCode == 200,
                  let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return
            }

            let tagName = ((json["tag_name"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let htmlUrl = ((json["html_url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var ipaUrl = ""
            if let assets = json["assets"] as? [[String: Any]] {
                for asset in assets {
                    let name = ((asset["name"] as? String) ?? "").lowercased()
                    let dl = ((asset["browser_download_url"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !dl.isEmpty && (name.hasSuffix(".ipa") || dl.lowercased().hasSuffix(".ipa")) {
                        ipaUrl = dl
                        break
                    }
                }
            }

            let targetUrlStr = ipaUrl.isEmpty ? htmlUrl : ipaUrl
            let isTrustedUrl = targetUrlStr.hasPrefix("https://github.com/duckconvitt/") ||
                targetUrlStr.hasPrefix("https://objects.githubusercontent.com/")
            guard !tagName.isEmpty,
                  isTrustedUrl,
                  LiveMainViewController.isRemoteVersionNewer(remoteTag: tagName, localVersion: localVer),
                  let targetUrl = URL(string: targetUrlStr) else {
                return
            }

            let cleanVer = LiveMainViewController.extractCleanVersion(tagName)
            let displayVer = cleanVer.isEmpty
                ? tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                : cleanVer
            let info = ReleaseUpdateInfo(cleanVersion: displayVer, downloadUrl: targetUrl)

            LiveMainViewController.updateLock.lock()
            LiveMainViewController.cachedUpdateInfo = info
            LiveMainViewController.updateLock.unlock()

            DispatchQueue.main.async {
                self?.bindUpdateBanner(info)
            }
        }.resume()
    }

    private static func extractCleanVersion(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        var result = ""
        for ch in trimmed {
            if ch.isNumber || ch == "." {
                result.append(ch)
            } else if !result.isEmpty {
                break
            }
        }
        return result.trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    private static func parseSemVerTuple(_ raw: String) -> [Int] {
        let cleaned = extractCleanVersion(raw)
        guard !cleaned.isEmpty else { return [] }
        return cleaned.split(separator: ".").compactMap { Int($0) }
    }

    private static func isRemoteVersionNewer(remoteTag: String, localVersion: String) -> Bool {
        let remote = parseSemVerTuple(remoteTag)
        let local = parseSemVerTuple(localVersion)
        guard !remote.isEmpty, !local.isEmpty else { return false }
        let count = max(remote.count, local.count)
        for idx in 0..<count {
            let r = idx < remote.count ? remote[idx] : 0
            let l = idx < local.count ? local[idx] : 0
            if r != l { return r > l }
        }
        return false
    }

    // MARK: - Observers & HUD Delegate
    func settingsDidChange(_ settings: LiveSettings) {
        let prev = lastAppliedSettings
        lastAppliedSettings = settings
        let needReanalysis = settings.requiresEngineReanalysis(previous: prev)

        let snap = stateStore.current
        boardOverlayView.updateDisplay(
            suggestions: currentSuggestions,
            evaluation: snap.analysis?.evaluation,
            orientation: snap.orientation,
            showArrows: settings.showOverlayArrows,
            showEvalBar: settings.showOverlayEvalBar,
            arrowOpacityPercent: settings.arrowOpacityPercent
        )
        floatingHudView.render(snap)
        if needReanalysis && hasValidBoardSync && !gameTracker.position.isGameOver() && gameTracker.position.toFen() == snap.fen {
            runEngineForCurrentPosition()
        }
    }

    func liveStateDidChange(_ snapshot: LiveStatusSnapshot) {
        floatingHudView.render(snapshot)
        pipController.update(snapshot: snapshot)
    }

    func hudDidTapSync() {
        pendingManualSync = true
        pendingSync = true
    }

    func hudDidTapOpenFullSettings() {
        let sheet = SettingsSheetViewController()
        sheet.onClearThemes = { [weak self] in
            self?.vision.clearThemeBank()
            self?.stateStore.update { $0.learnedThemeCount = 0 }
        }
        sheet.onClearWebSession = { [weak self] in
            self?.clearWebSessionData()
        }
        sheet.onLoadCustomUrl = { [weak self] url in
            self?.loadUrl(url)
        }
        let nav = UINavigationController(rootViewController: sheet)
        nav.navigationBar.barStyle = .black
        nav.navigationBar.tintColor = UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)
        present(nav, animated: true)
    }

    private func makeSitePill(_ title: String, action: @escaping () -> Void) -> UIButton {
        let btn = PillClosureButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(UIColor(red: 232/255.0, green: 235/255.0, blue: 226/255.0, alpha: 1.0), for: .normal)
        btn.titleLabel?.font = UIFont.boldSystemFont(ofSize: 12)
        btn.backgroundColor = UIColor(red: 30/255.0, green: 36/255.0, blue: 26/255.0, alpha: 1.0)
        btn.layer.cornerRadius = 8
        btn.layer.borderWidth = 1
        btn.layer.borderColor = UIColor(red: 54/255.0, green: 65/255.0, blue: 45/255.0, alpha: 1.0).cgColor
        btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 9, bottom: 5, right: 9)
        btn.onTap = action
        return btn
    }
}

private final class PillClosureButton: UIButton {
    var onTap: (() -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        addTarget(self, action: #selector(fired), for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func fired() { onTap?() }
}
