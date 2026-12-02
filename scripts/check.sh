#!/bin/zsh
# 提交前的检查：格式与 lint、编译（警告视为错误）、单元测试、资源文件、界面文字翻译。
# 用法：scripts/check.sh；加 --fix 先自动格式化再检查。任一项失败即退出。
set -euo pipefail

cd "${0:A:h}/.."
swift_paths=(Package.swift Sources Tests Tools)

step() { print -P "%B==> $1%b" }

if [[ ${1:-} == --fix ]]; then
    step "格式化"
    swift format format --in-place --recursive $swift_paths
fi

step "swift-format lint（规则见 .swift-format）"
swift format lint --strict --recursive $swift_paths

step "编译，警告视为错误"
swift build -Xswiftc -warnings-as-errors

step "单元测试"
swift test

step "资源文件格式"
plutil -lint Resources/Info.plist Resources/*.lproj/Localizable.strings

step "界面文字翻译"
swift Tools/check-strings/check-strings.swift

step "全部通过"
