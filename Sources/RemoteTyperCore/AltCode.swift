import Foundation

/// Windows 代码页。Alt 加小键盘输入的编码按 home 系统的代码页解释。
public enum CodePage: Int, Sendable, CaseIterable {
    case simplifiedChinese = 936
    case traditionalChinese = 950
}

/// Windows 的 Alt 加小键盘输入：按住 Alt，在小键盘上输入字符编码的十进制值。
public enum AltCode {
    /// 字符在代码页中的十进制编码；代码页里没有这个字符时返回 nil。
    public static func value(for character: Character, codePage: CodePage) -> Int? {
        let cfEncoding: CFStringEncodings =
            switch codePage {
            case .simplifiedChinese: .dosChineseSimplif
            case .traditionalChinese: .dosChineseTrad
            }
        let encoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(cfEncoding.rawValue)))
        guard let data = String(character).data(using: encoding, allowLossyConversion: false),
            (1...2).contains(data.count)
        else {
            return nil
        }
        let bytes = [UInt8](data)
        return bytes.count == 1 ? Int(bytes[0]) : Int(bytes[0]) << 8 | Int(bytes[1])
    }
}
