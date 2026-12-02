import Darwin
import Foundation
import RemoteTyperCore
import Security

/// 更新包的解压、校验和替换。解压与校验在后台线程做，最后一步交换前不改动正在运行的 App。
/// 暂存目录必须与 App 在同一个卷上，才能一次交换。
nonisolated enum UpdatePackage {
    static let bundleID = "dev.zjf.RemoteTyper"
    static let executableName = "RemoteTyper"

    /// 校验签名、解压并检查新 App，返回解压出的 RemoteTyper.app。
    static func prepare(
        _ zip: URL, signature: Data, into staging: URL, expected: AppVersion, current: AppVersion
    ) throws -> URL {
        let size = try zip.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max
        guard size <= UpdateArchive.maxPackageSize else { throw UpdateError.invalidPackage }
        let bytes = try Data(contentsOf: zip, options: .mappedIfSafe)
        try UpdateArchive.verify(bytes, signature: signature, publicKey: UpdateTrust.publicKey)
        let app = try unpack(zip, into: staging)
        try verify(app, expected: expected, current: current)
        return app
    }

    /// App 能被原地替换：是真实的 .app 目录、可写，不在系统为隔离下载而临时挪去的位置。
    static func checkLocation(_ app: URL) throws {
        let values = try app.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard app.pathExtension == "app", values.isDirectory == true, values.isSymbolicLink != true,
            !app.path.contains("/AppTranslocation/"),
            FileManager.default.isWritableFile(atPath: app.path),
            FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path)
        else {
            throw UpdateError.location
        }
    }

    /// 用系统的 tar（libarchive）解压。只接受 RemoteTyper.app 下的普通文件和目录，
    /// 不接受链接；不要加 -P。
    private static func unpack(_ zip: URL, into staging: URL) throws -> URL {
        let names = try run("/usr/bin/tar", ["-tf", zip.path]).split(separator: "\n")
        guard !names.isEmpty, names.count <= 10_000, names.allSatisfy({ UpdateArchive.isSafePath(String($0)) }) else {
            throw UpdateError.invalidPackage
        }
        let entries = try run("/usr/bin/tar", ["-tvf", zip.path]).split(separator: "\n")
        var expanded: UInt64 = 0
        for entry in entries {
            let fields = entry.split(whereSeparator: \.isWhitespace)
            guard entry.first == "-" || entry.first == "d", fields.count >= 9, let size = UInt64(fields[4]) else {
                throw UpdateError.invalidPackage
            }
            expanded += size
        }
        guard entries.count == names.count, expanded <= 512 * 1024 * 1024 else { throw UpdateError.invalidPackage }
        let output = staging.appendingPathComponent("unpacked", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
        _ = try run("/usr/bin/tar", ["-xf", zip.path, "--no-same-owner", "-C", output.path])
        guard let files = FileManager.default.enumerator(at: output, includingPropertiesForKeys: [.isSymbolicLinkKey])
        else {
            throw UpdateError.invalidPackage
        }
        for case let file as URL in files
        where try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true {
            throw UpdateError.invalidPackage
        }
        return output.appendingPathComponent(UpdateArchive.appName, isDirectory: true)
    }

    /// 代码签名完整、标识与版本对得上、公钥没换、支持本机的系统和架构。
    private static func verify(_ app: URL, expected: AppVersion, current: AppVersion) throws {
        try checkCodeSignature(app)
        let data = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        guard info?["CFBundleIdentifier"] as? String == bundleID,
            info?["CFBundleExecutable"] as? String == executableName,
            info?["CFBundlePackageType"] as? String == "APPL",
            info?[UpdateTrust.infoKey] as? String == UpdateTrust.publicKey,
            let text = info?["CFBundleShortVersionString"] as? String, let version = AppVersion(text),
            version == expected, version > current
        else {
            throw UpdateError.invalidPackage
        }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        guard let minimumText = info?["LSMinimumSystemVersion"] as? String, let minimum = AppVersion(minimumText),
            let host = AppVersion("\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"), minimum <= host
        else {
            throw UpdateError.incompatible
        }
        let executable = app.appendingPathComponent("Contents/MacOS/\(executableName)")
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { throw UpdateError.invalidPackage }
        #if arch(arm64)
            let architecture = "arm64"
        #else
            let architecture = "x86_64"
        #endif
        do {
            _ = try run("/usr/bin/lipo", ["-verify_arch", architecture, executable.path])
        } catch {
            throw UpdateError.incompatible
        }
    }

    /// 新版必须用同一张发布证书签名，否则装上后 macOS 不认授权。来源已由上面的 Ed25519 签名确认，
    /// 这里不要求 Apple 证书。
    private static func checkCodeSignature(_ app: URL) throws {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
            SecRequirementCreateWithString(UpdateTrust.signingRequirement as CFString, [], &requirement)
                == errSecSuccess
        else {
            throw UpdateError.untrusted
        }
        let flags = SecCSFlags(
            rawValue: SecCSFlags.RawValue(kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode))
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw UpdateError.untrusted
        }
    }

    /// 一次交换新旧 App 目录。交换后 `afterSwap` 失败时换回旧版。
    /// 最后一次检查与交换之间不能有 await 或界面操作。
    @MainActor
    static func exchange(
        _ app: URL, with candidate: URL, permitted: () -> Bool, afterSwap: () throws -> Void
    ) throws {
        try Task.checkCancellation()
        guard permitted() else { throw UpdateError.busy }
        guard renamex_np(candidate.path, app.path, UInt32(RENAME_SWAP)) == 0 else { throw UpdateError.location }
        do {
            try afterSwap()
        } catch {
            guard renamex_np(candidate.path, app.path, UInt32(RENAME_SWAP)) == 0 else { throw UpdateError.rollback }
            throw UpdateError.restart
        }
    }

    private static func run(_ executable: String, _ arguments: [String]) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else {
            throw UpdateError.invalidPackage
        }
        return text
    }
}
