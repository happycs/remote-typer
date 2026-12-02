#!/bin/zsh
# 生成发布文件：用发布证书签名的 App，安装用的 DMG，自动更新用的 zip 及其 Ed25519 签名。
# 用法：scripts/package-release.sh 私钥路径
# 发布证书「iwaller Code Signing」要在登录钥匙串中且被信任，见 docs/development.md。
# 输出到 build/release，不替换 build/RemoteTyper.app（日常用的 App 用开发证书签名，保留授权）。
set -euo pipefail

cd "${0:A:h}/.."
if [[ $# != 1 || ! -f $1 ]]; then
    echo "用法：scripts/package-release.sh 私钥路径" >&2
    exit 1
fi
if [[ $(uname -m) != arm64 ]]; then
    echo "只发布 Apple 芯片（arm64）版本，请在 Apple 芯片的 Mac 上用原生终端运行" >&2
    exit 1
fi
if [[ -n $(git status --porcelain) ]]; then
    echo "有未提交的改动，先提交再发布" >&2
    exit 1
fi

out=build/release
rm -rf $out
mkdir -p $out
# 发布包不用开发证书（证书里有个人信息，也不是给别人分发用的），也不用 ad-hoc（每次更新都要重新授权）。
# 每个版本都用同一张发布证书，macOS 才把新版认作同一个 App，保留授权
APP_DIR=$out CODESIGN_IDENTITY="iwaller Code Signing" scripts/build-app.sh release
app=$out/RemoteTyper.app
[[ $(lipo -archs $app/Contents/MacOS/RemoteTyper) == arm64 ]] || { echo "App 不是 arm64" >&2; exit 1 }
requirement=$(sed -n 's/.*#"\(identifier .*\)"#.*/\1/p' Sources/RemoteTyper/UpdateTrust.swift)
[[ -n $requirement ]] || { echo "读不到 UpdateTrust.signingRequirement" >&2; exit 1 }
codesign --verify --deep --strict -R="$requirement" $app || { echo "App 签名不满足 UpdateTrust.signingRequirement" >&2; exit 1 }

# 用 libarchive 的 tar 打 zip：只含 App 本身，不含访达元数据和链接
/usr/bin/tar --format zip -cf $out/RemoteTyper.zip -C $out RemoteTyper.app
scripts/update-signing.sh sign "$1" $out/RemoteTyper.zip

# 首次安装用的 DMG：App 和指向「应用程序」的快捷方式
stage=$(mktemp -d "$PWD/$out/dmg.XXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto $app "$stage/RemoteTyper.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname RemoteTyper -srcfolder "$stage" -fs HFS+ -format UDZO -imagekey zlib-level=9 \
    $out/RemoteTyper-arm64.dmg >/dev/null
hdiutil verify $out/RemoteTyper-arm64.dmg >/dev/null

version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" $app/Contents/Info.plist)
echo "已生成 v$version 的发布文件："
ls -lh $out/RemoteTyper-arm64.dmg $out/RemoteTyper.zip $out/RemoteTyper.zip.sig
