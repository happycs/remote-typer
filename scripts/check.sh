#!/bin/zsh
# 提交前的检查，转发给 make verify：格式与 lint、编译（警告视为错误）、单元测试、资源文件、界面文字翻译。
# 用法：scripts/check.sh；加 --fix 先执行 make format 再检查。任一项失败即退出。
set -euo pipefail

cd "${0:A:h}/.."

if [[ ${1:-} == --fix ]]; then
    make format
fi
make verify
