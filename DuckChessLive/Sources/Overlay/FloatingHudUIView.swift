import UIKit

/// Minimalist, 100% auto-detecting draggable floating HUD inside the iOS Live Workspace (v1.9 parity with Android v1.9):
/// - Expanded Pill: 🦆 + Eval & Best Move | ↻ Sync | ⚙ Quick Popover | − Collapse Bubble
/// - Quick Popover (⚙): ELO Slider + Mũi tên / Eval Bar toggles + Inline Khai cuộc Trắng & Khai cuộc Đen pickers + ⋯ Full Settings
/// - Collapsed Bubble: Pure 48pt golden-bordered DuckChess badge logo, tap to expand
final class FloatingHudUIView: UIView, UIGestureRecognizerDelegate {
    protocol Delegate: AnyObject {
        func hudDidTapSync()
        func hudDidTapOpenFullSettings()
    }

    weak var delegate: Delegate?
    private let settingsStore = SettingsStore.shared

    private let rootStack = UIStackView()
    private let pillStack = UIStackView()
    private let quickPanel = UIStackView()
    private let bubbleImageView = UIImageView()

    private let summaryLabel = UILabel()
    private let statusLabel = UILabel()
    private let eloValueLabel = UILabel()
    private let eloSlider = UISlider()
    private let arrowsToggleBtn = ActionClosureButton(type: .system)
    private let evalBarToggleBtn = ActionClosureButton(type: .system)
    private let whiteOpeningBtn = ActionClosureButton(type: .system)
    private let blackOpeningBtn = ActionClosureButton(type: .system)
    private let openingDropdownScroll = UIScrollView()
    private let openingDropdownList = UIStackView()

    private var isCollapsed = false
    private var isQuickOpen = false
    private var activeOpeningPickerSide: String? = nil // "white", "black", or nil
    private var panStartCenter: CGPoint = .zero
    private let expandedBgColor = UIColor(red: 20/255.0, green: 24/255.0, blue: 18/255.0, alpha: 0.96)

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUi()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUi() {
        backgroundColor = expandedBgColor
        layer.cornerRadius = 14
        layer.borderWidth = 1
        layer.borderColor = UIColor(red: 119/255.0, green: 142/255.0, blue: 55/255.0, alpha: 1.0).cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.42
        layer.shadowRadius = 7
        layer.shadowOffset = CGSize(width: 0, height: 3)

        let logoImg = UIImage(named: "DuckLogo")
        let pillLogo = UIImageView(image: logoImg)
        pillLogo.contentMode = .scaleAspectFit
        pillLogo.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            pillLogo.widthAnchor.constraint(equalToConstant: 26),
            pillLogo.heightAnchor.constraint(equalToConstant: 26)
        ])

        summaryLabel.font = UIFont.boldSystemFont(ofSize: 12.5)
        summaryLabel.textColor = UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)
        summaryLabel.text = "0.0 · -"

        statusLabel.font = UIFont.systemFont(ofSize: 9.5)
        statusLabel.textColor = UIColor(red: 157/255.0, green: 168/255.0, blue: 147/255.0, alpha: 1.0)
        statusLabel.text = "Tự động theo dõi bàn cờ"
        statusLabel.lineBreakMode = .byTruncatingTail

        let textStack = UIStackView(arrangedSubviews: [summaryLabel, statusLabel])
        textStack.axis = .vertical
        textStack.spacing = 1
        textStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let syncBtn = makeBtn("↻", color: UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)) { [weak self] in
            self?.delegate?.hudDidTapSync()
        }
        let gearBtn = makeBtn("⚙", color: UIColor(red: 232/255.0, green: 235/255.0, blue: 226/255.0, alpha: 1.0)) { [weak self] in
            self?.toggleQuickPanel()
        }
        let minBtn = makeBtn("−", color: UIColor(red: 232/255.0, green: 235/255.0, blue: 226/255.0, alpha: 1.0)) { [weak self] in
            self?.setCollapsed(true)
        }

        pillStack.axis = .horizontal
        pillStack.alignment = .center
        pillStack.spacing = 6
        [pillLogo, textStack, syncBtn, gearBtn, minBtn].forEach {
            pillStack.addArrangedSubview($0)
        }

        buildQuickPanel()

        rootStack.axis = .vertical
        rootStack.spacing = 6
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        rootStack.addArrangedSubview(pillStack)
        rootStack.addArrangedSubview(quickPanel)
        addSubview(rootStack)

        bubbleImageView.image = logoImg
        bubbleImageView.contentMode = .scaleAspectFit
        bubbleImageView.isHidden = true
        bubbleImageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bubbleImageView)

        NSLayoutConstraint.activate([
            rootStack.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            rootStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            rootStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            rootStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),

            bubbleImageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            bubbleImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            bubbleImageView.widthAnchor.constraint(equalToConstant: 48),
            bubbleImageView.heightAnchor.constraint(equalToConstant: 48)
        ])

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.delegate = self
        addGestureRecognizer(pan)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleBubbleTap))
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)

        syncControlsFromSettings()
        resizeToFitContent()
    }

    private func buildQuickPanel() {
        quickPanel.axis = .vertical
        quickPanel.spacing = 5
        quickPanel.isHidden = true

        // 1. ELO Header + Slider
        let eloTitle = UILabel()
        eloTitle.text = "ELO: "
        eloTitle.font = UIFont.systemFont(ofSize: 11)
        eloTitle.textColor = UIColor(red: 157/255.0, green: 168/255.0, blue: 147/255.0, alpha: 1.0)

        eloValueLabel.font = UIFont.boldSystemFont(ofSize: 11)
        eloValueLabel.textColor = UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)

        let moreSettingsBtn = ActionClosureButton(type: .system)
        moreSettingsBtn.setTitle("⋯ Cài đặt thêm", for: .normal)
        moreSettingsBtn.setTitleColor(UIColor(red: 157/255.0, green: 168/255.0, blue: 147/255.0, alpha: 1.0), for: .normal)
        moreSettingsBtn.titleLabel?.font = UIFont.boldSystemFont(ofSize: 10.5)
        moreSettingsBtn.onTap = { [weak self] in
            self?.delegate?.hudDidTapOpenFullSettings()
        }

        let eloRow = UIStackView(arrangedSubviews: [eloTitle, eloValueLabel, UIView(), moreSettingsBtn])
        eloRow.axis = .horizontal
        eloRow.alignment = .center
        quickPanel.addArrangedSubview(eloRow)

        eloSlider.minimumValue = 1320
        eloSlider.maximumValue = 3200
        eloSlider.tintColor = UIColor(red: 0/255.0, green: 150/255.0, blue: 136/255.0, alpha: 1.0)
        eloSlider.addTarget(self, action: #selector(eloSliderChanged), for: .valueChanged)
        eloSlider.addTarget(self, action: #selector(eloSliderCommitted), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        eloSlider.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            eloSlider.widthAnchor.constraint(greaterThanOrEqualToConstant: 224),
            eloSlider.heightAnchor.constraint(equalToConstant: 26)
        ])
        quickPanel.addArrangedSubview(eloSlider)

        // 2. Mũi tên & Eval Bar checkboxes
        configureCheckButton(arrowsToggleBtn) { [weak self] in
            guard let self = self else { return }
            let next = !self.settingsStore.settings.showOverlayArrows
            self.settingsStore.update { $0.showOverlayArrows = next }
            self.syncControlsFromSettings()
        }
        configureCheckButton(evalBarToggleBtn) { [weak self] in
            guard let self = self else { return }
            let next = !self.settingsStore.settings.showOverlayEvalBar
            self.settingsStore.update { $0.showOverlayEvalBar = next }
            self.syncControlsFromSettings()
        }
        let togglesRow = UIStackView(arrangedSubviews: [arrowsToggleBtn, evalBarToggleBtn, UIView()])
        togglesRow.axis = .horizontal
        togglesRow.spacing = 10
        togglesRow.alignment = .center
        quickPanel.addArrangedSubview(togglesRow)

        // 3. Compact White & Black Opening selectors
        configureOpeningSelectorButton(whiteOpeningBtn) { [weak self] in
            self?.toggleOpeningDropdown(side: "white")
        }
        configureOpeningSelectorButton(blackOpeningBtn) { [weak self] in
            self?.toggleOpeningDropdown(side: "black")
        }
        quickPanel.addArrangedSubview(makeOpeningRow(prefix: "♔ Trắng:", button: whiteOpeningBtn))
        quickPanel.addArrangedSubview(makeOpeningRow(prefix: "♚ Đen:", button: blackOpeningBtn))

        // 4. Inline scrollable Opening dropdown list
        openingDropdownList.axis = .vertical
        openingDropdownList.spacing = 2
        openingDropdownList.translatesAutoresizingMaskIntoConstraints = false

        openingDropdownScroll.isHidden = true
        openingDropdownScroll.showsVerticalScrollIndicator = true
        openingDropdownScroll.backgroundColor = UIColor(red: 17/255.0, green: 21/255.0, blue: 14/255.0, alpha: 1.0)
        openingDropdownScroll.layer.cornerRadius = 8
        openingDropdownScroll.layer.borderWidth = 1
        openingDropdownScroll.layer.borderColor = UIColor(red: 71/255.0, green: 87/255.0, blue: 54/255.0, alpha: 1.0).cgColor
        openingDropdownScroll.translatesAutoresizingMaskIntoConstraints = false
        openingDropdownScroll.addSubview(openingDropdownList)

        NSLayoutConstraint.activate([
            openingDropdownScroll.heightAnchor.constraint(equalToConstant: 146),
            openingDropdownScroll.widthAnchor.constraint(greaterThanOrEqualToConstant: 232),

            openingDropdownList.topAnchor.constraint(equalTo: openingDropdownScroll.contentLayoutGuide.topAnchor, constant: 3),
            openingDropdownList.bottomAnchor.constraint(equalTo: openingDropdownScroll.contentLayoutGuide.bottomAnchor, constant: -3),
            openingDropdownList.leadingAnchor.constraint(equalTo: openingDropdownScroll.contentLayoutGuide.leadingAnchor, constant: 3),
            openingDropdownList.trailingAnchor.constraint(equalTo: openingDropdownScroll.contentLayoutGuide.trailingAnchor, constant: -3),
            openingDropdownList.widthAnchor.constraint(equalTo: openingDropdownScroll.frameLayoutGuide.widthAnchor, constant: -6)
        ])
        quickPanel.addArrangedSubview(openingDropdownScroll)
    }

    func render(_ snapshot: LiveStatusSnapshot) {
        let evalTxt = snapshot.analysis?.evaluation?.formatText() ?? "0.0"
        let bestTxt = snapshot.analysis?.bestSan ?? snapshot.analysis?.bestMove ?? "-"
        if let promoVn = snapshot.analysis?.suggestions.first?.promotionVietnameseLabel() {
            summaryLabel.text = "\(evalTxt) · \(bestTxt) (\(promoVn))"
        } else {
            summaryLabel.text = "\(evalTxt) · \(bestTxt)"
        }
        statusLabel.text = snapshot.statusMessage
        syncControlsFromSettings()
        if !isCollapsed {
            resizeToFitContent()
        }
    }

    func setCollapsed(_ collapsed: Bool) {
        isCollapsed = collapsed
        if collapsed {
            isQuickOpen = false
            activeOpeningPickerSide = nil
            openingDropdownScroll.isHidden = true
            quickPanel.isHidden = true
        }
        rootStack.isHidden = collapsed
        bubbleImageView.isHidden = !collapsed
        if collapsed {
            backgroundColor = .clear
            layer.borderWidth = 0
            layer.cornerRadius = 12
            var f = frame
            f.size = CGSize(width: 48, height: 48)
            if let parent = superview, parent.bounds.width > 0, parent.bounds.height > 0 {
                f.origin.x = max(4, min(parent.bounds.width - f.width - 4, f.origin.x))
                f.origin.y = max(4, min(parent.bounds.height - f.height - 4, f.origin.y))
            }
            frame = f
        } else {
            backgroundColor = expandedBgColor
            layer.borderWidth = 1
            layer.cornerRadius = 14
            resizeToFitContent()
        }
    }

    private func toggleQuickPanel() {
        isQuickOpen.toggle()
        if !isQuickOpen {
            activeOpeningPickerSide = nil
            openingDropdownScroll.isHidden = true
        }
        quickPanel.isHidden = !isQuickOpen
        syncControlsFromSettings()
        resizeToFitContent()
    }

    private func syncControlsFromSettings() {
        let cfg = settingsStore.settings
        let eloVal = cfg.elo ?? 3200
        if !eloSlider.isTracking {
            eloValueLabel.text = cfg.elo == nil ? "Tối đa" : "\(eloVal)"
            if abs(eloSlider.value - Float(eloVal)) > 1 {
                eloSlider.value = Float(eloVal)
            }
        }

        styleCheckButton(arrowsToggleBtn, title: "Mũi tên", checked: cfg.showOverlayArrows)
        styleCheckButton(evalBarToggleBtn, title: "Eval Bar", checked: cfg.showOverlayEvalBar)
        refreshOpeningSelectorLabels()
    }

    private func refreshOpeningSelectorLabels() {
        let cfg = settingsStore.settings
        let wEntry = OpeningBook.whiteOpenings.first { $0.key == cfg.whiteOpeningKey } ?? OpeningBook.whiteOpenings[0]
        let bEntry = OpeningBook.blackOpenings.first { $0.key == cfg.blackOpeningKey } ?? OpeningBook.blackOpenings[0]

        applyOpeningSelectorStyle(btn: whiteOpeningBtn, entry: wEntry, active: activeOpeningPickerSide == "white")
        applyOpeningSelectorStyle(btn: blackOpeningBtn, entry: bEntry, active: activeOpeningPickerSide == "black")
    }

    private func applyOpeningSelectorStyle(btn: UIButton, entry: OpeningEntry, active: Bool) {
        let isWarn = OpeningBook.warningOpeningKeys.contains(entry.key)
        let shortName: String
        if entry.key.isEmpty {
            shortName = "Mặc định (Tự do)"
        } else if let range = entry.label.range(of: " (") {
            shortName = String(entry.label[..<range.lowerBound])
        } else {
            shortName = entry.label
        }
        btn.setTitle("\(shortName) \(active ? "▴" : "▾")", for: .normal)
        let textColor: UIColor
        if isWarn {
            textColor = UIColor(red: 1.0, green: 107/255.0, blue: 107/255.0, alpha: 1.0)
        } else if !entry.key.isEmpty {
            textColor = UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)
        } else {
            textColor = UIColor(red: 232/255.0, green: 235/255.0, blue: 226/255.0, alpha: 1.0)
        }
        btn.setTitleColor(textColor, for: .normal)
        btn.backgroundColor = active
            ? UIColor(red: 36/255.0, green: 46/255.0, blue: 27/255.0, alpha: 1.0)
            : UIColor(red: 27/255.0, green: 33/255.0, blue: 22/255.0, alpha: 1.0)
        btn.layer.borderColor = (active
            ? UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)
            : UIColor(red: 56/255.0, green: 69/255.0, blue: 45/255.0, alpha: 1.0)).cgColor
    }

    private func toggleOpeningDropdown(side: String) {
        if activeOpeningPickerSide == side {
            activeOpeningPickerSide = nil
            openingDropdownScroll.isHidden = true
            refreshOpeningSelectorLabels()
            resizeToFitContent()
            return
        }

        activeOpeningPickerSide = side
        let entries = (side == "white") ? OpeningBook.whiteOpenings : OpeningBook.blackOpenings
        let selectedKey = (side == "white") ? settingsStore.settings.whiteOpeningKey : settingsStore.settings.blackOpeningKey

        openingDropdownList.arrangedSubviews.forEach {
            openingDropdownList.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }

        var selectedRow: UIView?
        for entry in entries {
            let isSelected = entry.key == selectedKey
            let isWarn = OpeningBook.warningOpeningKeys.contains(entry.key)
            let rowBtn = ActionClosureButton(type: .system)
            rowBtn.contentHorizontalAlignment = .leading
            rowBtn.titleLabel?.lineBreakMode = .byTruncatingTail
            rowBtn.titleLabel?.font = (isSelected || isWarn)
                ? UIFont.boldSystemFont(ofSize: 11)
                : UIFont.systemFont(ofSize: 11)
            rowBtn.setTitle(isSelected ? "✓ \(entry.label)" : entry.label, for: .normal)
            let color: UIColor
            if isWarn {
                color = UIColor(red: 1.0, green: 107/255.0, blue: 107/255.0, alpha: 1.0)
            } else if isSelected {
                color = UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)
            } else {
                color = UIColor(red: 228/255.0, green: 232/255.0, blue: 221/255.0, alpha: 1.0)
            }
            rowBtn.setTitleColor(color, for: .normal)
            rowBtn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
            if isSelected {
                rowBtn.backgroundColor = UIColor(red: 34/255.0, green: 44/255.0, blue: 25/255.0, alpha: 1.0)
                rowBtn.layer.cornerRadius = 6
                selectedRow = rowBtn
            }
            rowBtn.onTap = { [weak self] in
                guard let self = self else { return }
                self.settingsStore.update {
                    if side == "white" {
                        $0.whiteOpeningKey = entry.key
                    } else {
                        $0.blackOpeningKey = entry.key
                    }
                }
                self.activeOpeningPickerSide = nil
                self.openingDropdownScroll.isHidden = true
                self.refreshOpeningSelectorLabels()
                self.resizeToFitContent()
            }
            openingDropdownList.addArrangedSubview(rowBtn)
        }

        openingDropdownScroll.isHidden = false
        refreshOpeningSelectorLabels()
        resizeToFitContent()

        if let target = selectedRow {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.openingDropdownScroll.layoutIfNeeded()
                let y = max(0, target.frame.minY - 24)
                self.openingDropdownScroll.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            }
        }
    }

    private func resizeToFitContent() {
        let minWidth: CGFloat = isQuickOpen ? 256 : 246
        let fitted = rootStack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let newW = max(minWidth, min(320, fitted.width + 20))
        let newH = max(44, fitted.height + 12)
        var f = frame
        f.size = CGSize(width: newW, height: newH)
        if let parent = superview, parent.bounds.width > 0, parent.bounds.height > 0 {
            f.origin.x = max(4, min(parent.bounds.width - f.width - 4, f.origin.x))
            f.origin.y = max(4, min(parent.bounds.height - f.height - 4, f.origin.y))
        }
        frame = f
    }

    @objc private func eloSliderChanged() {
        let stepped = Int((eloSlider.value / 50.0).rounded()) * 50
        eloValueLabel.text = stepped >= 3200 ? "Tối đa" : "\(stepped)"
    }

    @objc private func eloSliderCommitted() {
        let stepped = Int((eloSlider.value / 50.0).rounded()) * 50
        eloValueLabel.text = stepped >= 3200 ? "Tối đa" : "\(stepped)"
        let nextElo: Int? = stepped >= 3200 ? nil : max(1320, min(3190, stepped))
        if settingsStore.settings.elo != nextElo {
            settingsStore.update { $0.elo = nextElo }
        }
    }

    @objc private func handleBubbleTap() {
        if isCollapsed {
            setCollapsed(false)
        }
    }

    @objc private func handlePan(_ gr: UIPanGestureRecognizer) {
        guard let parent = superview else { return }
        switch gr.state {
        case .began:
            panStartCenter = center
        case .changed:
            let tr = gr.translation(in: parent)
            let halfW = bounds.width * 0.5
            let halfH = bounds.height * 0.5
            let nx = max(halfW + 4, min(parent.bounds.width - halfW - 4, panStartCenter.x + tr.x))
            let ny = max(halfH + 4, min(parent.bounds.height - halfH - 4, panStartCenter.y + tr.y))
            center = CGPoint(x: nx, y: ny)
        default:
            break
        }
    }

    // Prevent HUD drag gesture from stealing touches inside UISlider or the Opening UIScrollView
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var v: UIView? = touch.view
        while let cur = v, cur !== self {
            if cur is UISlider || cur === openingDropdownScroll {
                return false
            }
            v = cur.superview
        }
        return true
    }

    private func makeOpeningRow(prefix: String, button: UIButton) -> UIView {
        let lbl = UILabel()
        lbl.text = prefix
        lbl.font = UIFont.boldSystemFont(ofSize: 10.5)
        lbl.textColor = UIColor(red: 157/255.0, green: 168/255.0, blue: 147/255.0, alpha: 1.0)
        lbl.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            lbl.widthAnchor.constraint(equalToConstant: 54),
            button.heightAnchor.constraint(equalToConstant: 28)
        ])
        let row = UIStackView(arrangedSubviews: [lbl, button])
        row.axis = .horizontal
        row.spacing = 4
        row.alignment = .center
        return row
    }

    private func configureOpeningSelectorButton(_ btn: ActionClosureButton, action: @escaping () -> Void) {
        btn.contentHorizontalAlignment = .leading
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 11)
        btn.titleLabel?.lineBreakMode = .byTruncatingTail
        btn.layer.cornerRadius = 7
        btn.layer.borderWidth = 1
        btn.contentEdgeInsets = UIEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)
        btn.onTap = action
    }

    private func configureCheckButton(_ btn: ActionClosureButton, action: @escaping () -> Void) {
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 11)
        btn.contentEdgeInsets = UIEdgeInsets(top: 3, left: 6, bottom: 3, right: 6)
        btn.layer.cornerRadius = 6
        btn.layer.borderWidth = 1
        btn.onTap = action
    }

    private func styleCheckButton(_ btn: UIButton, title: String, checked: Bool) {
        btn.setTitle("\(checked ? "☑" : "☐") \(title)", for: .normal)
        btn.setTitleColor(
            checked
                ? UIColor(red: 232/255.0, green: 235/255.0, blue: 226/255.0, alpha: 1.0)
                : UIColor(red: 150/255.0, green: 158/255.0, blue: 142/255.0, alpha: 1.0),
            for: .normal
        )
        btn.backgroundColor = checked
            ? UIColor(red: 0/255.0, green: 120/255.0, blue: 108/255.0, alpha: 0.28)
            : UIColor(red: 25/255.0, green: 30/255.0, blue: 22/255.0, alpha: 1.0)
        btn.layer.borderColor = (checked
            ? UIColor(red: 0/255.0, green: 150/255.0, blue: 136/255.0, alpha: 0.9)
            : UIColor(red: 56/255.0, green: 69/255.0, blue: 45/255.0, alpha: 1.0)).cgColor
    }

    private func makeBtn(_ title: String, color: UIColor, action: @escaping () -> Void) -> UIButton {
        let btn = ActionClosureButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(color, for: .normal)
        btn.titleLabel?.font = UIFont.boldSystemFont(ofSize: 16)
        btn.contentEdgeInsets = UIEdgeInsets(top: 2, left: 5, bottom: 2, right: 5)
        btn.onTap = action
        return btn
    }
}

private final class ActionClosureButton: UIButton {
    var onTap: (() -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        addTarget(self, action: #selector(fired), for: .touchUpInside)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func fired() { onTap?() }
}
