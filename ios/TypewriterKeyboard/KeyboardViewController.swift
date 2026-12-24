import UIKit

/// System-wide iOS custom keyboard extension (`UIInputViewController`) running pure native
/// UIKit + CoreGraphics (~12–18 MB RAM, safely under iOS's strict extension memory cap).
final class KeyboardViewController: UIInputViewController, TypewriterKeyboardDelegate {
    private let keyboardView = TypewriterKeyboardView()
    private var heightConstraint: NSLayoutConstraint?

    override func viewDidLoad() {
        super.viewDidLoad()
        keyboardView.translatesAutoresizingMaskIntoConstraints = false
        keyboardView.delegate = self
        keyboardView.showsGlobeButton = needsInputModeSwitchKey
        view.addSubview(keyboardView)

        let hConstraint = view.heightAnchor.constraint(equalToConstant: preferredKeyboardHeight())
        hConstraint.priority = UILayoutPriority(999)
        heightConstraint = hConstraint

        NSLayoutConstraint.activate([
            hConstraint,
            keyboardView.topAnchor.constraint(equalTo: view.topAnchor),
            keyboardView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboardView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboardView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        keyboardView.showsGlobeButton = needsInputModeSwitchKey
        keyboardView.reloadPreferences()
        updateReturnKeyLabel()
        keyboardView.syncAutoShift()
        updateHeight()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateHeight()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        updateReturnKeyLabel()
        keyboardView.syncAutoShift()
    }

    private func preferredKeyboardHeight() -> CGFloat {
        let isPad = traitCollection.userInterfaceIdiom == .pad
        let isLandscape = view.bounds.width > view.bounds.height && view.bounds.height > 0
        if isPad {
            return isLandscape ? 320.0 : 350.0
        }
        return isLandscape ? 216.0 : 318.0
    }

    private func updateHeight() {
        let target = preferredKeyboardHeight()
        if let hc = heightConstraint, abs(hc.constant - target) > 1.0 {
            hc.constant = target
        }
    }

    private func updateReturnKeyLabel() {
        let type = textDocumentProxy.returnKeyType ?? .default
        let label: String
        switch type {
        case .go: label = "go"
        case .search, .google, .yahoo: label = "search"
        case .send: label = "send"
        case .next: label = "next"
        case .done: label = "done"
        case .join: label = "join"
        case .route: label = "route"
        case .continue: label = "next"
        case .emergencyCall: label = "call"
        default: label = "return"
        }
        keyboardView.setReturnLabel(label)
    }

    // MARK: - TypewriterKeyboardDelegate

    func keyboardInsertText(_ text: String) {
        textDocumentProxy.insertText(text)
    }

    func keyboardDeleteBackward(count: Int) {
        guard count > 0 else { return }
        for _ in 0..<count {
            textDocumentProxy.deleteBackward()
        }
    }

    func keyboardDeleteWord() {
        guard let before = textDocumentProxy.documentContextBeforeInput, !before.isEmpty else {
            textDocumentProxy.deleteBackward()
            return
        }
        var deleteCount = 0
        var seenWordChar = false
        for ch in before.reversed() {
            if ch.isWhitespace {
                if seenWordChar { break }
                deleteCount += 1
            } else {
                seenWordChar = true
                deleteCount += 1
            }
        }
        keyboardDeleteBackward(count: max(1, deleteCount))
    }

    func keyboardReplaceCurrentWord(with replacement: String) {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        var count = 0
        for ch in before.reversed() {
            if ch.isLetter || ch == "'" || ch == "\u{2019}" {
                count += 1
            } else {
                break
            }
        }
        keyboardDeleteBackward(count: count)
        textDocumentProxy.insertText(replacement)
    }

    func keyboardMoveCursor(delta: Int) {
        textDocumentProxy.adjustTextPosition(byCharacterOffset: delta)
    }

    func keyboardReturn() {
        textDocumentProxy.insertText("\n")
    }

    func keyboardAdvanceToNextInputMode() {
        advanceToNextInputMode()
    }

    func keyboardBeforeCursorText() -> String {
        return textDocumentProxy.documentContextBeforeInput ?? ""
    }

    func keyboardShouldCapitalize() -> Bool {
        let autocap = textDocumentProxy.autocapitalizationType ?? .sentences
        switch autocap {
        case .none:
            return false
        case .allCharacters:
            return true
        case .words:
            let before = textDocumentProxy.documentContextBeforeInput ?? ""
            return before.isEmpty || before.last?.isWhitespace == true
        case .sentences:
            fallthrough
        @unknown default:
            let before = textDocumentProxy.documentContextBeforeInput ?? ""
            let trimmed = before.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { return true }
            if let last = trimmed.last, last == "." || last == "!" || last == "?" || last == "\n" {
                return true
            }
            return before.hasSuffix("\n")
        }
    }

    func keyboardHasFullAccess() -> Bool {
        return hasFullAccess
    }

    func keyboardCurrentClipboardText() -> String? {
        guard hasFullAccess else { return nil }
        return UIPasteboard.general.string
    }
}
