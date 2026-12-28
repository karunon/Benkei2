import Foundation

/// 記号をどの配列（JIS / US）のキーボードで打ったものとして扱うか。
/// macOS はキーコードを、イベントに付いたキーボード種別に従って文字にする。
/// Karabiner-Elements などを経由すると、どのキーボードで打っても仮想キーボードの種別になるため、
/// 自動で合わないときは手動で指定する。
enum KeyboardType: String, CaseIterable {
    case auto
    case jis
    case us

    private static let userDefaultsKey = "KeyboardType"

    // KBGetLayoutType で JIS / ANSI と判定されるキーボード種別
    private static let jisKeyboardType: Int64 = 42
    private static let ansiKeyboardType: Int64 = 40

    static var saved: KeyboardType {
        get {
            let raw = UserDefaults.standard.string(forKey: userDefaultsKey) ?? ""
            return KeyboardType(rawValue: raw) ?? .auto
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: userDefaultsKey)
        }
    }

    var displayName: String {
        switch self {
        case .auto: return "自動（打ったキーボードに合わせる）"
        case .jis: return "JIS"
        case .us: return "US"
        }
    }

    /// 受け取った入力のキーボード種別を書き換えるか
    var overridesSource: Bool {
        return self != .auto
    }

    /// 受け取った入力のキーボード種別から、イベントに付けるキーボード種別を決める
    func resolve(source: Int64) -> Int64 {
        switch self {
        case .auto: return source
        case .jis: return KeyboardType.jisKeyboardType
        case .us: return KeyboardType.ansiKeyboardType
        }
    }
}
