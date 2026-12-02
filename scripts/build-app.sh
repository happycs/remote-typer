#!/bin/zsh
# 构建 RemoteTyper.app 并签名。
# 用法：scripts/build-app.sh [debug|release]
# 签名身份默认取钥匙串中的「Apple Development」证书，可用 CODESIGN_IDENTITY 覆盖（- 为 ad-hoc）。
# 发布用 scripts/package-release.sh，它用发布证书签名。
# 使用稳定的签名证书，重新构建后辅助功能、屏幕录制授权不会失效。
# 输出目录默认 build，可用 APP_DIR 覆盖（发布时用 build/release，不替换日常用的 App）。
set -euo pipefail

cd "${0:A:h}/.."
config=${1:-release}
identity=${CODESIGN_IDENTITY:-"Apple Development"}

swift build -c "$config" --product RemoteTyper
bin_dir=$(swift build -c "$config" --show-bin-path)

app=${APP_DIR:-build}/RemoteTyper.app
# 正在运行的实例要先退出：文件被替换后，旧进程的代码签名校验不再通过，
# 系统不再认它的辅助功能授权，拖进权限列表也没有反应。构建完再重新打开
executable="$PWD/$app/Contents/MacOS/RemoteTyper"
was_running=false
if pgrep -f "^$executable" >/dev/null; then
    was_running=true
    pkill -f "^$executable"
    for _ in {1..50}; do pgrep -f "^$executable" >/dev/null || break; sleep 0.1; done
fi
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_dir/RemoteTyper" "$app/Contents/MacOS/RemoteTyper"
cp Resources/Info.plist "$app/Contents/Info.plist"
# 构建号（CFBundleVersion）取 git 提交数；不是 git 仓库时保持 Info.plist 中的值
if git rev-parse --git-dir >/dev/null 2>&1; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(git rev-list --count HEAD 2>/dev/null || echo 1)" \
        "$app/Contents/Info.plist"
fi
# 发布者公钥：签名工具据此确认私钥配对，更新时确认新版没有换公钥
update_key=$(sed -n 's/.*static let publicKey = "\(.*\)".*/\1/p' Sources/RemoteTyper/UpdateTrust.swift)
[[ -n $update_key ]] || { echo "读不到 UpdateTrust.publicKey" >&2; exit 1 }
/usr/libexec/PlistBuddy -c "Add :RemoteTyperUpdatePublicKey string $update_key" "$app/Contents/Info.plist"
# 界面文字的各语言翻译，系统按用户的语言设置选用
cp -R Resources/*.lproj "$app/Contents/Resources/"
# App 图标由 Tools/make-icon/make-icon.sh 生成
cp Resources/AppIcon.icns "$app/Contents/Resources/"

codesign --force --options runtime --timestamp=none --sign "$identity" "$app"
codesign --verify --strict "$app"
# 每次都是删掉重建，访达会继续显示旧图标缓存；重新登记让它刷新
touch "$app"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app"
echo "已生成 $app（$config，签名：$identity）"
if $was_running; then
    open "$app"
    echo "构建前 RemoteTyper 正在运行，已重新打开"
fi
