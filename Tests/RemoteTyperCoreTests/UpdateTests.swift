import CryptoKit
import Foundation
import Testing

@testable import RemoteTyperCore

@Suite("检查更新")
struct UpdateTests {
    private static let api = "https://api.github.com/repos/iwaller/remote-typer/releases/latest"
    private static let page = "https://github.com/iwaller/remote-typer/releases"

    private func makeSource() throws -> UpdateSource {
        try UpdateSource(api: #require(URL(string: Self.api)), page: #require(URL(string: Self.page)))
    }

    private func url(_ text: String) throws -> URL {
        try #require(URL(string: text))
    }

    @Test("版本号按数字逐段比较，去掉前缀 v")
    func versions() throws {
        #expect(try #require(AppVersion("v0.10.0")) > #require(AppVersion("0.9.9")))
        #expect(AppVersion("1.2") == AppVersion("1.2.0"))
        #expect(AppVersion("V1.0")?.description == "1.0")
        for text in ["", "v", "0.2.0-beta", "1..2", "1.a", " "] {
            #expect(AppVersion(text) == nil, "\(text)")
        }
    }

    @Test("只认配置仓库的发布信息、发布页和附件")
    func sources() throws {
        let source = try makeSource()
        #expect(source.accepts(try url(Self.api)))
        #expect(source.acceptsReleasePage(try url(Self.page + "/tag/v0.2.0")))
        #expect(source.acceptsAsset(try url(Self.page + "/download/v0.2.0/RemoteTyper.zip")))
        #expect(source.acceptsDownload(try url("https://release-assets.githubusercontent.com/x")))
        #expect(!source.acceptsAsset(try url("https://github.com/other/remote-typer/releases/download/v1/a.zip")))
        #expect(!source.acceptsAsset(try url("http://github.com/iwaller/remote-typer/releases/download/v1/a")))
        #expect(!source.acceptsAsset(try url("https://github.com:8443/iwaller/remote-typer/releases/download/v1/a")))
        #expect(!source.acceptsDownload(try url("https://evil.example/RemoteTyper.zip")))
        #expect(!source.accepts(try url("https://user@github.com/iwaller/remote-typer/releases")))
        #expect(throws: UpdateError.self) {
            try UpdateSource(api: url("https://example.com/releases/latest"), page: url(Self.page))
        }
    }

    private func release(tag: String = "v0.2.0", draft: Bool = false, assets: [String]) -> Data {
        let list = assets.map {
            #"{"name":"\#($0)","browser_download_url":"\#(Self.page)/download/\#(tag)/\#($0)","size":10}"#
        }
        return Data(
            #"""
            {"tag_name":"\#(tag)","html_url":"\#(Self.page)/tag/\#(tag)","body":"改进\n修复","draft":\#(draft),
             "prerelease":false,"assets":[\#(list.joined(separator: ","))]}
            """#.utf8)
    }

    @Test("解析发布信息，找到更新包和签名")
    func parseRelease() throws {
        let source = try makeSource()
        let release = try UpdateRelease.parse(
            release(assets: ["RemoteTyper.zip", "RemoteTyper.zip.sig", "RemoteTyper-arm64.dmg"]), source: source)
        #expect(release.version == AppVersion("0.2.0"))
        #expect(release.packageSize == 10)
        #expect(release.summary == "改进\n修复")
        #expect(try release.packageURL(source: source).lastPathComponent == "RemoteTyper.zip")
        #expect(try release.signatureURL(source: source).lastPathComponent == "RemoteTyper.zip.sig")
    }

    @Test("拒绝草稿、非数字版本、缺少或重复的附件")
    func rejectRelease() throws {
        let source = try makeSource()
        #expect(throws: UpdateError.self) { try UpdateRelease.parse(release(draft: true, assets: []), source: source) }
        #expect(throws: UpdateError.self) {
            try UpdateRelease.parse(release(tag: "v0.2.0-beta", assets: []), source: source)
        }
        let missing = try UpdateRelease.parse(release(assets: ["RemoteTyper.zip"]), source: source)
        #expect(throws: UpdateError.invalidSignature) { try missing.signatureURL(source: source) }
        let twice = try UpdateRelease.parse(release(assets: ["RemoteTyper.zip", "RemoteTyper.zip"]), source: source)
        #expect(throws: UpdateError.invalidPackage) { try twice.packageURL(source: source) }
    }

    @Test("签名与内容、公钥都对得上才通过")
    func signature() throws {
        let key = Curve25519.Signing.PrivateKey()
        let publicKey = key.publicKey.rawRepresentation.base64EncodedString()
        let package = Data("package".utf8)
        let signature = Data((try key.signature(for: package).base64EncodedString() + "\n").utf8)
        try UpdateArchive.verify(package, signature: signature, publicKey: publicKey)
        #expect(throws: UpdateError.invalidSignature) {
            try UpdateArchive.verify(Data("tampered".utf8), signature: signature, publicKey: publicKey)
        }
        let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        #expect(throws: UpdateError.invalidSignature) {
            try UpdateArchive.verify(package, signature: signature, publicKey: other)
        }
        #expect(throws: UpdateError.invalidSignature) {
            try UpdateArchive.verify(package, signature: Data("bm90IGEgc2lnbmF0dXJl".utf8), publicKey: publicKey)
        }
    }

    @Test("包内只允许 RemoteTyper.app 下的路径")
    func archivePaths() {
        #expect(UpdateArchive.isSafePath("RemoteTyper.app/"))
        #expect(UpdateArchive.isSafePath("RemoteTyper.app/Contents/MacOS/RemoteTyper"))
        for name in [
            "Other.app/x", "/RemoteTyper.app/x", "RemoteTyper.app/../x", "RemoteTyper.app/./x",
            "RemoteTyper.app/a\\b", "RemoteTyper.app/a\nb",
        ] {
            #expect(!UpdateArchive.isSafePath(name), "\(name)")
        }
    }
}
