import CoreGraphics
import Foundation

enum KeyPhase {
    case idle
    case down
    case hold
    case up
}

final class KeyPhysState {
    let def: KeyDef
    var phase: KeyPhase = .idle
    var t: Double = 0.0
    var p: Double = 0.0
    var startP: Double = 0.0
    var held: Bool = false

    init(def: KeyDef) {
        self.def = def
    }
}

final class BarPhysState {
    var p: Double = 0.0
    var v: Double = 0.0
    var cam: Double = 0.0
    var camV: Double = 0.0
    var tremor: Double = 0.0
    var tremorV: Double = 0.0
}

/// Critically-damped mechanical kinematics engine ported directly from Typewriter's
/// Dart KeyboardPhysicsController: committed full-stroke travel, lever bar follow-through,
/// sympathetic neighbor tremor, twin Spacebar coil overshoot, and Voronoi gap hit-testing.
final class KeyboardPhysicsController {
    let keys: [String: KeyPhysState]
    var bars: [BarID: BarPhysState]

    var slowMo: Bool = false
    private(set) var isActive: Bool = false

    var spaceSpringStretch: Double = 0.0
    private var spaceSpringV: Double = 0.0
    var spaceTorsionTwist: Double = 0.0
    private var spaceTorsionV: Double = 0.0
    var rowTremor: [Double] = [0.0, 0.0, 0.0, 0.0]
    private var rowTremorV: [Double] = [0.0, 0.0, 0.0, 0.0]

    init() {
        var keyMap: [String: KeyPhysState] = [:]
        for def in KeyboardGeometry.keyDefs {
            keyMap[def.id] = KeyPhysState(def: def)
        }
        self.keys = keyMap

        var barMap: [BarID: BarPhysState] = [:]
        for i in 0..<KeyboardMetrics.slotCount {
            barMap[.slot(i)] = BarPhysState()
        }
        barMap[.left0] = BarPhysState()
        barMap[.left1] = BarPhysState()
        barMap[.right0] = BarPhysState()
        barMap[.right1] = BarPhysState()
        barMap[.space] = BarPhysState()
        self.bars = barMap
    }

    private static func easeStrikeDown(_ u: Double) -> Double {
        if u < 0.5 {
            return 2.4 * u * u * u + 0.4 * u * u
        }
        return 1.0 - pow(1.0 - u, 2.6)
    }

    private static func easeSpringUp(_ u: Double) -> Double {
        return 1.0 - pow(1.0 - u, 2.45)
    }

    func pressKey(_ id: String) {
        guard let kp = keys[id] else { return }
        kp.held = true
        kp.startP = kp.p
        kp.phase = .down
        kp.t = 0.0

        for b in kp.def.bars {
            bars[b]?.v += (b.isSpace ? 3.2 : 4.2)
            bars[b]?.camV += (b.isSpace ? 7.0 : 12.5)
            if let idx = b.slotIndex {
                bars[.slot(idx - 1)]?.tremorV += 18.0
                bars[.slot(idx + 1)]?.tremorV += 18.0
                bars[.slot(idx - 2)]?.tremorV += 7.5
                bars[.slot(idx + 2)]?.tremorV += 7.5
            }
        }
        let r = max(0, min(3, kp.def.row))
        rowTremorV[r] += kp.def.heavy ? 22.0 : 13.5
        if id == "space" {
            spaceSpringV += 6.5
            spaceTorsionV += 7.5
        }
        isActive = true
    }

    func releaseKey(_ id: String) {
        guard let kp = keys[id] else { return }
        kp.held = false
        isActive = true
    }

    func releaseAll() {
        for kp in keys.values {
            kp.held = false
        }
        isActive = true
    }

    @discardableResult
    func step(_ dtSeconds: Double) -> Bool {
        var dt = max(0.0, min(0.032, dtSeconds))
        if slowMo { dt *= 0.25 }
        guard dt > 0.0 else { return isActive }

        var anyActive = false
        var barTargets: [BarID: Double] = [:]
        barTargets.reserveCapacity(bars.count)
        for bk in bars.keys {
            barTargets[bk] = 0.0
        }

        for kp in keys.values {
            let downDur = kp.def.heavy ? 0.056 : 0.044
            let holdMin = kp.def.heavy ? 0.054 : 0.046
            let upDur = kp.def.heavy ? 0.145 : 0.118

            switch kp.phase {
            case .down:
                kp.t += dt
                let u = max(0.0, min(1.0, kp.t / downDur))
                kp.p = kp.startP + (1.0 - kp.startP) * Self.easeStrikeDown(u)
                if u >= 1.0 {
                    kp.p = 1.0
                    kp.phase = .hold
                    kp.t = 0.0
                }
                anyActive = true

            case .hold:
                kp.p = 1.0
                kp.t += dt
                if !kp.held && kp.t >= holdMin {
                    kp.phase = .up
                    kp.t = 0.0
                    kp.startP = 1.0
                }
                anyActive = true

            case .up:
                kp.t += dt
                let u = max(0.0, min(1.0, kp.t / upDur))
                kp.p = kp.startP * (1.0 - Self.easeSpringUp(u))
                if u >= 1.0 {
                    kp.p = 0.0
                    kp.phase = .idle
                    kp.t = 0.0
                } else {
                    anyActive = true
                }

            case .idle:
                break
            }

            if kp.p > 0.001 {
                for b in kp.def.bars {
                    let prev = barTargets[b] ?? 0.0
                    if kp.p > prev {
                        barTargets[b] = kp.p
                    }
                }
            }
        }

        for (bk, bp) in bars {
            let tgt = barTargets[bk] ?? 0.0
            let diff = tgt - bp.p

            if abs(diff) > 0.001 || abs(bp.v) > 0.003 {
                let k = bk.isSpace ? 420.0 : 520.0
                let c = bk.isSpace ? 32.0 : 36.0
                let a = k * diff - c * bp.v
                bp.v += a * dt
                bp.p += bp.v * dt
                if bp.p < 0.0 {
                    bp.p = 0.0
                    bp.v = 0.0
                }
                anyActive = true
            } else {
                bp.p = tgt
                bp.v = 0.0
            }

            let camDiff = tgt - bp.cam
            if abs(camDiff) > 0.001 || abs(bp.camV) > 0.003 {
                let kCam = bk.isSpace ? 320.0 : 410.0
                let cCam = bk.isSpace ? 22.0 : 25.0
                let aCam = kCam * camDiff - cCam * bp.camV
                bp.camV += aCam * dt
                bp.cam += bp.camV * dt
                if bp.cam < 0.0 {
                    bp.cam = 0.0
                    bp.camV = 0.0
                }
                anyActive = true
            } else {
                bp.cam = tgt
                bp.camV = 0.0
            }

            if abs(bp.tremor) > 0.002 || abs(bp.tremorV) > 0.005 {
                let ta = -780.0 * bp.tremor - 24.0 * bp.tremorV
                bp.tremorV += ta * dt
                bp.tremor += bp.tremorV * dt
                anyActive = true
            } else {
                bp.tremor = 0.0
                bp.tremorV = 0.0
            }
        }

        let spP = bars[.space]?.p ?? 0.0
        if abs(spP - spaceSpringStretch) > 0.001 || abs(spaceSpringV) > 0.003 {
            let a = 360.0 * (spP - spaceSpringStretch) - 21.0 * spaceSpringV
            spaceSpringV += a * dt
            spaceSpringStretch += spaceSpringV * dt
            anyActive = true
        } else {
            spaceSpringStretch = spP
            spaceSpringV = 0.0
        }

        if abs(spP - spaceTorsionTwist) > 0.001 || abs(spaceTorsionV) > 0.003 {
            let a = 330.0 * (spP - spaceTorsionTwist) - 20.0 * spaceTorsionV
            spaceTorsionV += a * dt
            spaceTorsionTwist += spaceTorsionV * dt
            anyActive = true
        } else {
            spaceTorsionTwist = spP
            spaceTorsionV = 0.0
        }

        for r in 0..<4 {
            if abs(rowTremor[r]) > 0.002 || abs(rowTremorV[r]) > 0.005 {
                let ta = -880.0 * rowTremor[r] - 26.0 * rowTremorV[r]
                rowTremorV[r] += ta * dt
                rowTremor[r] += rowTremorV[r] * dt
                anyActive = true
            } else {
                rowTremor[r] = 0.0
                rowTremorV[r] = 0.0
            }
        }

        isActive = anyActive
        return anyActive
    }

    /// Hit-tests a point in 1320 x 1040 logical design coordinates with Voronoi fallback.
    func hitTest(_ designPos: CGPoint) -> String? {
        var bestId: String?
        var bestDistSq: CGFloat = .infinity

        for def in KeyboardGeometry.keyDefs {
            if def.hitRect.contains(designPos) {
                let dx = designPos.x - def.x
                let dy = designPos.y - def.y
                let d2 = dx * dx + dy * dy
                if d2 < bestDistSq {
                    bestDistSq = d2
                    bestId = def.id
                }
            }
        }
        if bestId != nil { return bestId }

        if designPos.y >= 230.0 && designPos.y <= 955.0 {
            for def in KeyboardGeometry.keyDefs {
                let minX = def.x - def.w * 0.35
                let maxX = def.x + def.w * 0.35
                let clampedX = max(minX, min(maxX, designPos.x))
                let dx = designPos.x - clampedX
                let dy = designPos.y - def.y
                let d2 = dx * dx + dy * dy
                if d2 < 105.0 * 105.0 && d2 < bestDistSq {
                    bestDistSq = d2
                    bestId = def.id
                }
            }
        }
        return bestId
    }
}
