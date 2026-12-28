import Foundation
import Carbon

/// キーボード本体（またはKarabiner）側で設定している英字配列。
/// 薙刀式は物理位置で定義されているので、受け取ったキーコードをQWERTYの物理位置へ戻してから変換する。
enum KeyboardLayout: String, CaseIterable {
    case qwerty
    case colemakDH

    private static let userDefaultsKey = "KeyboardLayout"

    static var saved: KeyboardLayout {
        get {
            let raw = UserDefaults.standard.string(forKey: userDefaultsKey) ?? ""
            return KeyboardLayout(rawValue: raw) ?? .qwerty
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: userDefaultsKey)
        }
    }

    var displayName: String {
        switch self {
        case .qwerty: return "QWERTY"
        case .colemakDH: return "Colemak DH"
        }
    }

    // Colemak DH（Matrix）で各文字が打たれる物理位置。
    // 上段 Q W F P B | J L U Y ;
    // 中段 A R S T G | M N E I O
    // 下段 Z X C D V | K H , . /
    private static let colemakDHToQwerty: [Int: Int] = [
        kVK_ANSI_F: kVK_ANSI_E, kVK_ANSI_P: kVK_ANSI_R, kVK_ANSI_B: kVK_ANSI_T,
        kVK_ANSI_J: kVK_ANSI_Y, kVK_ANSI_L: kVK_ANSI_U, kVK_ANSI_U: kVK_ANSI_I,
        kVK_ANSI_Y: kVK_ANSI_O, kVK_ANSI_Semicolon: kVK_ANSI_P,
        kVK_ANSI_R: kVK_ANSI_S, kVK_ANSI_S: kVK_ANSI_D, kVK_ANSI_T: kVK_ANSI_F,
        kVK_ANSI_M: kVK_ANSI_H, kVK_ANSI_N: kVK_ANSI_J, kVK_ANSI_E: kVK_ANSI_K,
        kVK_ANSI_I: kVK_ANSI_L, kVK_ANSI_O: kVK_ANSI_Semicolon,
        kVK_ANSI_D: kVK_ANSI_V, kVK_ANSI_V: kVK_ANSI_B,
        kVK_ANSI_K: kVK_ANSI_N, kVK_ANSI_H: kVK_ANSI_M,
    ]

    /// 受け取ったキーコードを、そのキーがあるQWERTYの物理位置のキーコードへ変換する
    func toPhysical(_ keyCode: Int) -> Int {
        switch self {
        case .qwerty: return keyCode
        case .colemakDH: return KeyboardLayout.colemakDHToQwerty[keyCode] ?? keyCode
        }
    }
}
