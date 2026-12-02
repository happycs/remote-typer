#!/bin/zsh
# 更新包签名工具。只在发布时使用，构建 App 不读私钥。
# 用法：scripts/update-signing.sh generate 私钥路径
#       scripts/update-signing.sh sign 私钥路径 build/release/RemoteTyper.zip
set -euo pipefail

cd "${0:A:h}/.."
mkdir -p build/module-cache
tool=build/update-signing
source=Tools/update-signing/update-signing.swift
if [[ ! -x $tool || $source -nt $tool ]]; then
    xcrun swiftc -module-cache-path build/module-cache $source -o $tool
fi
exec $tool "$@"
