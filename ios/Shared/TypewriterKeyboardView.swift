import UIKit

protocol TypewriterKeyboardDelegate: AnyObject {
    func keyboardInsertText(_ text: String)
    func keyboardDeleteBackward(count: Int)
    func keyboardDeleteWord()
    func keyboardReplaceCurrentWord(with replacement: String)
    func keyboardMoveCursor(delta: Int)
    func keyboardReturn()
    func keyboardAdvanceToNextInputMode()
    func keyboardBeforeCursorText() -> String
    func keyboardShouldCapitalize() -> Bool
    func keyboardHasFullAccess() -> Bool
    func keyboardCurrentClipboardText() -> String?
}

/// Complete Typewriter keyboard assembly shared between the system-wide iOS
/// Keyboard Extension (`UIInputViewController`) and the Companion Studio sandbox.
final class TypewriterKeyboardView: UIView, MechanicalDeckViewDelegate {
    weak var delegate: TypewriterKeyboardDelegate?
    var showsGlobeButton: Bool = true {
        didSet { globeButton.isHidden = !showsGlobeButton }
    }

    private let prefsStore = TypewriterPrefsStore.shared
    private let predictionEngine = PredictionEngine()
    private let soundEngine = SoundAndHapticsEngine()

    private var prefs: KeyboardPreferences = KeyboardPreferences()
    private var lastAutocorrectOriginal: String?
    private var lastAutocorrectReplacement: String?
    private var lastSpaceTimestamp: TimeInterval = 0
    private var lastShiftTapTimestamp: TimeInterval = 0

    private enum ActiveDrawer {
        case none
        case studio
        case emoji
        case clipboard
    }
    private var activeDrawer: ActiveDrawer = .none

    // Subviews
    private let topBar = UIView()
    private let studioButton = UIButton(type: .system)
    private let globeButton = UIButton(type: .system)
    private let predictionStack = UIStackView()
    private var predictionButtons: [UIButton] = []

    private let drawerContainer = UIView()
    private let deckView = MechanicalDeckView()
    private let topBarHeight: CGFloat = 42.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
        reloadPreferences()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePrefsNotification),
            name: TypewriterPrefsStore.didChangeNotification,
            object: nil
        )
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupUI()
        reloadPreferences()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func handlePrefsNotification() {
        reloadPreferences()
    }

    func reloadPreferences() {
        prefs = prefsStore.load()
        deckView.mechanismView = prefs.mechanismView
        deckView.setSlowMo(prefs.slowMo)
        deckView.spacebarTrackpadEnabled = prefs.spacebarTrackpad
        applyTheme()
        refreshPredictions()
        if activeDrawer == .studio {
            rebuildDrawerContent()
        }
    }

    func setReturnLabel(_ label: String) {
        deckView.returnLabel = label
    }

    func syncAutoShift() {
        guard deckView.layerMode == .abc, !deckView.capsLock else { return }
        if prefs.autoCaps {
            deckView.shifted = delegate?.keyboardShouldCapitalize() ?? false
        }
        refreshPredictions()
    }

    private func setupUI() {
        topBar.translatesAutoresizingMaskIntoConstraints = false
        drawerContainer.translatesAutoresizingMaskIntoConstraints = false
        deckView.translatesAutoresizingMaskIntoConstraints = false
        deckView.delegate = self
        drawerContainer.isHidden = true

        addSubview(topBar)
        addSubview(deckView)
        addSubview(drawerContainer)

        studioButton.setTitle("⊞", for: .normal)
        studioButton.titleLabel?.font = UIFont.systemFont(ofSize: 20, weight: .semibold)
        studioButton.translatesAutoresizingMaskIntoConstraints = false
        studioButton.addTarget(self, action: #selector(toggleStudioDrawer), for: .touchUpInside)

        globeButton.setImage(UIImage(systemName: "globe"), for: .normal)
        globeButton.translatesAutoresizingMaskIntoConstraints = false
        globeButton.addTarget(self, action: #selector(tapGlobe), for: .touchUpInside)

        predictionStack.axis = .horizontal
        predictionStack.distribution = .fillEqually
        predictionStack.spacing = 6
        predictionStack.translatesAutoresizingMaskIntoConstraints = false

        for idx in 0..<3 {
            let btn = UIButton(type: .system)
            btn.tag = idx
            btn.titleLabel?.font = UIFont(name: "Arvo-Regular", size: 15) ?? UIFont.systemFont(ofSize: 15, weight: .medium)
            btn.layer.cornerRadius = 8
            btn.titleLabel?.lineBreakMode = .byTruncatingTail
            btn.addTarget(self, action: #selector(tapPrediction(_:)), for: .touchUpInside)
            predictionButtons.append(btn)
            predictionStack.addArrangedSubview(btn)
        }

        topBar.addSubview(studioButton)
        topBar.addSubview(predictionStack)
        topBar.addSubview(globeButton)

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: topAnchor),
            topBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: topBarHeight),

            studioButton.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 6),
            studioButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            studioButton.widthAnchor.constraint(equalToConstant: 38),
            studioButton.heightAnchor.constraint(equalToConstant: 34),

            globeButton.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -6),
            globeButton.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            globeButton.widthAnchor.constraint(equalToConstant: 38),
            globeButton.heightAnchor.constraint(equalToConstant: 34),

            predictionStack.leadingAnchor.constraint(equalTo: studioButton.trailingAnchor, constant: 6),
            predictionStack.trailingAnchor.constraint(equalTo: globeButton.leadingAnchor, constant: -6),
            predictionStack.topAnchor.constraint(equalTo: topBar.topAnchor, constant: 5),
            predictionStack.bottomAnchor.constraint(equalTo: topBar.bottomAnchor, constant: -5),

            deckView.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            deckView.leadingAnchor.constraint(equalTo: leadingAnchor),
            deckView.trailingAnchor.constraint(equalTo: trailingAnchor),
            deckView.bottomAnchor.constraint(equalTo: bottomAnchor),

            drawerContainer.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            drawerContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            drawerContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            drawerContainer.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        applyTheme()
        refreshPredictions()
    }

    private func applyTheme() {
        let barBg: UIColor
        let tint: UIColor
        let pillBg: UIColor
        switch prefs.mechanismView {
        case .classic:
            barBg = UIColor(red: 0.80, green: 0.81, blue: 0.85, alpha: 1.0)
            tint = UIColor(red: 0.14, green: 0.16, blue: 0.21, alpha: 1.0)
            pillBg = UIColor(white: 1.0, alpha: 0.58)
        case .crystal:
            barBg = UIColor(red: 0.12, green: 0.14, blue: 0.19, alpha: 1.0)
            tint = UIColor(red: 0.90, green: 0.95, blue: 1.0, alpha: 1.0)
            pillBg = UIColor(white: 1.0, alpha: 0.10)
        case .blueprint:
            barBg = UIColor(red: 0.035, green: 0.088, blue: 0.157, alpha: 1.0)
            tint = UIColor(red: 0.58, green: 0.90, blue: 1.0, alpha: 1.0)
            pillBg = UIColor(red: 0.18, green: 0.45, blue: 0.68, alpha: 0.28)
        }
        backgroundColor = barBg
        topBar.backgroundColor = barBg
        drawerContainer.backgroundColor = barBg
        studioButton.tintColor = tint
        globeButton.tintColor = tint
        for (idx, btn) in predictionButtons.enumerated() {
            btn.setTitleColor(tint, for: .normal)
            btn.backgroundColor = idx == 0 ? pillBg.withAlphaComponent(prefs.mechanismView == .classic ? 0.82 : 0.22) : pillBg
        }
    }

    private func refreshPredictions() {
        guard prefs.predictionsEnabled else {
            for btn in predictionButtons {
                btn.setTitle("", for: .normal)
                btn.isEnabled = false
            }
            return
        }
        let before = delegate?.keyboardBeforeCursorText() ?? ""
        let shouldCap = delegate?.keyboardShouldCapitalize() ?? false
        let items = predictionEngine.suggestions(beforeCursor: before, shouldCapitalize: shouldCap)
        for idx in 0..<3 {
            let text = idx < items.count ? items[idx] : ""
            predictionButtons[idx].setTitle(text, for: .normal)
            predictionButtons[idx].isEnabled = !text.isEmpty
        }
    }

    private func triggerFeedback(sound: SoundType, heavy: Bool = false) {
        if prefs.soundEnabled {
            soundEngine.playSound(sound, volume: prefs.soundVolume)
        }
        soundEngine.haptic(level: prefs.hapticsLevel, heavy: heavy)
    }

    // MARK: - Top Bar Actions

    @objc private func tapGlobe() {
        triggerFeedback(sound: .mode)
        delegate?.keyboardAdvanceToNextInputMode()
    }

    @objc private func tapPrediction(_ sender: UIButton) {
        guard let word = sender.title(for: .normal), !word.isEmpty else { return }
        triggerFeedback(sound: .key)
        let before = delegate?.keyboardBeforeCursorText() ?? ""
        let current = predictionEngine.currentWord(in: before)
        if !current.isEmpty {
            delegate?.keyboardReplaceCurrentWord(with: word + " ")
        } else {
            delegate?.keyboardInsertText(word + " ")
        }
        lastAutocorrectOriginal = nil
        lastAutocorrectReplacement = nil
        syncAutoShift()
    }

    @objc private func toggleStudioDrawer() {
        triggerFeedback(sound: .mode)
        setDrawer(activeDrawer == .studio ? .none : .studio)
    }

    private func setDrawer(_ next: ActiveDrawer) {
        activeDrawer = next
        if next == .none {
            drawerContainer.isHidden = true
            deckView.isHidden = false
            return
        }
        deckView.isHidden = true
        drawerContainer.isHidden = false
        rebuildDrawerContent()
    }

    private func rebuildDrawerContent() {
        drawerContainer.subviews.forEach { $0.removeFromSuperview() }
        switch activeDrawer {
        case .none:
            return
        case .studio:
            buildStudioDrawer()
        case .emoji:
            buildEmojiDrawer()
        case .clipboard:
            buildClipboardDrawer()
        }
    }

    // MARK: - Quick Studio Menu

    private func buildStudioDrawer() {
        let isDark = prefs.mechanismView != .classic
        let fg: UIColor = isDark ? .white : UIColor(red: 0.12, green: 0.13, blue: 0.18, alpha: 1.0)
        let muted: UIColor = fg.withAlphaComponent(0.62)

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        drawerContainer.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: drawerContainer.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: drawerContainer.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: drawerContainer.trailingAnchor, constant: -14),
        ])

        let header = UIStackView()
        header.axis = .horizontal
        let title = UILabel()
        title.text = "TYPEWRITER STUDIO"
        title.font = UIFont(name: "Arvo-Bold", size: 13) ?? UIFont.boldSystemFont(ofSize: 13)
        title.textColor = fg
        let doneBtn = UIButton(type: .system)
        doneBtn.setTitle("Done", for: .normal)
        doneBtn.tintColor = UIColor(red: 0.71, green: 0.11, blue: 0.16, alpha: 1.0)
        doneBtn.addTarget(self, action: #selector(closeDrawer), for: .touchUpInside)
        header.addArrangedSubview(title)
        header.addArrangedSubview(UIView())
        header.addArrangedSubview(doneBtn)
        stack.addArrangedSubview(header)

        // Mechanism View Segmented Control
        let viewSeg = UISegmentedControl(items: MechanismView.allCases.map { $0.label })
        viewSeg.selectedSegmentIndex = prefs.mechanismView.rawValue
        viewSeg.addTarget(self, action: #selector(changeMechanismView(_:)), for: .valueChanged)
        stack.addArrangedSubview(viewSeg)

        // Quick Toggles Row
        let toggleRow = UIStackView()
        toggleRow.axis = .horizontal
        toggleRow.spacing = 8
        toggleRow.distribution = .fillEqually
        toggleRow.addArrangedSubview(makeChipButton(title: prefs.slowMo ? "0.25× ON" : "0.25× Slow", active: prefs.slowMo, action: #selector(toggleSlowMo)))
        toggleRow.addArrangedSubview(makeChipButton(title: prefs.soundEnabled ? "Sound ON" : "Sound OFF", active: prefs.soundEnabled, action: #selector(toggleSound)))
        let hapTitle = prefs.hapticsLevel == 0 ? "Haptic OFF" : (prefs.hapticsLevel == 1 ? "Crisp" : "Heavy")
        toggleRow.addArrangedSubview(makeChipButton(title: hapTitle, active: prefs.hapticsLevel > 0, action: #selector(cycleHaptics)))
        stack.addArrangedSubview(toggleRow)

        // Utility Drawers Row
        let utilRow = UIStackView()
        utilRow.axis = .horizontal
        utilRow.spacing = 8
        utilRow.distribution = .fillEqually
        utilRow.addArrangedSubview(makeChipButton(title: "Emoji ☺", active: false, action: #selector(openEmojiDrawer)))
        utilRow.addArrangedSubview(makeChipButton(title: "Clipboard", active: false, action: #selector(openClipboardDrawer)))
        stack.addArrangedSubview(utilRow)

        if delegate?.keyboardHasFullAccess() == false {
            let note = UILabel()
            note.text = "Tip: Enable “Allow Full Access” in iOS Settings → Keyboards → Typewriter for WAV sound, haptics & clipboard. Typing and predictions always stay 100% offline."
            note.numberOfLines = 0
            note.font = UIFont.systemFont(ofSize: 11)
            note.textColor = muted
            stack.addArrangedSubview(note)
        }
    }

    private func makeChipButton(title: String, active: Bool, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        btn.layer.cornerRadius = 10
        btn.heightAnchor.constraint(equalToConstant: 38).isActive = true
        if active {
            btn.backgroundColor = UIColor(red: 0.71, green: 0.11, blue: 0.16, alpha: 1.0)
            btn.setTitleColor(.white, for: .normal)
        } else {
            let isDark = prefs.mechanismView != .classic
            btn.backgroundColor = isDark ? UIColor(white: 1.0, alpha: 0.14) : UIColor(white: 1.0, alpha: 0.78)
            btn.setTitleColor(isDark ? .white : UIColor(red: 0.14, green: 0.16, blue: 0.21, alpha: 1.0), for: .normal)
        }
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    @objc private func closeDrawer() {
        triggerFeedback(sound: .mode)
        setDrawer(.none)
    }

    @objc private func changeMechanismView(_ sender: UISegmentedControl) {
        guard let next = MechanismView(rawValue: sender.selectedSegmentIndex) else { return }
        prefs.mechanismView = next
        prefsStore.save(prefs)
        triggerFeedback(sound: .mode)
    }

    @objc private func toggleSlowMo() {
        prefs.slowMo.toggle()
        prefsStore.save(prefs)
        triggerFeedback(sound: .mode)
    }

    @objc private func toggleSound() {
        prefs.soundEnabled.toggle()
        prefsStore.save(prefs)
        if prefs.soundEnabled { triggerFeedback(sound: .mode) }
    }

    @objc private func cycleHaptics() {
        prefs.hapticsLevel = (prefs.hapticsLevel + 1) % 3
        prefsStore.save(prefs)
        triggerFeedback(sound: .mode)
    }

    @objc private func openEmojiDrawer() {
        triggerFeedback(sound: .mode)
        setDrawer(.emoji)
    }

    @objc private func openClipboardDrawer() {
        triggerFeedback(sound: .mode)
        if let current = delegate?.keyboardCurrentClipboardText(), !current.isEmpty {
            prefsStore.recordClipboardItem(current)
        }
        setDrawer(.clipboard)
    }

    // MARK: - Emoji Drawer

    private func buildEmojiDrawer() {
        let header = makeDrawerHeader(title: "EMOJI", rightTitle: "ABC")
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 6
        grid.translatesAutoresizingMaskIntoConstraints = false

        let cols = 8
        var idx = 0
        while idx < KeyboardGeometry.emojis.count {
            let row = UIStackView()
            row.axis = .horizontal
            row.distribution = .fillEqually
            row.spacing = 2
            for _ in 0..<cols {
                if idx < KeyboardGeometry.emojis.count {
                    let emoji = KeyboardGeometry.emojis[idx]
                    let btn = UIButton(type: .system)
                    btn.setTitle(emoji, for: .normal)
                    btn.titleLabel?.font = UIFont.systemFont(ofSize: 28)
                    btn.heightAnchor.constraint(equalToConstant: 40).isActive = true
                    btn.addAction(UIAction { [weak self] _ in
                        guard let self = self else { return }
                        self.triggerFeedback(sound: .key)
                        self.delegate?.keyboardInsertText(emoji)
                    }, for: .touchUpInside)
                    row.addArrangedSubview(btn)
                    idx += 1
                } else {
                    row.addArrangedSubview(UIView())
                }
            }
            grid.addArrangedSubview(row)
        }

        scroll.addSubview(grid)
        drawerContainer.addSubview(header)
        drawerContainer.addSubview(scroll)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: drawerContainer.topAnchor, constant: 6),
            header.leadingAnchor.constraint(equalTo: drawerContainer.leadingAnchor, constant: 12),
            header.trailingAnchor.constraint(equalTo: drawerContainer.trailingAnchor, constant: -12),
            header.heightAnchor.constraint(equalToConstant: 32),

            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: drawerContainer.leadingAnchor, constant: 6),
            scroll.trailingAnchor.constraint(equalTo: drawerContainer.trailingAnchor, constant: -6),
            scroll.bottomAnchor.constraint(equalTo: drawerContainer.bottomAnchor, constant: -4),

            grid.topAnchor.constraint(equalTo: scroll.topAnchor),
            grid.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            grid.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            grid.widthAnchor.constraint(equalTo: scroll.widthAnchor),
        ])
    }

    // MARK: - Clipboard Drawer (15 items)

    private func buildClipboardDrawer() {
        let isDark = prefs.mechanismView != .classic
        let fg: UIColor = isDark ? .white : UIColor(red: 0.12, green: 0.13, blue: 0.18, alpha: 1.0)
        let items = prefsStore.loadClipboardHistory()

        let header = makeDrawerHeader(title: "CLIPBOARD (\(items.count)/15)", rightTitle: "ABC")
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let list = UIStackView()
        list.axis = .vertical
        list.spacing = 6
        list.translatesAutoresizingMaskIntoConstraints = false

        if items.isEmpty {
            let empty = UILabel()
            empty.text = delegate?.keyboardHasFullAccess() == true
                ? "Clipboard history is empty. Copy text anywhere to pin it here."
                : "Enable “Allow Full Access” in iOS Settings to read clipboard items."
            empty.numberOfLines = 0
            empty.font = UIFont.systemFont(ofSize: 13)
            empty.textColor = fg.withAlphaComponent(0.7)
            empty.textAlignment = .center
            list.addArrangedSubview(empty)
        } else {
            for item in items {
                let btn = UIButton(type: .system)
                btn.contentHorizontalAlignment = .leading
                btn.titleLabel?.lineBreakMode = .byTruncatingTail
                btn.setTitle("  \(item.replacingOccurrences(of: "\n", with: " "))", for: .normal)
                btn.setTitleColor(fg, for: .normal)
                btn.backgroundColor = isDark ? UIColor(white: 1.0, alpha: 0.11) : UIColor(white: 1.0, alpha: 0.78)
                btn.layer.cornerRadius = 8
                btn.heightAnchor.constraint(equalToConstant: 36).isActive = true
                btn.addAction(UIAction { [weak self] _ in
                    guard let self = self else { return }
                    self.triggerFeedback(sound: .key)
                    self.delegate?.keyboardInsertText(item)
                    self.setDrawer(.none)
                }, for: .touchUpInside)
                list.addArrangedSubview(btn)
            }

            let clearBtn = UIButton(type: .system)
            clearBtn.setTitle("Clear Clipboard History", for: .normal)
            clearBtn.setTitleColor(UIColor(red: 0.78, green: 0.16, blue: 0.20, alpha: 1.0), for: .normal)
            clearBtn.addAction(UIAction { [weak self] _ in
                self?.prefsStore.clearClipboardHistory()
                self?.rebuildDrawerContent()
            }, for: .touchUpInside)
            list.addArrangedSubview(clearBtn)
        }

        scroll.addSubview(list)
        drawerContainer.addSubview(header)
        drawerContainer.addSubview(scroll)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: drawerContainer.topAnchor, constant: 6),
            header.leadingAnchor.constraint(equalTo: drawerContainer.leadingAnchor, constant: 12),
            header.trailingAnchor.constraint(equalTo: drawerContainer.trailingAnchor, constant: -12),
            header.heightAnchor.constraint(equalToConstant: 32),

            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: drawerContainer.leadingAnchor, constant: 10),
            scroll.trailingAnchor.constraint(equalTo: drawerContainer.trailingAnchor, constant: -10),
            scroll.bottomAnchor.constraint(equalTo: drawerContainer.bottomAnchor, constant: -6),

            list.topAnchor.constraint(equalTo: scroll.topAnchor),
            list.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            list.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            list.widthAnchor.constraint(equalTo: scroll.widthAnchor),
        ])
    }

    private func makeDrawerHeader(title: String, rightTitle: String) -> UIStackView {
        let isDark = prefs.mechanismView != .classic
        let label = UILabel()
        label.text = title
        label.font = UIFont(name: "Arvo-Bold", size: 12) ?? UIFont.boldSystemFont(ofSize: 12)
        label.textColor = isDark ? .white : UIColor(red: 0.14, green: 0.16, blue: 0.21, alpha: 1.0)
        let close = UIButton(type: .system)
        close.setTitle(rightTitle, for: .normal)
        close.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .bold)
        close.tintColor = UIColor(red: 0.71, green: 0.11, blue: 0.16, alpha: 1.0)
        close.addTarget(self, action: #selector(closeDrawer), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [label, UIView(), close])
        stack.axis = .horizontal
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    // MARK: - MechanicalDeckViewDelegate

    func deckView(_ view: MechanicalDeckView, didPressKey def: KeyDef, label: String) {
        switch def.special {
        case .backspace:
            triggerFeedback(sound: .backspace)
            // Backspace undo of most recent autocorrect on Space
            if let orig = lastAutocorrectOriginal,
               let repl = lastAutocorrectReplacement,
               (delegate?.keyboardBeforeCursorText() ?? "").hasSuffix(repl + " ") {
                delegate?.keyboardDeleteBackward(count: repl.count + 1)
                delegate?.keyboardInsertText(orig)
                lastAutocorrectOriginal = nil
                lastAutocorrectReplacement = nil
            } else {
                delegate?.keyboardDeleteBackward(count: 1)
            }
            syncAutoShift()

        case .space:
            triggerFeedback(sound: .space, heavy: true)

        case .returnKey:
            triggerFeedback(sound: .returnKey, heavy: true)

        case .shift, .mode, .emoji:
            triggerFeedback(sound: .mode)

        case .none:
            triggerFeedback(sound: .key)
        }
    }

    func deckView(_ view: MechanicalDeckView, didReleaseKey def: KeyDef, label: String) {
        switch def.special {
        case .none:
            guard !label.isEmpty else { return }
            lastAutocorrectOriginal = nil
            lastAutocorrectReplacement = nil
            delegate?.keyboardInsertText(label)
            if deckView.layerMode == .abc && deckView.shifted && !deckView.capsLock {
                deckView.shifted = false
            }
            syncAutoShift()

        case .shift:
            if deckView.layerMode == .abc {
                let now = CACurrentMediaTime()
                if now - lastShiftTapTimestamp < 0.34 {
                    deckView.capsLock.toggle()
                    deckView.shifted = deckView.capsLock
                } else if deckView.capsLock {
                    deckView.capsLock = false
                    deckView.shifted = false
                } else {
                    deckView.shifted.toggle()
                }
                lastShiftTapTimestamp = now
            } else {
                deckView.layerMode = (deckView.layerMode == .num) ? .sym : .num
            }

        case .mode:
            deckView.layerMode = (deckView.layerMode == .abc) ? .num : .abc
            syncAutoShift()

        case .emoji:
            setDrawer(.emoji)

        case .backspace:
            break

        case .space:
            let now = CACurrentMediaTime()
            let before = delegate?.keyboardBeforeCursorText() ?? ""
            if prefs.doubleSpacePeriod && now - lastSpaceTimestamp < 0.34 && before.hasSuffix(" ") && !before.hasSuffix("  ") {
                let stripped = String(before.dropLast())
                if let last = stripped.last, last.isLetter || last.isNumber {
                    delegate?.keyboardDeleteBackward(count: 1)
                    delegate?.keyboardInsertText(". ")
                    lastSpaceTimestamp = 0
                    syncAutoShift()
                    return
                }
            }
            lastSpaceTimestamp = now

            if prefs.autoCorrectOnSpace {
                let token = predictionEngine.currentWord(in: before)
                if let corrected = predictionEngine.autocorrectWord(token), corrected != token {
                    lastAutocorrectOriginal = token
                    lastAutocorrectReplacement = corrected
                    delegate?.keyboardReplaceCurrentWord(with: corrected + " ")
                    syncAutoShift()
                    return
                }
            }
            lastAutocorrectOriginal = nil
            lastAutocorrectReplacement = nil
            delegate?.keyboardInsertText(" ")
            syncAutoShift()

        case .returnKey:
            lastAutocorrectOriginal = nil
            lastAutocorrectReplacement = nil
            delegate?.keyboardReturn()
            syncAutoShift()
        }
    }

    func deckView(_ view: MechanicalDeckView, didSelectAccent text: String) {
        triggerFeedback(sound: .key)
        delegate?.keyboardInsertText(text)
        if deckView.layerMode == .abc && deckView.shifted && !deckView.capsLock {
            deckView.shifted = false
        }
        syncAutoShift()
    }

    func deckViewDidMoveSpacebarCursor(_ view: MechanicalDeckView, delta: Int) {
        if prefs.hapticsLevel > 0 {
            soundEngine.haptic(level: 1, heavy: false)
        }
        delegate?.keyboardMoveCursor(delta: delta)
        refreshPredictions()
    }

    func deckViewDidSwipeDeleteWord(_ view: MechanicalDeckView) {
        triggerFeedback(sound: .backspace, heavy: true)
        delegate?.keyboardDeleteWord()
        syncAutoShift()
    }

    func deckViewDidRepeatBackspace(_ view: MechanicalDeckView) {
        triggerFeedback(sound: .backspace)
        delegate?.keyboardDeleteBackward(count: 1)
        syncAutoShift()
    }
}
