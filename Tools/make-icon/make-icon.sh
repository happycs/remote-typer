#!/bin/zsh
# 重新生成 App 图标 Resources/AppIcon.icns。图案在 make-icon.swift 中用代码绘制，改图案后执行本脚本。
set -euo pipefail

cd "${0:A:h}/../.."
tmp=$(mktemp -d)
swift Tools/make-icon/make-icon.swift "$tmp/icon-1024.png"
mkdir -p "$tmp/AppIcon.iconset"
for size in 16 32 128 256 512; do
    sips -z $size $size "$tmp/icon-1024.png" --out "$tmp/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) "$tmp/icon-1024.png" \
        --out "$tmp/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$tmp/AppIcon.iconset" -o Resources/AppIcon.icns
rm -rf "$tmp"
echo "已生成 Resources/AppIcon.icns"
