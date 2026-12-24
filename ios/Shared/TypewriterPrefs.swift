import Foundation

enum MechanismView: Int, CaseIterable, Identifiable {
    case classic = 0
    case crystal = 1
    case blueprint = 2

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .classic: return "Classic"
        case .crystal: return "Crystal"
        case .blueprint: return "Blueprint"
        }
    }

    var shortBadge: String {
        switch self {
        case .classic: return "CLASSIC"
        case .crystal: return "X-RAY"
        case .blueprint: return "CAD"
        }
    }
}

struct KeyboardPreferences: Equatable {
    var soundEnabled: Bool = true
    var soundVolume: Double = 0.85
    var hapticsLevel: Int = 1 // 0 = Off, 1 = Crisp, 2 = Heavy
    var autoCaps: Bool = true
    var predictionsEnabled: Bool = true
    var autoCorrectOnSpace: Bool = true
    var spacebarTrackpad: Bool = true
    var doubleSpacePeriod: Bool = true
    var slowMo: Bool = false
    var mechanismView: MechanismView = .classic
}

final class TypewriterPrefsStore {
    static let shared = TypewriterPrefsStore()

    static let keySoundEnabled = "soundEnabled"
    static let keySoundVolume = "soundVolume"
    static let keyHapticsLevel = "hapticsLevel"
    static let keyAutoCaps = "autoCaps"
    static let keyPredictionsEnabled = "predictionsEnabled"
    static let keyAutoCorrect = "autoCorrectOnSpace"
    static let keySpacebarTrackpad = "spacebarTrackpad"
    static let keyDoubleSpacePeriod = "doubleSpacePeriod"
    static let keySlowMo = "slowMo"
    static let keyMechanismView = "mechanismView"
    static let keyClipboardHistory = "clipboardHistory"
    static let maxClipboardItems = 15

    static let didChangeNotification = Notification.Name("TypewriterPrefsStoreDidChange")

    private let suiteName: String
    private let defaults: UserDefaults
    let usesAppGroup: Bool

    private init() {
        let configured = Bundle.main.object(forInfoDictionaryKey: "TypewriterAppGroup") as? String
        let groupID = (configured?.isEmpty == false ? configured : nil) ?? "group.com.typewriter.keyboard"
        self.suiteName = groupID
        if let groupDefaults = UserDefaults(suiteName: groupID) {
            self.defaults = groupDefaults
            self.usesAppGroup = true
        } else {
            // Safe fallback when a sideloader strips App Group entitlements.
            self.defaults = UserDefaults.standard
            self.usesAppGroup = false
        }
    }

    func load() -> KeyboardPreferences {
        var prefs = KeyboardPreferences()
        if defaults.object(forKey: Self.keySoundEnabled) != nil {
            prefs.soundEnabled = defaults.bool(forKey: Self.keySoundEnabled)
        }
        if defaults.object(forKey: Self.keySoundVolume) != nil {
            prefs.soundVolume = max(0.0, min(1.0, defaults.double(forKey: Self.keySoundVolume)))
        }
        if defaults.object(forKey: Self.keyHapticsLevel) != nil {
            prefs.hapticsLevel = max(0, min(2, defaults.integer(forKey: Self.keyHapticsLevel)))
        }
        if defaults.object(forKey: Self.keyAutoCaps) != nil {
            prefs.autoCaps = defaults.bool(forKey: Self.keyAutoCaps)
        }
        if defaults.object(forKey: Self.keyPredictionsEnabled) != nil {
            prefs.predictionsEnabled = defaults.bool(forKey: Self.keyPredictionsEnabled)
        }
        if defaults.object(forKey: Self.keyAutoCorrect) != nil {
            prefs.autoCorrectOnSpace = defaults.bool(forKey: Self.keyAutoCorrect)
        }
        if defaults.object(forKey: Self.keySpacebarTrackpad) != nil {
            prefs.spacebarTrackpad = defaults.bool(forKey: Self.keySpacebarTrackpad)
        }
        if defaults.object(forKey: Self.keyDoubleSpacePeriod) != nil {
            prefs.doubleSpacePeriod = defaults.bool(forKey: Self.keyDoubleSpacePeriod)
        }
        if defaults.object(forKey: Self.keySlowMo) != nil {
            prefs.slowMo = defaults.bool(forKey: Self.keySlowMo)
        }
        if defaults.object(forKey: Self.keyMechanismView) != nil {
            let raw = defaults.integer(forKey: Self.keyMechanismView)
            prefs.mechanismView = MechanismView(rawValue: raw) ?? .classic
        }
        return prefs
    }

    func save(_ prefs: KeyboardPreferences) {
        defaults.set(prefs.soundEnabled, forKey: Self.keySoundEnabled)
        defaults.set(max(0.0, min(1.0, prefs.soundVolume)), forKey: Self.keySoundVolume)
        defaults.set(max(0, min(2, prefs.hapticsLevel)), forKey: Self.keyHapticsLevel)
        defaults.set(prefs.autoCaps, forKey: Self.keyAutoCaps)
        defaults.set(prefs.predictionsEnabled, forKey: Self.keyPredictionsEnabled)
        defaults.set(prefs.autoCorrectOnSpace, forKey: Self.keyAutoCorrect)
        defaults.set(prefs.spacebarTrackpad, forKey: Self.keySpacebarTrackpad)
        defaults.set(prefs.doubleSpacePeriod, forKey: Self.keyDoubleSpacePeriod)
        defaults.set(prefs.slowMo, forKey: Self.keySlowMo)
        defaults.set(prefs.mechanismView.rawValue, forKey: Self.keyMechanismView)
        defaults.synchronize()
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    func loadClipboardHistory() -> [String] {
        return defaults.stringArray(forKey: Self.keyClipboardHistory) ?? []
    }

    func recordClipboardItem(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let capped = trimmed.count > 2000 ? String(trimmed.prefix(2000)) : trimmed
        var items = loadClipboardHistory()
        items.removeAll { $0 == capped }
        items.insert(capped, at: 0)
        if items.count > Self.maxClipboardItems {
            items = Array(items.prefix(Self.maxClipboardItems))
        }
        defaults.set(items, forKey: Self.keyClipboardHistory)
    }

    func clearClipboardHistory() {
        defaults.removeObject(forKey: Self.keyClipboardHistory)
    }
}
