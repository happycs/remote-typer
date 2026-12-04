# 统一验证入口（Swift Package）。只做转发，执行逻辑在 scripts/harness/swift_ratchet.py。
# 只用 Xcode 自带的 swift format、swift build、swift test；格式规则在 .swift-format 中。
PY ?= python3
# 检查的文件和目录，空格分隔；有 Tools 等其他 Swift 目录时加上
SWIFT_PATHS ?= Package.swift Sources Tests Tools
RATCHET_BASE ?=
# 老项目设为基准分支（如 origin/main）：make format 只处理相对它有改动的文件。新项目留空
FORMAT_BASE ?=
RATCHET = $(PY) scripts/harness/swift_ratchet.py $(foreach p,$(SWIFT_PATHS),--path $(p)) \
	$(if $(RATCHET_BASE),--base $(RATCHET_BASE)) $(if $(FORMAT_BASE),--format-base $(FORMAT_BASE))

.PHONY: format lint test verify ratchet-init ratchet-tighten ratchet-check
format: ; $(RATCHET) format
# swift format lint、swift-format-ignore 原因检查（SW-02）、编译警告（SW-03），各自扣除基线中的历史违规
lint:   ; $(RATCHET) lint
test:   ; $(RATCHET) test
# 项目自有的检查：资源文件格式、界面文字翻译（各语言都有、没有多余的键、占位符一致）
PROJECT_CHECKS = plutil -lint Resources/Info.plist Resources/*.lproj/Localizable.strings \
	&& swift Tools/check-strings/check-strings.swift
verify: ; $(RATCHET) lint && $(RATCHET) test && $(PROJECT_CHECKS) && $(RATCHET) check

# 历史违规基线（棘轮）：只能减少，不能增加。没有基线时严格检查，编译警告视为错误
# 老项目接入时执行一次，生成 swift-format 和编译警告两份基线（没有违规的不生成）
ratchet-init:    ; $(RATCHET) init all
# 删除已修复的记录
ratchet-tighten: ; $(RATCHET) tighten all
# 各基线相对基准分支有新增时失败，verify 已包含
ratchet-check:   ; $(RATCHET) check
