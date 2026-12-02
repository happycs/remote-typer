// 检查界面文字：代码中每个 String(localized:) 的键都在各语言的 Localizable.strings 中，
// 各语言文件的键一致、没有多余的键，译文的格式符（%lld、%@）与键一致。
// 用法：swift Tools/check-strings/check-strings.swift，在项目根目录执行。有问题时退出码为 1。
import Foundation

let sourceDirectory = "Sources/RemoteTyper"
let languages = ["en", "zh-Hans"]
/// 插值和格式符统一替换成这个记号后再比较。代码中看不出插值的类型，不区分 %lld 和 %@。
let placeholder = "\u{FFFC}"

var problems: [String] = []

// MARK: - 从代码中取键

/// 从 `String(localized:` 之后的位置读出字符串字面量，插值替换为记号。
func literal(in text: [Character], from start: Int) -> String? {
    var index = start
    while index < text.count, text[index].isWhitespace { index += 1 }
    let isMultiline = text[index...].starts(with: Array("\"\"\""))
    guard isMultiline || text[index] == "\"" else { return nil }
    index += isMultiline ? 3 : 1
    var result = ""
    while index < text.count {
        let character = text[index]
        if isMultiline ? text[index...].starts(with: Array("\"\"\"")) : character == "\"" {
            return isMultiline ? dedent(result) : result
        }
        guard character == "\\" else {
            result.append(character)
            index += 1
            continue
        }
        let next = text[index + 1]
        switch next {
        case "(":
            // 插值：跳到配对的右括号
            var depth = 1
            index += 2
            while depth > 0 {
                if text[index] == "(" { depth += 1 }
                if text[index] == ")" { depth -= 1 }
                index += 1
            }
            result += placeholder
            continue
        case "n": result.append("\n")
        case "t": result.append("\t")
        default: result.append(next)
        }
        index += 2
    }
    return nil
}

/// 多行字符串：去掉开头的换行和与结束符相同的缩进。
func dedent(_ raw: String) -> String {
    var lines = raw.components(separatedBy: "\n")
    if lines.first?.isEmpty == true { lines.removeFirst() }
    let indent = lines.last.map { $0.prefix { $0 == " " }.count } ?? 0
    if lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
    return lines.map { String($0.dropFirst(min(indent, $0.prefix { $0 == " " }.count))) }.joined(separator: "\n")
}

var usedKeys: [String: String] = [:]  // 记号化的键 → 出处
let files = (try? FileManager.default.contentsOfDirectory(atPath: sourceDirectory)) ?? []
for file in files.sorted() where file.hasSuffix(".swift") {
    let path = "\(sourceDirectory)/\(file)"
    guard let content = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
    let text = Array(content)
    // swift-format 可能在括号后换行，「String(」与「localized:」之间允许空白
    let opening = Array("String(")
    let label = Array("localized:")
    var index = 0
    while index < text.count - opening.count {
        guard text[index..<index + opening.count].elementsEqual(opening) else {
            index += 1
            continue
        }
        var labelStart = index + opening.count
        while labelStart < text.count, text[labelStart].isWhitespace { labelStart += 1 }
        guard text[labelStart...].starts(with: label) else {
            index += 1
            continue
        }
        let line = text[..<index].filter { $0 == "\n" }.count + 1
        if let key = literal(in: text, from: labelStart + label.count) {
            usedKeys[key] = usedKeys[key] ?? "\(path):\(line)"
        } else {
            problems.append("\(path):\(line): String(localized:) 的参数不是字符串字面量，无法检查")
        }
        index = labelStart + label.count
    }
}

// MARK: - 比对各语言文件

func normalized(_ key: String) -> String {
    key.replacingOccurrences(of: "%lld", with: placeholder).replacingOccurrences(of: "%@", with: placeholder)
}

func specifiers(_ text: String) -> [String] {
    let regex = #/%(lld|@)/#
    return text.matches(of: regex).map { String($0.output.0) }
}

var keysByLanguage: [String: Set<String>] = [:]
for language in languages {
    let path = "Resources/\(language).lproj/Localizable.strings"
    guard
        let data = FileManager.default.contents(atPath: path),
        let table = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String]
    else {
        problems.append("\(path): 无法读取")
        continue
    }
    keysByLanguage[language] = Set(table.keys)
    let normalizedKeys = Set(table.keys.map(normalized))
    for (key, location) in usedKeys.sorted(by: { $0.value < $1.value }) where !normalizedKeys.contains(key) {
        problems.append("\(location): \(language) 缺少键 \"\(key.replacingOccurrences(of: placeholder, with: "…"))\"")
    }
    for (key, value) in table.sorted(by: { $0.key < $1.key }) {
        if usedKeys[normalized(key)] == nil {
            problems.append("\(path): 代码中没有使用的键 \"\(key)\"")
        }
        if specifiers(key).sorted() != specifiers(value).sorted() {
            problems.append("\(path): 译文的格式符与键不一致 \"\(key)\"")
        }
    }
}

if let reference = keysByLanguage[languages[0]] {
    for language in languages.dropFirst() {
        guard let keys = keysByLanguage[language] else { continue }
        for key in reference.subtracting(keys).sorted() { problems.append("\(language) 比 en 少了键 \"\(key)\"") }
        for key in keys.subtracting(reference).sorted() { problems.append("\(language) 比 en 多了键 \"\(key)\"") }
    }
}

if problems.isEmpty {
    print("界面文字检查通过：代码中 \(usedKeys.count) 个键，\(languages.joined(separator: "、")) 均已翻译")
} else {
    problems.forEach { print($0) }
    exit(1)
}
