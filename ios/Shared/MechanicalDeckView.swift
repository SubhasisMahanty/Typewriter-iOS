import CoreGraphics
import QuartzCore
import UIKit

protocol MechanicalDeckViewDelegate: AnyObject {
    func deckView(_ view: MechanicalDeckView, didPressKey def: KeyDef, label: String)
    func deckView(_ view: MechanicalDeckView, didReleaseKey def: KeyDef, label: String)
    func deckView(_ view: MechanicalDeckView, didSelectAccent text: String)
    func deckViewDidMoveSpacebarCursor(_ view: MechanicalDeckView, delta: Int)
    func deckViewDidSwipeDeleteWord(_ view: MechanicalDeckView)
    func deckViewDidRepeatBackspace(_ view: MechanicalDeckView)
}

/// 60/120 Hz CoreGraphics renderer for Typewriter's 32-key mechanical deck:
/// 17 milled slots, steel lever bars, split gimbal C-arcs, twin 12-turn Spacebar
/// coil springs, and sculpted keycaps across Classic, Crystal X-Ray, and Blueprint modes.
final class MechanicalDeckView: UIView {
    weak var delegate: MechanicalDeckViewDelegate?

    let physics = KeyboardPhysicsController()
    var layerMode: KeyboardLayer = .abc { didSet { setNeedsDisplay() } }
    var shifted: Bool = true { didSet { setNeedsDisplay() } }
    var capsLock: Bool = false { didSet { setNeedsDisplay() } }
    var mechanismView: MechanismView = .classic { didSet { setNeedsDisplay() } }
    var spacebarTrackpadEnabled: Bool = true
    var returnLabel: String = "return" { didSet { setNeedsDisplay() } }

    private var displayLink: CADisplayLink?
    private var lastFrameTimestamp: CFTimeInterval = 0

    private var activeTouches: [UITouch: TouchTrack] = [:]
    private var popupKeyDef: KeyDef?
    private var popupLabel: String = ""
    private var accentOptions: [String] = []
    private var accentSelectedIndex: Int = 0
    private var showingAccents: Bool = false

    private var longPressTimer: Timer?
    private var backspaceRepeatTimer: Timer?
    private weak var trackpadTouch: UITouch?
    private var trackpadStartX: CGFloat = 0
    private var trackpadAccumulated: CGFloat = 0
    private var trackpadActive: Bool = false

    private weak var backspaceTouch: UITouch?
    private var backspaceStartX: CGFloat = 0
    private var backspaceSwipedWord: Bool = false

    private struct TouchTrack {
        let keyDef: KeyDef
        let label: String
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        isMultipleTouchEnabled = true
        isOpaque = true
        backgroundColor = UIColor(red: 0.83, green: 0.84, blue: 0.88, alpha: 1.0)
        contentMode = .redraw
    }

    deinit {
        stopTimers()
        displayLink?.invalidate()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            displayLink?.invalidate()
            displayLink = nil
            stopTimers()
        }
    }

    private func stopTimers() {
        longPressTimer?.invalidate()
        longPressTimer = nil
        backspaceRepeatTimer?.invalidate()
        backspaceRepeatTimer = nil
    }

    func setSlowMo(_ enabled: Bool) {
        physics.slowMo = enabled
    }

    private func ensureAnimationRunning() {
        if displayLink == nil {
            let link = CADisplayLink(target: self, selector: #selector(handleFrame(_:)))
            if #available(iOS 15.0, *) {
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            }
            link.add(to: .main, forMode: .common)
            displayLink = link
            lastFrameTimestamp = CACurrentMediaTime()
        }
        displayLink?.isPaused = false
    }

    @objc private func handleFrame(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = lastFrameTimestamp > 0 ? min(0.032, max(0.001, now - lastFrameTimestamp)) : (1.0 / 60.0)
        lastFrameTimestamp = now
        let stillActive = physics.step(dt)
        setNeedsDisplay()
        if !stillActive && popupKeyDef == nil && !showingAccents {
            link.isPaused = true
            lastFrameTimestamp = 0
        }
    }

    // MARK: - Coordinate Conversion

    private func designTransform(for rect: CGRect) -> (scale: CGFloat, offsetX: CGFloat, offsetY: CGFloat) {
        let sx = rect.width / KeyboardMetrics.designWidth
        let sy = rect.height / KeyboardMetrics.designHeight
        let scale = min(sx, sy)
        let drawW = KeyboardMetrics.designWidth * scale
        let drawH = KeyboardMetrics.designHeight * scale
        let ox = (rect.width - drawW) * 0.5
        let oy = (rect.height - drawH) * 0.5
        return (scale, ox, oy)
    }

    private func toDesignPoint(_ point: CGPoint) -> CGPoint {
        let t = designTransform(for: bounds)
        guard t.scale > 0.0001 else { return .zero }
        return CGPoint(
            x: (point.x - t.offsetX) / t.scale,
            y: (point.y - t.offsetY) / t.scale
        )
    }

    // MARK: - Multi-Touch Handling

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let pt = toDesignPoint(touch.location(in: self))
            guard let keyId = physics.hitTest(pt),
                  let def = KeyboardGeometry.keyDefs.first(where: { $0.id == keyId }) else {
                continue
            }
            let label = KeyboardGeometry.displayLabel(for: def, layer: layerMode, shifted: shifted, capsLock: capsLock)
            activeTouches[touch] = TouchTrack(keyDef: def, label: label)
            physics.pressKey(def.id)
            ensureAnimationRunning()

            if def.special == .none && !label.isEmpty {
                popupKeyDef = def
                popupLabel = label
                showingAccents = false
                accentOptions = []
                scheduleLongPressAccent(for: def, baseLabel: label, touch: touch)
            } else if def.special == .backspace {
                backspaceTouch = touch
                backspaceStartX = touch.location(in: self).x
                backspaceSwipedWord = false
                delegate?.deckView(self, didPressKey: def, label: label)
                scheduleBackspaceRepeat()
                continue
            } else if def.special == .space {
                trackpadTouch = touch
                trackpadStartX = touch.location(in: self).x
                trackpadAccumulated = 0
                trackpadActive = false
            }

            delegate?.deckView(self, didPressKey: def, label: label)
        }
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if showingAccents && !accentOptions.isEmpty, let popup = popupKeyDef {
                let pt = toDesignPoint(touch.location(in: self))
                let pillW: CGFloat = 96.0
                let totalW = pillW * CGFloat(accentOptions.count)
                let startX = max(24.0, min(KeyboardMetrics.designWidth - totalW - 24.0, popup.x - totalW * 0.5))
                let rawIdx = Int(floor((pt.x - startX) / pillW))
                let clamped = max(0, min(accentOptions.count - 1, rawIdx))
                if clamped != accentSelectedIndex {
                    accentSelectedIndex = clamped
                    setNeedsDisplay()
                }
                continue
            }

            if touch == trackpadTouch && spacebarTrackpadEnabled {
                let x = touch.location(in: self).x
                let totalMove = abs(x - trackpadStartX)
                if totalMove > 14.0 {
                    trackpadActive = true
                }
                if trackpadActive {
                    let prev = touch.previousLocation(in: self).x
                    trackpadAccumulated += (x - prev)
                    let stepPt: CGFloat = 11.0
                    while trackpadAccumulated >= stepPt {
                        trackpadAccumulated -= stepPt
                        delegate?.deckViewDidMoveSpacebarCursor(self, delta: 1)
                    }
                    while trackpadAccumulated <= -stepPt {
                        trackpadAccumulated += stepPt
                        delegate?.deckViewDidMoveSpacebarCursor(self, delta: -1)
                    }
                }
                continue
            }

            if touch == backspaceTouch && !backspaceSwipedWord {
                let dx = touch.location(in: self).x - backspaceStartX
                if dx < -38.0 {
                    backspaceSwipedWord = true
                    backspaceRepeatTimer?.invalidate()
                    backspaceRepeatTimer = nil
                    delegate?.deckViewDidSwipeDeleteWord(self)
                }
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let track = activeTouches.removeValue(forKey: touch) else { continue }
            longPressTimer?.invalidate()
            longPressTimer = nil

            if touch == backspaceTouch {
                backspaceRepeatTimer?.invalidate()
                backspaceRepeatTimer = nil
                backspaceTouch = nil
            }

            if showingAccents && !accentOptions.isEmpty && track.keyDef.id == popupKeyDef?.id {
                let chosen = accentOptions[max(0, min(accentOptions.count - 1, accentSelectedIndex))]
                delegate?.deckView(self, didSelectAccent: chosen)
                showingAccents = false
                accentOptions = []
                popupKeyDef = nil
                physics.releaseKey(track.keyDef.id)
                ensureAnimationRunning()
                continue
            }

            if touch == trackpadTouch {
                let wasTrackpad = trackpadActive
                trackpadTouch = nil
                trackpadActive = false
                physics.releaseKey(track.keyDef.id)
                ensureAnimationRunning()
                if wasTrackpad {
                    continue
                }
                delegate?.deckView(self, didReleaseKey: track.keyDef, label: track.label)
                continue
            }

            if track.keyDef.id == popupKeyDef?.id {
                popupKeyDef = nil
            }

            physics.releaseKey(track.keyDef.id)
            ensureAnimationRunning()
            delegate?.deckView(self, didReleaseKey: track.keyDef, label: track.label)
        }
        setNeedsDisplay()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        stopTimers()
        activeTouches.removeAll()
        trackpadTouch = nil
        trackpadActive = false
        backspaceTouch = nil
        popupKeyDef = nil
        showingAccents = false
        accentOptions = []
        physics.releaseAll()
        ensureAnimationRunning()
        setNeedsDisplay()
    }

    private func scheduleLongPressAccent(for def: KeyDef, baseLabel: String, touch: UITouch) {
        longPressTimer?.invalidate()
        guard let raw = KeyboardGeometry.rawLabel(for: def, layer: layerMode),
              let alternates = KeyboardGeometry.accentAlternates[raw],
              !alternates.isEmpty else {
            return
        }
        let timer = Timer.scheduledTimer(withTimeInterval: 0.34, repeats: false) { [weak self, weak touch] _ in
            guard let self = self, let touch = touch, self.activeTouches[touch] != nil else { return }
            let mapped = alternates.map { alt -> String in
                if self.layerMode == .abc && (self.shifted || self.capsLock) {
                    return alt.uppercased()
                }
                return alt
            }
            self.accentOptions = [baseLabel] + mapped
            self.accentSelectedIndex = 0
            self.showingAccents = true
            self.setNeedsDisplay()
        }
        longPressTimer = timer
    }

    private func scheduleBackspaceRepeat() {
        backspaceRepeatTimer?.invalidate()
        backspaceRepeatTimer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: false) { [weak self] _ in
            guard let self = self, self.backspaceTouch != nil else { return }
            self.backspaceRepeatTimer = Timer.scheduledTimer(withTimeInterval: 0.085, repeats: true) { [weak self] _ in
                guard let self = self, self.backspaceTouch != nil, !self.backspaceSwipedWord else { return }
                self.delegate?.deckViewDidRepeatBackspace(self)
            }
        }
    }

    // MARK: - CoreGraphics Drawing

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }

        // Background fill matching active mechanism mode
        let bgColor: UIColor
        switch mechanismView {
        case .classic:
            bgColor = UIColor(red: 0.835, green: 0.843, blue: 0.882, alpha: 1.0)
        case .crystal:
            bgColor = UIColor(red: 0.145, green: 0.165, blue: 0.212, alpha: 1.0)
        case .blueprint:
            bgColor = UIColor(red: 0.043, green: 0.106, blue: 0.188, alpha: 1.0)
        }
        backgroundColor = bgColor
        ctx.setFillColor(bgColor.cgColor)
        ctx.fill(rect)

        let t = designTransform(for: rect)
        ctx.saveGState()
        ctx.translateBy(x: t.offsetX, y: t.offsetY)
        ctx.scaleBy(x: t.scale, y: t.scale)

        drawChassis(ctx)
        drawTopSlots(ctx)
        drawCrossShaftsAndGimbalArcs(ctx)
        drawLeverBars(ctx)
        drawSpacebarSprings(ctx)
        drawKeyStems(ctx)
        drawAllKeys(ctx)

        if let popup = popupKeyDef {
            if showingAccents && !accentOptions.isEmpty {
                drawAccentPicker(ctx, anchor: popup, options: accentOptions, selected: accentSelectedIndex)
            } else {
                drawKeyPopup(ctx, anchor: popup, label: popupLabel)
            }
        }

        ctx.restoreGState()
    }

    private func drawChassis(_ ctx: CGContext) {
        let w = KeyboardMetrics.designWidth
        let h = KeyboardMetrics.designHeight
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        switch mechanismView {
        case .classic:
            let colors = [
                UIColor(red: 0.86, green: 0.87, blue: 0.90, alpha: 1.0).cgColor,
                UIColor(red: 0.78, green: 0.80, blue: 0.84, alpha: 1.0).cgColor,
                UIColor(red: 0.70, green: 0.72, blue: 0.77, alpha: 1.0).cgColor,
            ] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 0.55, 1]) {
                ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: h), options: [])
            }
            // Recessed dark keybed well
            let well = UIBezierPath(roundedRect: CGRect(x: 22, y: 128, width: w - 44, height: 790), cornerRadius: 34)
            ctx.setFillColor(UIColor(red: 0.09, green: 0.10, blue: 0.13, alpha: 1.0).cgColor)
            ctx.addPath(well.cgPath)
            ctx.fillPath()
            ctx.setStrokeColor(UIColor(white: 1.0, alpha: 0.45).cgColor)
            ctx.setLineWidth(4)
            ctx.addPath(well.cgPath)
            ctx.strokePath()

            // Top milled bridge bar
            let bridge = UIBezierPath(roundedRect: CGRect(x: 18, y: 14, width: w - 36, height: 266), cornerRadius: 28)
            let bridgeColors = [
                UIColor(red: 0.92, green: 0.93, blue: 0.96, alpha: 1.0).cgColor,
                UIColor(red: 0.80, green: 0.82, blue: 0.86, alpha: 1.0).cgColor,
            ] as CFArray
            ctx.saveGState()
            ctx.addPath(bridge.cgPath)
            ctx.clip()
            if let grad = CGGradient(colorsSpace: colorSpace, colors: bridgeColors, locations: [0, 1]) {
                ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 14), end: CGPoint(x: 0, y: 280), options: [])
            }
            ctx.restoreGState()

        case .crystal:
            let colors = [
                UIColor(red: 0.18, green: 0.21, blue: 0.27, alpha: 1.0).cgColor,
                UIColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1.0).cgColor,
            ] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
                ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: h), options: [])
            }
            let well = UIBezierPath(roundedRect: CGRect(x: 22, y: 128, width: w - 44, height: 790), cornerRadius: 34)
            ctx.setFillColor(UIColor(red: 0.06, green: 0.07, blue: 0.10, alpha: 0.96).cgColor)
            ctx.addPath(well.cgPath)
            ctx.fillPath()
            ctx.setStrokeColor(UIColor(red: 0.56, green: 0.78, blue: 0.98, alpha: 0.42).cgColor)
            ctx.setLineWidth(3)
            ctx.addPath(well.cgPath)
            ctx.strokePath()

            let bridge = UIBezierPath(roundedRect: CGRect(x: 18, y: 14, width: w - 36, height: 266), cornerRadius: 28)
            ctx.setFillColor(UIColor(red: 0.36, green: 0.48, blue: 0.62, alpha: 0.20).cgColor)
            ctx.addPath(bridge.cgPath)
            ctx.fillPath()
            ctx.setStrokeColor(UIColor(red: 0.66, green: 0.85, blue: 1.0, alpha: 0.40).cgColor)
            ctx.setLineWidth(2.5)
            ctx.addPath(bridge.cgPath)
            ctx.strokePath()

        case .blueprint:
            // Engineering CAD grid background
            ctx.setStrokeColor(UIColor(red: 0.22, green: 0.62, blue: 0.94, alpha: 0.14).cgColor)
            ctx.setLineWidth(1.5)
            var gx: CGFloat = 0
            while gx <= w {
                ctx.move(to: CGPoint(x: gx, y: 0))
                ctx.addLine(to: CGPoint(x: gx, y: h))
                gx += 44
            }
            var gy: CGFloat = 0
            while gy <= h {
                ctx.move(to: CGPoint(x: 0, y: gy))
                ctx.addLine(to: CGPoint(x: w, y: gy))
                gy += 44
            }
            ctx.strokePath()

            let well = UIBezierPath(roundedRect: CGRect(x: 22, y: 128, width: w - 44, height: 790), cornerRadius: 34)
            ctx.setStrokeColor(UIColor(red: 0.35, green: 0.78, blue: 1.0, alpha: 0.62).cgColor)
            ctx.setLineWidth(3)
            ctx.addPath(well.cgPath)
            ctx.strokePath()

            // Corner blueprint ticks & CAD label
            drawCenteredText(
                ctx,
                text: "TYPEWRITER MK-I // 32-KEY • 17-BAR • TWIN-COIL SCHEMATIC",
                center: CGPoint(x: w * 0.5, y: 54),
                font: arvoFont(size: 20, bold: true),
                color: UIColor(red: 0.48, green: 0.86, blue: 1.0, alpha: 0.72)
            )
        }
    }

    private func drawTopSlots(_ ctx: CGContext) {
        let slotW = KeyboardMetrics.slotW
        let slotH = KeyboardMetrics.slotH
        for i in 0..<KeyboardMetrics.slotCount {
            let x = KeyboardMetrics.slotStartX + CGFloat(i) * KeyboardMetrics.slotPitch - slotW * 0.5
            let y = KeyboardMetrics.slotY - slotH * 0.5
            let rect = CGRect(x: x, y: y, width: slotW, height: slotH)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: slotW * 0.48)
            let p = CGFloat(physics.bars[.slot(i)]?.p ?? 0.0)

            switch mechanismView {
            case .classic:
                ctx.setFillColor(UIColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1.0).cgColor)
                ctx.addPath(path.cgPath)
                ctx.fillPath()
                ctx.setStrokeColor(UIColor(white: 1.0, alpha: 0.32).cgColor)
                ctx.setLineWidth(2)
                ctx.addPath(path.cgPath)
                ctx.strokePath()
                if p > 0.05 {
                    let glow = UIBezierPath(roundedRect: rect.insetBy(dx: 3, dy: 4), cornerRadius: 6)
                    ctx.setFillColor(UIColor(red: 0.71, green: 0.11, blue: 0.16, alpha: min(0.85, p * 0.9)).cgColor)
                    ctx.addPath(glow.cgPath)
                    ctx.fillPath()
                }
            case .crystal:
                ctx.setFillColor(UIColor(red: 0.04, green: 0.06, blue: 0.09, alpha: 0.92).cgColor)
                ctx.addPath(path.cgPath)
                ctx.fillPath()
                ctx.setStrokeColor(UIColor(red: 0.56, green: 0.85, blue: 1.0, alpha: 0.45 + p * 0.5).cgColor)
                ctx.setLineWidth(2)
                ctx.addPath(path.cgPath)
                ctx.strokePath()
            case .blueprint:
                ctx.setStrokeColor(UIColor(red: 0.40, green: 0.84, blue: 1.0, alpha: 0.55 + p * 0.45).cgColor)
                ctx.setLineWidth(2.2)
                ctx.addPath(path.cgPath)
                ctx.strokePath()
            }
        }
    }

    private func drawCrossShaftsAndGimbalArcs(_ ctx: CGContext) {
        let shaftColor: UIColor
        switch mechanismView {
        case .classic: shaftColor = UIColor(red: 0.25, green: 0.27, blue: 0.32, alpha: 0.88)
        case .crystal: shaftColor = UIColor(red: 0.52, green: 0.62, blue: 0.74, alpha: 0.52)
        case .blueprint: shaftColor = UIColor(red: 0.32, green: 0.76, blue: 0.98, alpha: 0.38)
        }

        for r in 0..<4 {
            let yBase = KeyboardMetrics.rowY[r] + CGFloat(physics.rowTremor[r] * 1.4)
            ctx.setStrokeColor(shaftColor.cgColor)
            ctx.setLineWidth(mechanismView == .blueprint ? 2.5 : 10.0)
            ctx.move(to: CGPoint(x: 48, y: yBase))
            ctx.addLine(to: CGPoint(x: KeyboardMetrics.designWidth - 48, y: yBase))
            ctx.strokePath()
        }

        // Split gimbal C-arcs behind the outer cluster keys
        let arcColor = mechanismView == .blueprint
            ? UIColor(red: 0.45, green: 0.88, blue: 1.0, alpha: 0.52)
            : UIColor(red: 0.42, green: 0.46, blue: 0.54, alpha: mechanismView == .crystal ? 0.55 : 0.40)
        ctx.setStrokeColor(arcColor.cgColor)
        ctx.setLineWidth(mechanismView == .blueprint ? 3.0 : 8.0)

        let leftArc = UIBezierPath(arcCenter: CGPoint(x: 165, y: 500), radius: 138, startAngle: .pi * 0.68, endAngle: .pi * 1.32, clockwise: true)
        ctx.addPath(leftArc.cgPath)
        ctx.strokePath()

        let rightArc = UIBezierPath(arcCenter: CGPoint(x: KeyboardMetrics.designWidth - 165, y: 500), radius: 138, startAngle: -.pi * 0.32, endAngle: .pi * 0.32, clockwise: true)
        ctx.addPath(rightArc.cgPath)
        ctx.strokePath()
    }

    private func drawLeverBars(_ ctx: CGContext) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let classicSteel = [
            UIColor(red: 0.14, green: 0.16, blue: 0.20, alpha: 1.0).cgColor,
            UIColor(red: 0.58, green: 0.60, blue: 0.66, alpha: 1.0).cgColor,
            UIColor(red: 0.22, green: 0.24, blue: 0.29, alpha: 1.0).cgColor,
        ] as CFArray
        let grad = CGGradient(colorsSpace: colorSpace, colors: classicSteel, locations: [0, 0.35, 1])

        for i in 0..<KeyboardMetrics.slotCount {
            let state = physics.bars[.slot(i)]
            let p = CGFloat(state?.p ?? 0.0)
            let cam = CGFloat(state?.cam ?? 0.0)
            let tremor = CGFloat(state?.tremor ?? 0.0)
            let cx = KeyboardMetrics.slotStartX + CGFloat(i) * KeyboardMetrics.slotPitch + tremor * 0.9
            let yTop = KeyboardMetrics.slotY - 12.0 + p * 26.0
            let yBot = KeyboardMetrics.slotEndY[i] + p * 14.0 + cam * 6.0
            let barW: CGFloat = 14.0

            let rect = CGRect(x: cx - barW * 0.5, y: yTop, width: barW, height: max(20, yBot - yTop))
            if mechanismView == .blueprint {
                ctx.setStrokeColor(p > 0.05
                    ? UIColor(red: 1.0, green: 0.42, blue: 0.44, alpha: 0.95).cgColor
                    : UIColor(red: 0.42, green: 0.85, blue: 1.0, alpha: 0.52).cgColor)
                ctx.setLineWidth(p > 0.05 ? 3.5 : 2.0)
                ctx.stroke(rect)
            } else {
                ctx.saveGState()
                let path = UIBezierPath(roundedRect: rect, cornerRadius: 5.0)
                ctx.addPath(path.cgPath)
                ctx.clip()
                if let g = grad {
                    ctx.drawLinearGradient(g, start: CGPoint(x: rect.minX, y: 0), end: CGPoint(x: rect.maxX, y: 0), options: [])
                }
                if p > 0.05 {
                    let tintAlpha = mechanismView == .crystal ? min(0.85, p * 0.88) : min(0.45, p * 0.48)
                    ctx.setFillColor(UIColor(red: 0.90, green: 0.25, blue: 0.28, alpha: tintAlpha).cgColor)
                    ctx.fill(rect)
                }
                ctx.restoreGState()
            }

            // Pivot pin
            let pinRect = CGRect(x: cx - 5.5, y: yTop + 14, width: 11, height: 11)
            ctx.setFillColor(mechanismView == .blueprint
                ? UIColor(red: 0.55, green: 0.92, blue: 1.0, alpha: 0.9).cgColor
                : UIColor(red: 0.78, green: 0.82, blue: 0.88, alpha: 0.95).cgColor)
            ctx.fillEllipse(in: pinRect)
        }
    }

    private func drawSpacebarSprings(_ ctx: CGContext) {
        let stretch = CGFloat(physics.spaceSpringStretch)
        let twist = CGFloat(physics.spaceTorsionTwist)
        let leftX = KeyboardMetrics.slotStartX + 4.0 * KeyboardMetrics.slotPitch
        let rightX = KeyboardMetrics.slotStartX + 12.0 * KeyboardMetrics.slotPitch
        let topY: CGFloat = 716.0
        let botY: CGFloat = 900.0 + stretch * 22.0 + twist * 5.0

        // Torsion crossbar
        let barColor: UIColor
        switch mechanismView {
        case .classic: barColor = UIColor(red: 0.52, green: 0.56, blue: 0.64, alpha: 1.0)
        case .crystal: barColor = UIColor(red: 0.68, green: 0.86, blue: 1.0, alpha: 0.85)
        case .blueprint: barColor = UIColor(red: 0.48, green: 0.88, blue: 1.0, alpha: 0.88)
        }
        ctx.setStrokeColor(barColor.cgColor)
        ctx.setLineWidth(mechanismView == .blueprint ? 3.5 : 8.5)
        ctx.move(to: CGPoint(x: leftX - 42, y: botY - 8))
        ctx.addLine(to: CGPoint(x: rightX + 42, y: botY - 8))
        ctx.strokePath()

        for springX in [leftX, rightX] {
            let coils = 12
            let span = botY - topY
            let step = span / CGFloat(coils)
            let amp: CGFloat = 17.0
            let path = UIBezierPath()
            path.move(to: CGPoint(x: springX, y: topY))
            for c in 0..<coils {
                let yMid = topY + (CGFloat(c) + 0.5) * step
                let yEnd = topY + CGFloat(c + 1) * step
                let dir: CGFloat = (c % 2 == 0) ? 1.0 : -1.0
                path.addLine(to: CGPoint(x: springX + dir * amp, y: yMid))
                path.addLine(to: CGPoint(x: springX - dir * amp * 0.6, y: yEnd))
            }
            ctx.setStrokeColor(
                mechanismView == .blueprint
                    ? (stretch > 0.05 ? UIColor(red: 1.0, green: 0.46, blue: 0.44, alpha: 0.95).cgColor : UIColor(red: 0.42, green: 0.88, blue: 1.0, alpha: 0.9).cgColor)
                    : UIColor(red: 0.82, green: 0.86, blue: 0.92, alpha: mechanismView == .crystal ? 0.95 : 0.72).cgColor
            )
            ctx.setLineWidth(mechanismView == .blueprint ? 2.8 : 4.2)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addPath(path.cgPath)
            ctx.strokePath()
        }
    }

    private func drawKeyStems(_ ctx: CGContext) {
        let showStems = mechanismView != .classic
        for def in KeyboardGeometry.keyDefs {
            guard let stem = def.stem else { continue }
            let kp = physics.keys[def.id]
            let p = CGFloat(kp?.p ?? 0.0)
            guard showStems || p > 0.01 else { continue }
            let yStart = def.y + def.h * 0.35 + p * 22.0
            let yEnd = yStart + stem.len * 0.38
            ctx.setStrokeColor(
                mechanismView == .blueprint
                    ? UIColor(red: 0.42, green: 0.85, blue: 1.0, alpha: 0.35 + p * 0.6).cgColor
                    : UIColor(red: 0.62, green: 0.66, blue: 0.74, alpha: 0.55 + p * 0.4).cgColor
            )
            ctx.setLineWidth(mechanismView == .blueprint ? 2.0 : 8.0)
            ctx.move(to: CGPoint(x: stem.x, y: yStart))
            ctx.addLine(to: CGPoint(x: stem.x, y: yEnd))
            ctx.strokePath()
        }
    }

    private func drawAllKeys(_ ctx: CGContext) {
        for def in KeyboardGeometry.keyDefs {
            drawKey(ctx, def: def)
        }
    }

    private func drawKey(_ ctx: CGContext, def: KeyDef) {
        let p = CGFloat(physics.keys[def.id]?.p ?? 0.0)
        let pressShift = p * (def.heavy ? 18.0 : 16.0)
        let scale = 1.0 - p * 0.032

        let rect = CGRect(
            x: def.x - def.w * 0.5,
            y: def.y - def.h * 0.5 + pressShift,
            width: def.w,
            height: def.h
        )
        let corner = def.pill ? def.h * 0.46 : def.w * 0.5

        ctx.saveGState()
        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -rect.midX, y: -rect.midY)

        // Contact drop shadow
        let shadowOffset = max(3.0, 12.0 - p * 9.0)
        let shadowRect = rect.offsetBy(dx: 0, dy: shadowOffset)
        let shadowPath = UIBezierPath(roundedRect: shadowRect, cornerRadius: corner)
        if mechanismView != .blueprint {
            ctx.setFillColor(UIColor(red: 0.04, green: 0.05, blue: 0.08, alpha: mechanismView == .crystal ? 0.35 : 0.48).cgColor)
            ctx.addPath(shadowPath.cgPath)
            ctx.fillPath()
        }

        // Steel bezel rim
        let rimPath = UIBezierPath(roundedRect: rect, cornerRadius: corner)
        let faceRect = rect.insetBy(dx: 9.0, dy: 9.0)
        let facePath = UIBezierPath(roundedRect: faceRect, cornerRadius: max(12, corner - 9.0))

        switch mechanismView {
        case .classic:
            let rimColor = def.isRed
                ? UIColor(red: 0.62, green: 0.14, blue: 0.18, alpha: 1.0)
                : UIColor(red: 0.72, green: 0.74, blue: 0.79, alpha: 1.0)
            ctx.setFillColor(rimColor.cgColor)
            ctx.addPath(rimPath.cgPath)
            ctx.fillPath()
            ctx.setStrokeColor(UIColor(red: 0.25, green: 0.27, blue: 0.32, alpha: 0.65).cgColor)
            ctx.setLineWidth(2.5)
            ctx.addPath(rimPath.cgPath)
            ctx.strokePath()

            let faceColor: UIColor
            if def.isRed {
                faceColor = UIColor(red: 0.73, green: 0.13, blue: 0.18, alpha: 1.0)
            } else if def.special == .returnKey {
                faceColor = UIColor(red: 0.16, green: 0.18, blue: 0.22, alpha: 1.0)
            } else if def.special == .shift && (shifted || capsLock) && layerMode == .abc {
                faceColor = UIColor(red: 0.89, green: 0.92, blue: 0.98, alpha: 1.0)
            } else {
                faceColor = UIColor(red: 0.97, green: 0.96, blue: 0.93, alpha: 1.0)
            }
            ctx.setFillColor(faceColor.cgColor)
            ctx.addPath(facePath.cgPath)
            ctx.fillPath()

        case .crystal:
            // Translucent frosted acrylic cap showing live steel bars beneath
            let fill = def.isRed
                ? UIColor(red: 0.78, green: 0.16, blue: 0.22, alpha: 0.36)
                : UIColor(red: 0.78, green: 0.88, blue: 1.0, alpha: p > 0.05 ? 0.32 : 0.18)
            ctx.setFillColor(fill.cgColor)
            ctx.addPath(rimPath.cgPath)
            ctx.fillPath()
            ctx.setStrokeColor(UIColor(red: 0.80, green: 0.92, blue: 1.0, alpha: 0.75).cgColor)
            ctx.setLineWidth(3.0)
            ctx.addPath(rimPath.cgPath)
            ctx.strokePath()
            ctx.setStrokeColor(UIColor(white: 1.0, alpha: 0.28).cgColor)
            ctx.setLineWidth(1.5)
            ctx.addPath(facePath.cgPath)
            ctx.strokePath()

        case .blueprint:
            let stroke = def.isRed || p > 0.05
                ? UIColor(red: 1.0, green: 0.45, blue: 0.46, alpha: 0.95)
                : UIColor(red: 0.46, green: 0.86, blue: 1.0, alpha: 0.85)
            ctx.setFillColor(UIColor(red: 0.06, green: 0.15, blue: 0.26, alpha: 0.72).cgColor)
            ctx.addPath(rimPath.cgPath)
            ctx.fillPath()
            ctx.setStrokeColor(stroke.cgColor)
            ctx.setLineWidth(2.8)
            ctx.addPath(rimPath.cgPath)
            ctx.strokePath()
            ctx.setLineWidth(1.2)
            ctx.addPath(facePath.cgPath)
            ctx.strokePath()
        }

        // Foreground label / icon
        let inkColor: UIColor
        switch mechanismView {
        case .classic:
            inkColor = (def.isRed || def.special == .returnKey)
                ? UIColor.white
                : UIColor(red: 0.11, green: 0.12, blue: 0.16, alpha: 1.0)
        case .crystal:
            inkColor = UIColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 0.96)
        case .blueprint:
            inkColor = def.isRed
                ? UIColor(red: 1.0, green: 0.56, blue: 0.56, alpha: 1.0)
                : UIColor(red: 0.78, green: 0.95, blue: 1.0, alpha: 1.0)
        }

        drawKeyLegend(ctx, def: def, faceRect: faceRect, inkColor: inkColor)
        ctx.restoreGState()
    }

    private func drawKeyLegend(_ ctx: CGContext, def: KeyDef, faceRect: CGRect, inkColor: UIColor) {
        let center = CGPoint(x: faceRect.midX, y: faceRect.midY)
        switch def.special {
        case .none:
            let label = KeyboardGeometry.displayLabel(for: def, layer: layerMode, shifted: shifted, capsLock: capsLock)
            drawCenteredText(ctx, text: label, center: center, font: arvoFont(size: 50, bold: true), color: inkColor)

        case .shift:
            if let shiftText = KeyboardGeometry.layers[layerMode]?.shiftText {
                drawCenteredText(ctx, text: shiftText, center: center, font: arvoFont(size: 36, bold: true), color: inkColor)
            } else {
                drawShiftArrow(ctx, center: center, color: (shifted || capsLock) && mechanismView == .classic ? UIColor(red: 0.71, green: 0.11, blue: 0.16, alpha: 1.0) : inkColor, filled: shifted || capsLock)
                if capsLock {
                    let dot = CGRect(x: center.x - 16, y: center.y + 23, width: 32, height: 6)
                    ctx.setFillColor(UIColor(red: 0.71, green: 0.11, blue: 0.16, alpha: 1.0).cgColor)
                    ctx.addPath(UIBezierPath(roundedRect: dot, cornerRadius: 3).cgPath)
                    ctx.fillPath()
                }
            }

        case .backspace:
            drawBackspaceGlyph(ctx, center: center, color: inkColor)

        case .mode:
            let label = KeyboardGeometry.layers[layerMode]?.modeLabel ?? "123"
            drawCenteredText(ctx, text: label, center: center, font: arvoFont(size: 38, bold: true), color: inkColor)

        case .emoji:
            drawCenteredText(ctx, text: "☺", center: center, font: UIFont.systemFont(ofSize: 48, weight: .regular), color: inkColor)

        case .space:
            let text = trackpadActive ? "◄  CURSOR  ►" : "TYPEWRITER"
            drawCenteredText(
                ctx,
                text: text,
                center: center,
                font: arvoFont(size: 26, bold: true),
                color: inkColor.withAlphaComponent(trackpadActive ? 0.9 : 0.42)
            )

        case .returnKey:
            drawCenteredText(ctx, text: returnLabel.uppercased(), center: center, font: arvoFont(size: 30, bold: true), color: inkColor)
        }
    }

    private func drawShiftArrow(_ ctx: CGContext, center: CGPoint, color: UIColor, filled: Bool) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: center.x, y: center.y - 24))
        path.addLine(to: CGPoint(x: center.x + 24, y: center.y + 2))
        path.addLine(to: CGPoint(x: center.x + 11, y: center.y + 2))
        path.addLine(to: CGPoint(x: center.x + 11, y: center.y + 18))
        path.addLine(to: CGPoint(x: center.x - 11, y: center.y + 18))
        path.addLine(to: CGPoint(x: center.x - 11, y: center.y + 2))
        path.addLine(to: CGPoint(x: center.x - 24, y: center.y + 2))
        path.close()
        ctx.setStrokeColor(color.cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.setLineWidth(4.5)
        ctx.setLineJoin(.round)
        ctx.addPath(path.cgPath)
        ctx.drawPath(using: filled ? .fillStroke : .stroke)
    }

    private func drawBackspaceGlyph(_ ctx: CGContext, center: CGPoint, color: UIColor) {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: center.x - 28, y: center.y))
        path.addLine(to: CGPoint(x: center.x - 12, y: center.y - 19))
        path.addLine(to: CGPoint(x: center.x + 26, y: center.y - 19))
        path.addLine(to: CGPoint(x: center.x + 26, y: center.y + 19))
        path.addLine(to: CGPoint(x: center.x - 12, y: center.y + 19))
        path.close()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(4.5)
        ctx.setLineJoin(.round)
        ctx.addPath(path.cgPath)
        ctx.strokePath()

        ctx.move(to: CGPoint(x: center.x - 2, y: center.y - 8))
        ctx.addLine(to: CGPoint(x: center.x + 14, y: center.y + 8))
        ctx.move(to: CGPoint(x: center.x + 14, y: center.y - 8))
        ctx.addLine(to: CGPoint(x: center.x - 2, y: center.y + 8))
        ctx.strokePath()
    }

    private func drawKeyPopup(_ ctx: CGContext, anchor: KeyDef, label: String) {
        let rect = CGRect(x: anchor.x - 62, y: anchor.y - 198, width: 124, height: 128)
        let path = UIBezierPath(roundedRect: rect, cornerRadius: 24)
        ctx.setFillColor(UIColor(red: 0.99, green: 0.98, blue: 0.96, alpha: 0.98).cgColor)
        ctx.addPath(path.cgPath)
        ctx.fillPath()
        ctx.setStrokeColor(UIColor(red: 0.14, green: 0.16, blue: 0.22, alpha: 0.35).cgColor)
        ctx.setLineWidth(3)
        ctx.addPath(path.cgPath)
        ctx.strokePath()
        drawCenteredText(ctx, text: label, center: CGPoint(x: rect.midX, y: rect.midY), font: arvoFont(size: 64, bold: true), color: UIColor(red: 0.10, green: 0.11, blue: 0.15, alpha: 1.0))
    }

    private func drawAccentPicker(_ ctx: CGContext, anchor: KeyDef, options: [String], selected: Int) {
        let pillW: CGFloat = 96.0
        let totalW = pillW * CGFloat(options.count)
        let startX = max(24.0, min(KeyboardMetrics.designWidth - totalW - 24.0, anchor.x - totalW * 0.5))
        let barRect = CGRect(x: startX, y: anchor.y - 186, width: totalW, height: 112)
        let barPath = UIBezierPath(roundedRect: barRect, cornerRadius: 22)
        ctx.setFillColor(UIColor(red: 0.14, green: 0.16, blue: 0.21, alpha: 0.96).cgColor)
        ctx.addPath(barPath.cgPath)
        ctx.fillPath()
        ctx.setStrokeColor(UIColor(white: 1.0, alpha: 0.28).cgColor)
        ctx.setLineWidth(2.5)
        ctx.addPath(barPath.cgPath)
        ctx.strokePath()

        for (i, option) in options.enumerated() {
            let cell = CGRect(x: startX + CGFloat(i) * pillW + 6, y: barRect.minY + 8, width: pillW - 12, height: barRect.height - 16)
            if i == selected {
                ctx.setFillColor(UIColor(red: 0.71, green: 0.11, blue: 0.16, alpha: 1.0).cgColor)
                ctx.addPath(UIBezierPath(roundedRect: cell, cornerRadius: 16).cgPath)
                ctx.fillPath()
            }
            drawCenteredText(ctx, text: option, center: CGPoint(x: cell.midX, y: cell.midY), font: arvoFont(size: 46, bold: true), color: .white)
        }
    }

    private func drawCenteredText(_ ctx: CGContext, text: String, center: CGPoint, font: UIFont, color: UIColor) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
        ]
        let ns = text as NSString
        let size = ns.size(withAttributes: attrs)
        let point = CGPoint(x: center.x - size.width * 0.5, y: center.y - size.height * 0.5)
        UIGraphicsPushContext(ctx)
        ns.draw(at: point, withAttributes: attrs)
        UIGraphicsPopContext()
    }

    private func arvoFont(size: CGFloat, bold: Bool) -> UIFont {
        let name = bold ? "Arvo-Bold" : "Arvo-Regular"
        if let f = UIFont(name: name, size: size) {
            return f
        }
        return UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
    }
}
