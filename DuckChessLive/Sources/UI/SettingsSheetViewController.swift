import UIKit

final class SettingsSheetViewController: UIViewController, UIPickerViewDataSource, UIPickerViewDelegate {
    var onClearThemes: (() -> Void)?
    var onClearWebSession: (() -> Void)?
    var onLoadCustomUrl: ((String) -> Void)?

    private let settingsStore = SettingsStore.shared
    private let eloValueLabel = UILabel()
    private let eloSlider = UISlider()
    private let opacityLabel = UILabel()
    private let opacitySlider = UISlider()
    private let timeSegment = UISegmentedControl(items: ["0.2s", "0.4s", "1.0s", "2.5s"])
    private let countSegment = UISegmentedControl(items: ["1", "2", "3", "4"])
    private let arrowsSwitch = UISwitch()
    private let evalSwitch = UISwitch()
    private let whiteOpeningBtn = UIButton(type: .system)
    private let blackOpeningBtn = UIButton(type: .system)
    private let urlField = UITextField()
    private let clearSessionBtn = UIButton(type: .system)
    private let clearThemesBtn = UIButton(type: .system)

    private var activePickerIsWhite = true
    private let timeValues = [200, 400, 1000, 2500]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 15/255.0, green: 18/255.0, blue: 13/255.0, alpha: 1.0)
        title = "⚙ Cài đặt Live"
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Xong", style: .done, target: self, action: #selector(closeTapped))
        navigationItem.rightBarButtonItem?.tintColor = UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)

        buildLayout()
        syncFromStore()
    }

    private func buildLayout() {
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            stack.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -32)
        ])

        // Elo Card
        let eloHeader = UIStackView(arrangedSubviews: [makeSectionLabel("MỨC ELO GIẢNG DẠY"), eloValueLabel])
        eloHeader.axis = .horizontal
        eloValueLabel.font = UIFont.boldSystemFont(ofSize: 13)
        eloValueLabel.textColor = UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)
        eloSlider.minimumValue = 1320
        eloSlider.maximumValue = 3200
        eloSlider.tintColor = UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)
        eloSlider.addTarget(self, action: #selector(eloChanged), for: .valueChanged)
        eloSlider.addTarget(self, action: #selector(eloCommitted), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        stack.addArrangedSubview(makeCard([eloHeader, eloSlider]))

        // Openings Card
        configureOpeningBtn(whiteOpeningBtn, selector: #selector(pickWhiteOpening))
        configureOpeningBtn(blackOpeningBtn, selector: #selector(pickBlackOpening))
        stack.addArrangedSubview(makeCard([
            makeSectionLabel("KHAI CUỘC TRẮNG (SÁCH ĐẾN NƯỚC 10)"),
            whiteOpeningBtn,
            makeSectionLabel("KHAI CUỘC ĐEN (SÁCH ĐẾN NƯỚC 10)"),
            blackOpeningBtn
        ]))

        // Engine & Display Card
        timeSegment.selectedSegmentTintColor = UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)
        timeSegment.setTitleTextAttributes([.foregroundColor: UIColor.black], for: .selected)
        timeSegment.setTitleTextAttributes([.foregroundColor: UIColor(white: 0.9, alpha: 1)], for: .normal)
        timeSegment.addTarget(self, action: #selector(timeChanged), for: .valueChanged)

        countSegment.selectedSegmentTintColor = UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)
        countSegment.setTitleTextAttributes([.foregroundColor: UIColor.black], for: .selected)
        countSegment.setTitleTextAttributes([.foregroundColor: UIColor(white: 0.9, alpha: 1)], for: .normal)
        countSegment.addTarget(self, action: #selector(countChanged), for: .valueChanged)

        let opHeader = UIStackView(arrangedSubviews: [makeSectionLabel("ĐỘ ĐẬM MŨI TÊN"), opacityLabel])
        opacityLabel.font = UIFont.boldSystemFont(ofSize: 12)
        opacityLabel.textColor = UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)
        opacitySlider.minimumValue = 20
        opacitySlider.maximumValue = 100
        opacitySlider.tintColor = UIColor(red: 91/255.0, green: 207/255.0, blue: 106/255.0, alpha: 1.0)
        opacitySlider.addTarget(self, action: #selector(opacityChanged), for: .valueChanged)

        arrowsSwitch.onTintColor = UIColor(red: 91/255.0, green: 207/255.0, blue: 106/255.0, alpha: 1.0)
        arrowsSwitch.addTarget(self, action: #selector(togglesChanged), for: .valueChanged)
        evalSwitch.onTintColor = UIColor(red: 91/255.0, green: 207/255.0, blue: 106/255.0, alpha: 1.0)
        evalSwitch.addTarget(self, action: #selector(togglesChanged), for: .valueChanged)

        stack.addArrangedSubview(makeCard([
            makeSectionLabel("THỜI GIAN SUY NGHĨ STOCKFISH"),
            timeSegment,
            makeSectionLabel("SỐ MŨI TÊN GỢI Ý"),
            countSegment,
            opHeader,
            opacitySlider,
            makeSwitchRow("Hiện mũi tên trực tiếp trên bàn cờ", arrowsSwitch),
            makeSwitchRow("Hiện thanh đánh giá (Eval Bar)", evalSwitch)
        ]))

        // Custom URL & Theme Bank Card
        urlField.backgroundColor = UIColor(red: 32/255.0, green: 38/255.0, blue: 28/255.0, alpha: 1.0)
        urlField.textColor = .white
        urlField.font = UIFont.systemFont(ofSize: 13)
        urlField.layer.cornerRadius = 8
        urlField.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: 1))
        urlField.leftViewMode = .always
        urlField.heightAnchor.constraint(equalToConstant: 38).isActive = true

        let goBtn = UIButton(type: .system)
        goBtn.setTitle("Mở URL này", for: .normal)
        goBtn.setTitleColor(.black, for: .normal)
        goBtn.titleLabel?.font = UIFont.boldSystemFont(ofSize: 13)
        goBtn.backgroundColor = UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)
        goBtn.layer.cornerRadius = 8
        goBtn.heightAnchor.constraint(equalToConstant: 36).isActive = true
        goBtn.addTarget(self, action: #selector(openUrlTapped), for: .touchUpInside)

        clearSessionBtn.setTitle("🔒 Xoá phiên đăng nhập Web", for: .normal)
        clearSessionBtn.setTitleColor(UIColor(red: 255/255.0, green: 213/255.0, blue: 79/255.0, alpha: 1.0), for: .normal)
        clearSessionBtn.titleLabel?.font = UIFont.boldSystemFont(ofSize: 13)
        clearSessionBtn.backgroundColor = UIColor(red: 36/255.0, green: 31/255.0, blue: 20/255.0, alpha: 1.0)
        clearSessionBtn.layer.cornerRadius = 8
        clearSessionBtn.layer.borderWidth = 1
        clearSessionBtn.layer.borderColor = UIColor(red: 92/255.0, green: 76/255.0, blue: 32/255.0, alpha: 1.0).cgColor
        clearSessionBtn.heightAnchor.constraint(equalToConstant: 38).isActive = true
        clearSessionBtn.addTarget(self, action: #selector(clearSessionTapped), for: .touchUpInside)

        clearThemesBtn.setTitleColor(UIColor(red: 1.0, green: 122/255.0, blue: 112/255.0, alpha: 1.0), for: .normal)
        clearThemesBtn.titleLabel?.font = UIFont.boldSystemFont(ofSize: 13)
        clearThemesBtn.backgroundColor = UIColor(red: 35/255.0, green: 26/255.0, blue: 26/255.0, alpha: 1.0)
        clearThemesBtn.layer.cornerRadius = 8
        clearThemesBtn.heightAnchor.constraint(equalToConstant: 38).isActive = true
        clearThemesBtn.addTarget(self, action: #selector(clearThemesTapped), for: .touchUpInside)

        stack.addArrangedSubview(makeCard([
            makeSectionLabel("TRANG WEB CỜ VUA & BẢO MẬT PHIÊN"),
            urlField,
            goBtn,
            clearSessionBtn,
            clearThemesBtn
        ]))
    }

    private func syncFromStore() {
        let cfg = settingsStore.settings
        let eloVal = cfg.elo ?? 3200
        eloSlider.value = Float(eloVal)
        eloValueLabel.text = cfg.elo == nil ? "Tối đa" : "\(eloVal)"

        timeSegment.selectedSegmentIndex = timeValues.firstIndex(of: cfg.movetimeMs) ?? 1
        countSegment.selectedSegmentIndex = max(0, min(3, cfg.moveCount - 1))

        opacitySlider.value = Float(cfg.arrowOpacityPercent)
        opacityLabel.text = "\(cfg.arrowOpacityPercent)%"
        arrowsSwitch.isOn = cfg.showOverlayArrows
        evalSwitch.isOn = cfg.showOverlayEvalBar
        urlField.text = cfg.customUrl

        updateOpeningButton(whiteOpeningBtn, entries: OpeningBook.whiteOpenings, key: cfg.whiteOpeningKey)
        updateOpeningButton(blackOpeningBtn, entries: OpeningBook.blackOpenings, key: cfg.blackOpeningKey)

        let count = LiveStateStore.shared.current.learnedThemeCount
        clearThemesBtn.setTitle("Xoá bộ nhớ bộ cờ đã học (\(count)/12)", for: .normal)
    }

    private func updateOpeningButton(_ btn: UIButton, entries: [OpeningEntry], key: String) {
        let entry = entries.first { $0.key == key } ?? entries[0]
        let isWarn = OpeningBook.warningOpeningKeys.contains(entry.key)
        btn.setTitle(entry.label, for: .normal)
        btn.setTitleColor(isWarn ? UIColor(red: 1.0, green: 0.42, blue: 0.42, alpha: 1.0) : UIColor(red: 232/255.0, green: 235/255.0, blue: 226/255.0, alpha: 1.0), for: .normal)
        btn.titleLabel?.font = isWarn ? UIFont.boldSystemFont(ofSize: 13) : UIFont.systemFont(ofSize: 13)
    }

    @objc private func eloChanged() {
        let stepped = Int((eloSlider.value / 50.0).rounded()) * 50
        eloValueLabel.text = stepped >= 3200 ? "Tối đa" : "\(stepped)"
    }

    @objc private func eloCommitted() {
        let stepped = Int((eloSlider.value / 50.0).rounded()) * 50
        eloValueLabel.text = stepped >= 3200 ? "Tối đa" : "\(stepped)"
        let nextElo: Int? = stepped >= 3200 ? nil : max(1320, min(3190, stepped))
        if settingsStore.settings.elo != nextElo {
            settingsStore.update { $0.elo = nextElo }
        }
    }

    @objc private func timeChanged() {
        let idx = max(0, min(timeValues.count - 1, timeSegment.selectedSegmentIndex))
        settingsStore.update { $0.movetimeMs = timeValues[idx] }
    }

    @objc private func countChanged() {
        settingsStore.update { $0.moveCount = countSegment.selectedSegmentIndex + 1 }
    }

    @objc private func opacityChanged() {
        let val = Int(opacitySlider.value.rounded())
        opacityLabel.text = "\(val)%"
        settingsStore.update { $0.arrowOpacityPercent = val }
    }

    @objc private func togglesChanged() {
        settingsStore.update {
            $0.showOverlayArrows = arrowsSwitch.isOn
            $0.showOverlayEvalBar = evalSwitch.isOn
        }
    }

    @objc private func pickWhiteOpening() {
        activePickerIsWhite = true
        presentOpeningPicker(title: "Chọn Khai cuộc Trắng")
    }

    @objc private func pickBlackOpening() {
        activePickerIsWhite = false
        presentOpeningPicker(title: "Chọn Khai cuộc Đen")
    }

    private func presentOpeningPicker(title: String) {
        let alert = UIAlertController(title: title, message: "\n\n\n\n\n\n\n\n", preferredStyle: .actionSheet)
        let picker = UIPickerView(frame: CGRect(x: 8, y: 36, width: alert.view.bounds.width - 32, height: 165))
        picker.autoresizingMask = [.flexibleWidth]
        picker.dataSource = self
        picker.delegate = self

        let entries = activePickerIsWhite ? OpeningBook.whiteOpenings : OpeningBook.blackOpenings
        let currentKey = activePickerIsWhite ? settingsStore.settings.whiteOpeningKey : settingsStore.settings.blackOpeningKey
        let selIdx = entries.firstIndex { $0.key == currentKey } ?? 0
        picker.selectRow(selIdx, inComponent: 0, animated: false)
        alert.view.addSubview(picker)

        alert.addAction(UIAlertAction(title: "Chọn", style: .default) { [weak self] _ in
            guard let self = self else { return }
            let row = picker.selectedRow(inComponent: 0)
            let chosen = entries[row]
            self.settingsStore.update {
                if self.activePickerIsWhite { $0.whiteOpeningKey = chosen.key }
                else { $0.blackOpeningKey = chosen.key }
            }
            self.syncFromStore()
        })
        alert.addAction(UIAlertAction(title: "Hủy", style: .cancel))
        if let pop = alert.popoverPresentationController {
            pop.sourceView = activePickerIsWhite ? whiteOpeningBtn : blackOpeningBtn
            pop.sourceRect = (activePickerIsWhite ? whiteOpeningBtn : blackOpeningBtn).bounds
        }
        present(alert, animated: true)
    }

    func numberOfComponents(in pickerView: UIPickerView) -> Int { 1 }
    func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
        return activePickerIsWhite ? OpeningBook.whiteOpenings.count : OpeningBook.blackOpenings.count
    }

    func pickerView(_ pickerView: UIPickerView, attributedTitleForRow row: Int, forComponent component: Int) -> NSAttributedString? {
        let entries = activePickerIsWhite ? OpeningBook.whiteOpenings : OpeningBook.blackOpenings
        let item = entries[row]
        let isWarn = OpeningBook.warningOpeningKeys.contains(item.key)
        let color = isWarn ? UIColor(red: 1.0, green: 0.42, blue: 0.42, alpha: 1.0) : UIColor.label
        return NSAttributedString(string: item.label, attributes: [.foregroundColor: color])
    }

    @objc private func openUrlTapped() {
        let raw = (urlField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let lower = raw.lowercased()
        let upgraded: String
        if lower.hasPrefix("https://") {
            upgraded = raw
        } else if lower.hasPrefix("http://") {
            upgraded = "https://" + String(raw.dropFirst(7))
        } else if raw.contains("://") || lower.hasPrefix("javascript:") || lower.hasPrefix("data:") || lower.hasPrefix("file:") {
            return
        } else {
            upgraded = "https://" + raw
        }
        guard URLComponents(string: upgraded)?.host?.isEmpty == false else { return }
        onLoadCustomUrl?(upgraded)
        dismiss(animated: true)
    }

    @objc private func clearSessionTapped() {
        onClearWebSession?()
        clearSessionBtn.setTitle("✓ Đã xoá phiên đăng nhập Web", for: .normal)
    }

    @objc private func clearThemesTapped() {
        onClearThemes?()
        clearThemesBtn.setTitle("Đã xoá bộ nhớ giao diện (0/12)", for: .normal)
    }

    @objc private func closeTapped() {
        dismiss(animated: true)
    }

    private func configureOpeningBtn(_ btn: UIButton, selector: Selector) {
        btn.contentHorizontalAlignment = .leading
        btn.backgroundColor = UIColor(red: 32/255.0, green: 38/255.0, blue: 28/255.0, alpha: 1.0)
        btn.layer.cornerRadius = 8
        btn.contentEdgeInsets = UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        btn.titleLabel?.lineBreakMode = .byTruncatingTail
        btn.addTarget(self, action: selector, for: .touchUpInside)
    }

    private func makeCard(_ views: [UIView]) -> UIView {
        let card = UIView()
        card.backgroundColor = UIColor(red: 23/255.0, green: 27/255.0, blue: 20/255.0, alpha: 1.0)
        card.layer.cornerRadius = 12
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor(red: 42/255.0, green: 49/255.0, blue: 35/255.0, alpha: 1.0).cgColor
        let s = UIStackView(arrangedSubviews: views)
        s.axis = .vertical
        s.spacing = 8
        s.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(s)
        NSLayoutConstraint.activate([
            s.topAnchor.constraint(equalTo: card.topAnchor, constant: 12),
            s.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
            s.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
            s.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12)
        ])
        return card
    }

    private func makeSectionLabel(_ text: String) -> UILabel {
        let lbl = UILabel()
        lbl.text = text
        lbl.font = UIFont.boldSystemFont(ofSize: 11)
        lbl.textColor = UIColor(red: 143/255.0, green: 161/255.0, blue: 125/255.0, alpha: 1.0)
        return lbl
    }

    private func makeSwitchRow(_ text: String, _ toggle: UISwitch) -> UIView {
        let lbl = UILabel()
        lbl.text = text
        lbl.font = UIFont.systemFont(ofSize: 13)
        lbl.textColor = UIColor(red: 232/255.0, green: 235/255.0, blue: 226/255.0, alpha: 1.0)
        let row = UIStackView(arrangedSubviews: [lbl, toggle])
        row.axis = .horizontal
        row.alignment = .center
        return row
    }
}
