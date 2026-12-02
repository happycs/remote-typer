/// 发布者的 Ed25519 公钥，用来校验下载的更新包。编进程序里，更新包不能自带公钥替换它。
/// scripts/build-app.sh 从这里读出公钥写入 Info.plist，签名工具据此确认私钥配对。
/// 换公钥后，已安装的旧版本无法再自动更新，只能手动安装一次新版本。
nonisolated enum UpdateTrust {
    static let publicKey = "WReASDTF/iyPzQGKShyKyTkxYgJAmnmMLUREOVWg+wU="
    static let infoKey = "RemoteTyperUpdatePublicKey"
}
