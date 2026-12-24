import CoreGraphics
import Foundation

enum KeyboardMetrics {
    static let designWidth: CGFloat = 1320.0
    static let designHeight: CGFloat = 1040.0
    static let aspectRatio: CGFloat = designHeight / designWidth

    static let slotCount: Int = 17
    static let slotPitch: CGFloat = 47.9
    static let slotStartX: CGFloat = 272.0
    static let slotY: CGFloat = 179.0
    static let slotH: CGFloat = 74.0
    static let slotW: CGFloat = 21.0

    static let rowY: [CGFloat] = [365.0, 500.0, 645.0, 804.0]
    static let keyDiameter: CGFloat = 116.0

    static let slotEndY: [CGFloat] = [
        760.0, // 0
        488.0, // 1
        488.0, // 2
        866.0, // 3
        716.0, // 4 -> Spacebar left spring anchor
        488.0, // 5
        756.0, // 6
        488.0, // 7
        756.0, // 8
        488.0, // 9
        488.0, // 10
        756.0, // 11
        716.0, // 12 -> Spacebar right spring anchor
        866.0, // 13
        488.0, // 14
        488.0, // 15
        760.0, // 16
    ]
}

enum BarID: Hashable {
    case slot(Int)
    case left0
    case left1
    case right0
    case right1
    case space

    var isSpace: Bool {
        if case .space = self { return true }
        return false
    }

    var slotIndex: Int? {
        if case .slot(let idx) = self { return idx }
        return nil
    }
}

struct KnuckleDef {
    let x: CGFloat
    let y: CGFloat
    let w: CGFloat
}

struct StemDef {
    let x: CGFloat
    let len: CGFloat
    let knuckle: KnuckleDef?

    init(x: CGFloat, len: CGFloat, knuckle: KnuckleDef? = nil) {
        self.x = x
        self.len = len
        self.knuckle = knuckle
    }
}

enum KeySpecial {
    case none
    case shift
    case backspace
    case mode
    case emoji
    case space
    case returnKey
}

struct KeyDef: Identifiable {
    let id: String
    let row: Int
    let col: Int
    let x: CGFloat
    let y: CGFloat
    let w: CGFloat
    let h: CGFloat
    let bars: [BarID]
    let special: KeySpecial
    let pill: Bool
    let isRed: Bool
    let heavy: Bool
    let stem: StemDef?

    init(
        id: String,
        row: Int,
        col: Int,
        x: CGFloat,
        y: CGFloat,
        w: CGFloat,
        h: CGFloat,
        bars: [BarID],
        special: KeySpecial = .none,
        pill: Bool = false,
        isRed: Bool = false,
        heavy: Bool = false,
        stem: StemDef? = nil
    ) {
        self.id = id
        self.row = row
        self.col = col
        self.x = x
        self.y = y
        self.w = w
        self.h = h
        self.bars = bars
        self.special = special
        self.pill = pill
        self.isRed = isRed
        self.heavy = heavy
        self.stem = stem
    }

    var hitRect: CGRect {
        let hw = (w + 10.0) * 0.5
        let hh = (h + 26.0) * 0.5
        return CGRect(x: x - hw, y: y - hh, width: hw * 2.0, height: hh * 2.0)
    }

    var center: CGPoint {
        CGPoint(x: x, y: y)
    }
}

enum KeyboardLayer: CaseIterable {
    case abc
    case num
    case sym
}

struct LayerConfig {
    let r1: [String]
    let r2: [String]
    let r3: [String]
    let shiftText: String?
    let modeLabel: String
    let modeNumStyle: Bool
}

enum KeyboardGeometry {
    static let layers: [KeyboardLayer: LayerConfig] = [
        .abc: LayerConfig(
            r1: ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P"],
            r2: ["A", "S", "D", "F", "G", "H", "J", "K", "L"],
            r3: ["Z", "X", "C", "V", "B", "N", "M"],
            shiftText: nil,
            modeLabel: "123",
            modeNumStyle: true
        ),
        .num: LayerConfig(
            r1: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
            r2: ["-", "/", ":", ";", "(", ")", "$", "@", "\u{201D}"],
            r3: [".", ",", "&", "?", "!", "\u{2018}", "\u{2019}"],
            shiftText: "#+=",
            modeLabel: "ABC",
            modeNumStyle: false
        ),
        .sym: LayerConfig(
            r1: ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="],
            r2: ["_", "\\", "|", "~", "<", ">", "€", "£", "¥"],
            r3: [".", ",", "&", "?", "!", "\u{2018}", "\u{2019}"],
            shiftText: "123",
            modeLabel: "ABC",
            modeNumStyle: false
        ),
    ]

    static let accentAlternates: [String: [String]] = [
        "Q": ["1"],
        "W": ["2"],
        "E": ["3", "è", "é", "ê", "ë", "ē", "ė", "ę"],
        "R": ["4"],
        "T": ["5"],
        "Y": ["6", "ÿ"],
        "U": ["7", "ù", "ú", "û", "ü", "ū"],
        "I": ["8", "ì", "í", "î", "ï", "ī", "į"],
        "O": ["9", "ò", "ó", "ô", "ö", "œ", "ø", "õ", "ō"],
        "P": ["0"],
        "A": ["à", "á", "â", "ä", "æ", "ã", "å", "ā"],
        "C": ["ç", "ć", "č"],
        "N": ["ñ", "ń"],
        "S": ["ß", "ś", "š"],
        "Z": ["ž", "ź", "ż"],
        "-": ["–", "—", "_", "•"],
        "$": ["€", "£", "¥", "¢", "₹"],
        "?": ["¿"],
        "!": ["¡"],
        ".": ["…", ",", "@", "/", ".com"],
        "+": ["±", "×", "÷"],
        "=": ["≠", "≈"],
        "\u{201D}": ["\"", "«", "»"],
        "\u{2018}": ["'", "‚"],
        "\u{2019}": ["'", "′"],
        "/": ["\\", ":"],
    ]

    static let keyDefs: [KeyDef] = [
        // Row 1
        KeyDef(id: "r1_0", row: 0, col: 0, x: 88, y: 365, w: 116, h: 116,
               bars: [.left0], stem: StemDef(x: 88, len: 112, knuckle: KnuckleDef(x: 74, y: 474, w: 21))),
        KeyDef(id: "r1_1", row: 0, col: 1, x: 215, y: 365, w: 116, h: 116,
               bars: [.left1, .slot(0)], stem: StemDef(x: 225, len: 142, knuckle: KnuckleDef(x: 214, y: 542, w: 22))),
        KeyDef(id: "r1_2", row: 0, col: 2, x: 342, y: 365, w: 116, h: 116,
               bars: [.slot(1), .slot(2)], stem: StemDef(x: 342, len: 250)),
        KeyDef(id: "r1_3", row: 0, col: 3, x: 469, y: 365, w: 116, h: 116,
               bars: [.slot(4)], stem: StemDef(x: 469, len: 355)),
        KeyDef(id: "r1_4", row: 0, col: 4, x: 596, y: 365, w: 116, h: 116,
               bars: [.slot(7)], stem: StemDef(x: 596, len: 355)),
        KeyDef(id: "r1_5", row: 0, col: 5, x: 724, y: 365, w: 116, h: 116,
               bars: [.slot(9), .slot(10)], stem: StemDef(x: 724, len: 355)),
        KeyDef(id: "r1_6", row: 0, col: 6, x: 851, y: 365, w: 116, h: 116,
               bars: [.slot(12)], stem: StemDef(x: 851, len: 355)),
        KeyDef(id: "r1_7", row: 0, col: 7, x: 978, y: 365, w: 116, h: 116,
               bars: [.slot(14), .slot(15)], stem: StemDef(x: 978, len: 250)),
        KeyDef(id: "r1_8", row: 0, col: 8, x: 1106, y: 365, w: 116, h: 116,
               bars: [.slot(16), .right1], stem: StemDef(x: 1095, len: 142, knuckle: KnuckleDef(x: 1084, y: 542, w: 22))),
        KeyDef(id: "r1_9", row: 0, col: 9, x: 1233, y: 365, w: 116, h: 116,
               bars: [.right0], stem: StemDef(x: 1233, len: 112, knuckle: KnuckleDef(x: 1222, y: 474, w: 21))),

        // Row 2
        KeyDef(id: "r2_0", row: 1, col: 0, x: 152, y: 500, w: 116, h: 116, bars: [.left0, .left1], stem: StemDef(x: 152, len: 88)),
        KeyDef(id: "r2_1", row: 1, col: 1, x: 279, y: 500, w: 116, h: 116, bars: [.slot(0)], stem: StemDef(x: 279, len: 94)),
        KeyDef(id: "r2_2", row: 1, col: 2, x: 406, y: 500, w: 116, h: 116, bars: [.slot(3)], stem: StemDef(x: 406, len: 94)),
        KeyDef(id: "r2_3", row: 1, col: 3, x: 534, y: 500, w: 116, h: 116, bars: [.slot(5)], stem: StemDef(x: 534, len: 94)),
        KeyDef(id: "r2_4", row: 1, col: 4, x: 661, y: 500, w: 116, h: 116, bars: [.slot(8)], stem: StemDef(x: 661, len: 94)),
        KeyDef(id: "r2_5", row: 1, col: 5, x: 788, y: 500, w: 116, h: 116, bars: [.slot(11)], stem: StemDef(x: 788, len: 94)),
        KeyDef(id: "r2_6", row: 1, col: 6, x: 916, y: 500, w: 116, h: 116, bars: [.slot(13)], stem: StemDef(x: 916, len: 94)),
        KeyDef(id: "r2_7", row: 1, col: 7, x: 1042, y: 500, w: 116, h: 116, bars: [.slot(16)], stem: StemDef(x: 1042, len: 94)),
        KeyDef(id: "r2_8", row: 1, col: 8, x: 1168, y: 500, w: 116, h: 116, bars: [.right1, .right0], stem: StemDef(x: 1168, len: 88)),

        // Row 3
        KeyDef(id: "shift", row: 2, col: -1, x: 102, y: 645, w: 176, h: 116, bars: [.left0], special: .shift, pill: true, stem: StemDef(x: 146, len: 84)),
        KeyDef(id: "r3_0", row: 2, col: 0, x: 278, y: 645, w: 116, h: 116, bars: [.slot(0), .slot(1)], stem: StemDef(x: 278, len: 84)),
        KeyDef(id: "r3_1", row: 2, col: 1, x: 405, y: 645, w: 116, h: 116, bars: [.slot(2), .slot(3)], stem: StemDef(x: 405, len: 84)),
        KeyDef(id: "r3_2", row: 2, col: 2, x: 533, y: 645, w: 116, h: 116, bars: [.slot(5), .slot(6)], stem: StemDef(x: 533, len: 84)),
        KeyDef(id: "r3_3", row: 2, col: 3, x: 660, y: 645, w: 116, h: 116, bars: [.slot(8)], stem: StemDef(x: 660, len: 84)),
        KeyDef(id: "r3_4", row: 2, col: 4, x: 787, y: 645, w: 116, h: 116, bars: [.slot(10), .slot(11)], stem: StemDef(x: 787, len: 84)),
        KeyDef(id: "r3_5", row: 2, col: 5, x: 913, y: 645, w: 116, h: 116, bars: [.slot(13), .slot(14)], stem: StemDef(x: 913, len: 84)),
        KeyDef(id: "r3_6", row: 2, col: 6, x: 1040, y: 645, w: 116, h: 116, bars: [.slot(15), .slot(16)], stem: StemDef(x: 1040, len: 84)),
        KeyDef(id: "backspace", row: 2, col: 7, x: 1212, y: 645, w: 176, h: 116, bars: [.right0], special: .backspace, isRed: true, pill: true, stem: StemDef(x: 1170, len: 84)),

        // Row 4
        KeyDef(id: "mode", row: 3, col: 0, x: 102, y: 804, w: 178, h: 114, bars: [.left0], special: .mode, pill: true),
        KeyDef(id: "emoji", row: 3, col: 1, x: 277, y: 804, w: 116, h: 114, bars: [.left1], special: .emoji),
        KeyDef(id: "space", row: 3, col: 2, x: 656, y: 804, w: 616, h: 114, bars: [.space], special: .space, pill: true, heavy: true),
        KeyDef(id: "return", row: 3, col: 3, x: 1136, y: 804, w: 298, h: 114, bars: [.right1, .right0], special: .returnKey, pill: true, heavy: true),
    ]

    static let emojis: [String] = [
        "😀", "😃", "😄", "😁", "😆", "😅", "🤣", "😂",
        "🙂", "🙃", "😉", "😊", "😇", "🥰", "😍", "🤩",
        "😘", "😗", "😋", "😛", "😜", "🤪", "🤨", "🧐",
        "🤓", "😎", "🥳", "😏", "😒", "😞", "😔", "😟",
        "😕", "🙁", "😣", "😖", "😫", "😩", "🥺", "😢",
        "😭", "😤", "😠", "😡", "🤯", "😳", "🥵", "🥶",
        "😱", "😨", "🤔", "🤫", "🤭", "🫡", "🤗", "😴",
        "👍", "👎", "👌", "✌️", "🤞", "🤟", "🤘", "👏",
        "🙌", "🙏", "🤝", "💪", "❤️", "🧡", "💛", "💚",
        "💙", "💜", "🖤", "🤍", "🔥", "✨", "⭐", "🎉",
        "💯", "✅", "⚡", "🚀", "☕", "🍕", "🎵", "📸",
        "⌨️", "💻", "📱", "🛠️", "⚙️", "📎", "📝", "💡",
    ]

    static func rawLabel(for def: KeyDef, layer: KeyboardLayer) -> String? {
        guard let config = layers[layer] else { return nil }
        switch def.row {
        case 0 where def.col >= 0 && def.col < config.r1.count:
            return config.r1[def.col]
        case 1 where def.col >= 0 && def.col < config.r2.count:
            return config.r2[def.col]
        case 2 where def.col >= 0 && def.col < config.r3.count:
            return config.r3[def.col]
        default:
            return nil
        }
    }

    static func displayLabel(for def: KeyDef, layer: KeyboardLayer, shifted: Bool, capsLock: Bool) -> String {
        guard let config = layers[layer] else { return "" }
        switch def.special {
        case .shift:
            return config.shiftText ?? ""
        case .mode:
            return config.modeLabel
        case .backspace, .emoji, .space, .returnKey:
            return ""
        case .none:
            guard let raw = rawLabel(for: def, layer: layer) else { return "" }
            if layer == .abc {
                return (shifted || capsLock) ? raw.uppercased() : raw.lowercased()
            }
            return raw
        }
    }
}
