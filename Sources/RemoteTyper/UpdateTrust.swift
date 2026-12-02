/// 发布者的 Ed25519 公钥，用来校验下载的更新包。编进程序里，更新包不能自带公钥替换它。
/// scripts/build-app.sh 从这里读出公钥写入 Info.plist，签名工具据此确认私钥配对。
/// 换公钥后，已安装的旧版本无法再自动更新，只能手动安装一次新版本。
nonisolated enum UpdateTrust {
    static let publicKey = "WReASDTF/iyPzQGKShyKyTkxYgJAmnmMLUREOVWg+wU="
    static let infoKey = "RemoteTyperUpdatePublicKey"
    /// 发布版本的代码签名要求：固定的 Bundle ID 和自建的发布证书「iwaller Code Signing」。
    /// macOS 按这个要求记辅助功能、屏幕录制授权，每个版本都满足它，更新后授权才不丢。
    /// scripts/package-release.sh 打包前也用它检查。换证书会让所有用户重新授权，不要换。
    static let signingRequirement =
        #"identifier "dev.zjf.RemoteTyper" and certificate leaf = H"4fb8f33606f93425db41cd3474e816a79b99609a""#
}
