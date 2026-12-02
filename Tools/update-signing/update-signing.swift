// 更新包签名工具：生成 Ed25519 密钥对，给发布用的 RemoteTyper.zip 签名。
// 用法见 scripts/update-signing.sh。私钥内容不会输出到终端。
import CryptoKit
import Darwin
import Foundation

enum SigningError: Error { case usage, invalidKey, existingFile, invalidPackage, keyMismatch }

/// App 的 Info.plist 中记录发布者公钥的键，由 scripts/build-app.sh 写入。
let publicKeyInfoKey = "RemoteTyperUpdatePublicKey"
let bundleID = "dev.zjf.RemoteTyper"

func readPrivateKey(_ path: String) throws -> Curve25519.Signing.PrivateKey {
    let text = try String(contentsOfFile: path, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    guard let data = Data(base64Encoded: text), data.count == 32 else { throw SigningError.invalidKey }
    return try Curve25519.Signing.PrivateKey(rawRepresentation: data)
}

/// 只新建，不覆盖已有文件，避免误换密钥。
func createExclusive(_ text: String, at path: String, mode: mode_t) throws {
    let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode)
    guard descriptor >= 0 else { throw SigningError.existingFile }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    do {
        try handle.write(contentsOf: Data(text.utf8))
        try handle.synchronize()
        try handle.close()
    } catch {
        unlink(path)
        throw error
    }
}

func generate(privatePath: String) throws {
    let directory = URL(fileURLWithPath: privatePath).deletingLastPathComponent()
    try FileManager.default.createDirectory(
        at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let key = Curve25519.Signing.PrivateKey()
    try createExclusive(key.rawRepresentation.base64EncodedString() + "\n", at: privatePath, mode: 0o600)
    print("私钥已写入 \(privatePath)，请另行备份，丢失后已安装的 App 无法再自动更新。")
    print("公钥（写入 Sources/RemoteTyper/UpdateTrust.swift）：")
    print(key.publicKey.rawRepresentation.base64EncodedString())
}

func sign(privatePath: String, zipPath: String) throws {
    let key = try readPrivateKey(privatePath)
    let process = Process()
    let output = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
    process.arguments = ["-xOf", zipPath, "RemoteTyper.app/Contents/Info.plist"]
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    let plist = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0,
        let info = try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any],
        info["CFBundleIdentifier"] as? String == bundleID
    else { throw SigningError.invalidPackage }
    // 包内公钥必须与私钥配对，否则装上这个版本后再也收不到更新
    guard info[publicKeyInfoKey] as? String == key.publicKey.rawRepresentation.base64EncodedString() else {
        throw SigningError.keyMismatch
    }
    let bytes = try Data(contentsOf: URL(fileURLWithPath: zipPath), options: .mappedIfSafe)
    guard bytes.count > 0, bytes.count <= 64 * 1024 * 1024 else { throw SigningError.invalidPackage }
    let signature = try key.signature(for: bytes)
    guard key.publicKey.isValidSignature(signature, for: bytes) else { throw SigningError.invalidPackage }
    try Data((signature.base64EncodedString() + "\n").utf8).write(
        to: URL(fileURLWithPath: zipPath + ".sig"), options: .atomic)
    print("已签名：\(zipPath).sig")
}

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    switch (arguments.first, arguments.count) {
    case ("generate", 2): try generate(privatePath: arguments[1])
    case ("sign", 3): try sign(privatePath: arguments[1], zipPath: arguments[2])
    default: throw SigningError.usage
    }
} catch {
    // 不在提示中带出私钥内容
    let message =
        switch error {
        case SigningError.existingFile: "文件已存在或无法创建，没有覆盖已有密钥。"
        case SigningError.keyMismatch: "私钥与包内记录的公钥不配对。"
        case SigningError.invalidKey: "私钥文件格式不对。"
        case SigningError.invalidPackage: "不是有效的 RemoteTyper 发布包。"
        default: "用法：update-signing.sh generate 私钥路径 | sign 私钥路径 RemoteTyper.zip"
        }
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}
