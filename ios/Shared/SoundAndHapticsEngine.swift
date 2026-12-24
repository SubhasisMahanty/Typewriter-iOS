import AVFoundation
import Foundation
import UIKit

enum SoundType {
    case key
    case space
    case returnKey
    case backspace
    case mode
}

/// Plays Typewriter's 7 real sampled mechanical WAV strikes with ambient mixing
/// (never pauses user music and respects the iPhone silent switch) plus crisp/heavy haptics.
final class SoundAndHapticsEngine {
    private let audioQueue = DispatchQueue(label: "com.typewriter.audio", qos: .userInteractive)
    private var strikePools: [[AVAudioPlayer]] = []
    private var backspacePool: [AVAudioPlayer] = []
    private var spaceReturnPool: [AVAudioPlayer] = []
    private var modePool: [AVAudioPlayer] = []
    private var sessionConfigured = false

    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let heavyImpact = UIImpactFeedbackGenerator(style: .heavy)

    init() {
        configureSession()
        loadPools()
        lightImpact.prepare()
        mediumImpact.prepare()
        heavyImpact.prepare()
    }

    private func configureSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.ambient, options: [.mixWithOthers])
            try session.setActive(true)
            sessionConfigured = true
        } catch {
            // Extensions without Full Access cannot activate AVAudioSession; fail silently.
            sessionConfigured = false
        }
    }

    private func makePlayers(resourceName: String, copies: Int) -> [AVAudioPlayer] {
        guard let url = Bundle.main.url(forResource: resourceName, withExtension: "wav") else {
            return []
        }
        var players: [AVAudioPlayer] = []
        players.reserveCapacity(copies)
        for _ in 0..<copies {
            do {
                let player = try AVAudioPlayer(contentsOf: url)
                player.enableRate = true
                player.prepareToPlay()
                players.append(player)
            } catch {
                break
            }
        }
        return players
    }

    private func loadPools() {
        strikePools = [
            makePlayers(resourceName: "key_strike_1", copies: 2),
            makePlayers(resourceName: "key_strike_2", copies: 2),
            makePlayers(resourceName: "key_strike_3", copies: 2),
            makePlayers(resourceName: "key_strike_4", copies: 2),
        ].filter { !$0.isEmpty }
        backspacePool = makePlayers(resourceName: "key_backspace", copies: 3)
        spaceReturnPool = makePlayers(resourceName: "key_space_return", copies: 2)
        modePool = makePlayers(resourceName: "key_mode", copies: 2)
    }

    private func pickPlayer(from pool: [AVAudioPlayer]) -> AVAudioPlayer? {
        guard !pool.isEmpty else { return nil }
        if let idle = pool.first(where: { !$0.isPlaying }) {
            return idle
        }
        return pool.first
    }

    func playSound(_ type: SoundType, volume: Double) {
        let vol = Float(max(0.0, min(1.0, volume)))
        guard vol > 0.005 else { return }
        audioQueue.async { [weak self] in
            guard let self = self else { return }
            if !self.sessionConfigured {
                self.configureSession()
            }
            let player: AVAudioPlayer?
            let rate: Float
            switch type {
            case .space, .returnKey:
                player = self.pickPlayer(from: self.spaceReturnPool)
                rate = 1.0
            case .backspace:
                player = self.pickPlayer(from: self.backspacePool)
                rate = 0.97 + Float.random(in: 0.0...0.06)
            case .mode:
                player = self.pickPlayer(from: self.modePool)
                rate = 1.0
            case .key:
                let group = self.strikePools.randomElement() ?? []
                player = self.pickPlayer(from: group)
                rate = 0.96 + Float.random(in: 0.0...0.08)
            }
            guard let active = player else { return }
            active.volume = vol
            active.rate = rate
            active.currentTime = 0
            active.play()
        }
    }

    func haptic(level: Int, heavy: Bool) {
        guard level > 0 else { return }
        if level >= 2 {
            if heavy {
                heavyImpact.impactOccurred(intensity: 1.0)
                heavyImpact.prepare()
            } else {
                mediumImpact.impactOccurred(intensity: 0.92)
                mediumImpact.prepare()
            }
        } else {
            if heavy {
                mediumImpact.impactOccurred(intensity: 0.65)
                mediumImpact.prepare()
            } else {
                lightImpact.impactOccurred(intensity: 0.72)
                lightImpact.prepare()
            }
        }
    }
}
