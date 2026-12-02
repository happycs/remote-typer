/// 美式键盘布局下，字符对应的 macOS 虚拟键码。
public enum KeyMap {
    /// 一次按键：键码，以及是否要同时按住 Shift。
    public struct Key: Equatable, Sendable {
        public let code: UInt16
        public let shift: Bool

        public init(code: UInt16, shift: Bool) {
            self.code = code
            self.shift = shift
        }
    }

    public static let returnKey: UInt16 = 36
    public static let tab: UInt16 = 48
    public static let space: UInt16 = 49
    public static let escape: UInt16 = 53
    public static let shift: UInt16 = 56
    public static let option: UInt16 = 58
    public static let control: UInt16 = 59
    /// 小键盘 0～9。
    public static let keypadDigits: [UInt16] = [82, 83, 84, 85, 86, 87, 88, 89, 91, 92]

    /// 字符对应的按键；美式键盘上打不出的字符返回 nil。
    public static func key(for character: Character) -> Key? {
        table[character]
    }

    private static let table: [Character: Key] = {
        var table: [Character: Key] = [:]
        let plain: [(Character, UInt16)] = [
            ("a", 0), ("s", 1), ("d", 2), ("f", 3), ("h", 4), ("g", 5), ("z", 6), ("x", 7), ("c", 8), ("v", 9),
            ("b", 11), ("q", 12), ("w", 13), ("e", 14), ("r", 15), ("y", 16), ("t", 17), ("1", 18), ("2", 19),
            ("3", 20), ("4", 21), ("6", 22), ("5", 23), ("=", 24), ("9", 25), ("7", 26), ("-", 27), ("8", 28),
            ("0", 29), ("]", 30), ("o", 31), ("u", 32), ("[", 33), ("i", 34), ("p", 35), ("l", 37), ("j", 38),
            ("'", 39), ("k", 40), (";", 41), ("\\", 42), (",", 43), ("/", 44), ("n", 45), ("m", 46), (".", 47),
            ("`", 50),
        ]
        for (character, code) in plain { table[character] = Key(code: code, shift: false) }
        let lower = Array("`1234567890-=[]\\;',./")
        let upper = Array("~!@#$%^&*()_+{}|:\"<>?")
        for (l, u) in zip(lower, upper) {
            if let key = table[l] { table[u] = Key(code: key.code, shift: true) }
        }
        for character in "abcdefghijklmnopqrstuvwxyz" {
            if let key = table[character] {
                table[Character(character.uppercased())] = Key(code: key.code, shift: true)
            }
        }
        table[" "] = Key(code: space, shift: false)
        table["\t"] = Key(code: tab, shift: false)
        table["\n"] = Key(code: returnKey, shift: false)
        return table
    }()
}
