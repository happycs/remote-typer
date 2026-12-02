import CryptoKit
import Foundation

/// 检查更新时可能遇到的问题。界面文字由 App 按情况给出。
public enum UpdateError: Error, Sendable {
    case invalidRelease
    case noRelease
    case network
    case invalidPackage
    case invalidSignature
    case untrusted
    case incompatible
    case location
    case busy
    case restart
    case rollback
}

/// 发布版本号，用于检查更新时比较新旧。
///
/// 按数字逐段比较（0.10.0 比 0.9.0 新），段数不同时缺的段按 0 计（1.2 与 1.2.0 相同）。
/// 发布标签常带前缀 v（如 v0.2.0），解析时去掉。
public struct AppVersion: Comparable, Sendable, CustomStringConvertible {
    public let components: [Int]

    /// 不是纯数字加点的版本号时（如 `0.2.0-beta`、空串）返回 nil。
    ///
    /// - Parameter string: 版本号或发布标签，如 `0.2.0`、`v0.2.0`。
    public init?(_ string: String) {
        var text = Substring(string.trimmingCharacters(in: .whitespaces))
        if text.first == "v" || text.first == "V" { text = text.dropFirst() }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        var components: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(part) else {
                return nil
            }
            components.append(value)
        }
        guard !components.isEmpty else { return nil }
        self.components = components
    }

    public var description: String {
        components.map(String.init).joined(separator: ".")
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        for index in 0..<max(lhs.components.count, rhs.components.count) {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        return false
    }

    public static func == (lhs: AppVersion, rhs: AppVersion) -> Bool {
        !(lhs < rhs) && !(rhs < lhs)
    }
}

/// 允许访问的地址：只认配置的 GitHub 仓库的发布信息与附件，附件下载只能跳转到 GitHub 的附件存储。
public struct UpdateSource: Sendable {
    public let api: URL
    public let page: URL
    private let repository: String

    /// - Parameters:
    ///   - api: 形如 `https://api.github.com/repos/OWNER/REPO/releases/latest`。
    ///   - page: 形如 `https://github.com/OWNER/REPO/releases`。
    /// - Throws: 地址不是这两种形式时抛出 `UpdateError.invalidRelease`。
    public init(api: URL, page: URL) throws {
        let parts = page.path.split(separator: "/")
        guard Self.isHTTPS(api), Self.isHTTPS(page), api.host?.lowercased() == "api.github.com",
            page.host?.lowercased() == "github.com", parts.count == 3, parts[2] == "releases",
            api.path == "/repos/\(parts[0])/\(parts[1])/releases/latest"
        else {
            throw UpdateError.invalidRelease
        }
        self.api = api
        self.page = page
        repository = "\(parts[0])/\(parts[1])"
    }

    /// 发布信息请求及其跳转。
    public func accepts(_ url: URL) -> Bool {
        guard Self.isHTTPS(url) else { return false }
        if url.host?.lowercased() == "api.github.com" { return url.path == api.path }
        return acceptsReleasePage(url)
    }

    public func acceptsReleasePage(_ url: URL) -> Bool {
        let prefix = "/\(repository)/releases"
        return Self.isHTTPS(url) && url.host?.lowercased() == "github.com"
            && (url.path == prefix || url.path.hasPrefix(prefix + "/"))
    }

    /// 发布信息里列出的附件地址。
    public func acceptsAsset(_ url: URL) -> Bool {
        Self.isHTTPS(url) && url.host?.lowercased() == "github.com"
            && url.path.hasPrefix("/\(repository)/releases/download/")
    }

    /// 下载附件时经过的地址，含 GitHub 附件存储的跳转。
    public func acceptsDownload(_ url: URL) -> Bool {
        if acceptsAsset(url) { return true }
        let storage = ["release-assets.githubusercontent.com", "objects.githubusercontent.com"]
        return Self.isHTTPS(url) && storage.contains(url.host?.lowercased() ?? "")
    }

    private static func isHTTPS(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host != nil && (url.port ?? 443) == 443 && url.user == nil
            && url.password == nil && url.fragment == nil
    }
}

/// GitHub 最新发布的信息。
public struct UpdateRelease: Decodable, Sendable {
    public struct Asset: Decodable, Sendable {
        public let name: String
        public let browserDownloadUrl: String
        public let size: Int64?
    }

    /// 更新包和签名的附件名，发布时必须一致。
    public static let packageName = "RemoteTyper.zip"
    public static let signatureName = "RemoteTyper.zip.sig"

    public let tagName: String
    public let htmlUrl: String
    public let body: String?
    public let draft: Bool
    public let prerelease: Bool
    public let assets: [Asset]

    /// 草稿、预发布、版本号不是纯数字或发布页不属于本仓库时拒绝。
    public static func parse(_ data: Data, source: UpdateSource) throws -> UpdateRelease {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let release = try? decoder.decode(Self.self, from: data), !release.draft, !release.prerelease,
            release.version != nil, let page = URL(string: release.htmlUrl), source.acceptsReleasePage(page)
        else {
            throw UpdateError.invalidRelease
        }
        return release
    }

    public var version: AppVersion? { AppVersion(tagName) }

    /// 发布说明的前几行，显示在提示里。
    public var summary: String {
        String((body ?? "").prefix(1600)).split(whereSeparator: \.isNewline).prefix(6).joined(separator: "\n")
    }

    public func packageURL(source: UpdateSource) throws -> URL {
        try assetURL(named: Self.packageName, source: source)
    }

    public var packageSize: Int64? {
        guard let size = assets.first(where: { $0.name == Self.packageName })?.size, size > 0 else { return nil }
        return size
    }

    public func signatureURL(source: UpdateSource) throws -> URL {
        do {
            return try assetURL(named: Self.signatureName, source: source)
        } catch {
            throw UpdateError.invalidSignature
        }
    }

    private func assetURL(named name: String, source: UpdateSource) throws -> URL {
        let matches = assets.filter { $0.name == name }
        guard matches.count == 1, let url = URL(string: matches[0].browserDownloadUrl), source.acceptsAsset(url) else {
            throw UpdateError.invalidPackage
        }
        return url
    }
}

/// 更新包的签名与内容规则。签名用发布者的 Ed25519 密钥，与 Apple 的代码签名无关。
public enum UpdateArchive {
    public static let appName = "RemoteTyper.app"
    public static let maxPackageSize = 64 * 1024 * 1024
    public static let maxSignatureSize = 4096

    /// 校验整个 zip 的签名。签名文件是 64 字节签名的 Base64 文本。解压前必须先校验。
    public static func verify(_ package: Data, signature: Data, publicKey: String) throws {
        guard package.count > 0, package.count <= maxPackageSize, signature.count <= maxSignatureSize,
            let text = String(data: signature, encoding: .utf8),
            let signed = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
            signed.count == 64,
            let raw = Data(base64Encoded: publicKey), raw.count == 32,
            let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
            key.isValidSignature(signed, for: package)
        else {
            throw UpdateError.invalidSignature
        }
    }

    /// 包内只允许 RemoteTyper.app 下的路径，不允许 `..`、`.`、反斜杠和控制字符。
    public static func isSafePath(_ name: String) -> Bool {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)
        return parts.first == Substring(appName) && !parts.contains("..") && !parts.contains(".")
            && !name.contains("\\") && !name.contains(where: { $0.isNewline || ($0.asciiValue ?? 32) < 32 })
    }
}
