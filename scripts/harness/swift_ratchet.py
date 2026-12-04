#!/usr/bin/env python3
"""Swift Package 项目的统一检查入口和历史违规基线（棘轮）：基线只允许减少，不允许增加。

只用 Xcode 自带的工具：swift format、swift build、swift test，不需要另装 SwiftLint。

子命令：
  format                 swift format format --in-place。设置 --format-base 时只处理相对基准分支有改动的文件
  lint                   swift format lint --strict、swift-format-ignore 原因检查（SW-02）、编译警告（SW-03），
                         各自扣除基线中的记录
  test                   swift test
  init <工具>            接入时生成基线，只在基线为空时执行。工具：format、warnings、all
  tighten <工具>         删除已修复的记录，只删除，不新增
  check                  与基准分支比较，基线出现新记录时失败。用于 make verify 和 CI

基线文件（不存在或为空时严格检查）：
  config/swift-format-baseline.txt    文件 + 规则（含 SW-02）
  config/swift-warnings-baseline.txt  文件 + 诊断组；没有诊断组的警告记录消息原文

编译警告：没有警告基线时用 -warnings-as-errors 增量编译；有基线时先清理再完整编译，
因为增量编译不会重新报告未改动文件的警告。两种方式都用独立的构建目录 .build/harness。

兼容 macOS 自带的 Python 3.9。
"""

from __future__ import annotations

import argparse
import os
import re
import subprocess
import sys
from typing import Dict, List, Optional, Sequence, Set, Tuple

BASELINES = {
    "format": "config/swift-format-baseline.txt",
    "warnings": "config/swift-warnings-baseline.txt",
}
HEADERS = {
    "format": "# swift-format 历史违规基线：文件<TAB>规则。只能减少，修复后执行 make ratchet-tighten",
    "warnings": "# 编译警告历史基线：文件<TAB>诊断组或消息。只能减少，修复后执行 make ratchet-tighten",
}
SCRATCH = ".build/harness"
ANSI = re.compile(r"\x1b\[[0-9;]*m|\x1b\]8;;[^\x1b]*\x1b\\")
FORMAT_LINE = re.compile(r"^(?P<path>[^:]+):(?P<line>\d+):\d+: (?:error|warning): \[(?P<rule>[^\]]+)\] (?P<msg>.*)$")
DIAG_LINE = re.compile(r"^(?P<path>/[^:]+\.swift):(?P<line>\d+):\d+: (?P<kind>warning|error): (?P<msg>.*?)"
                       r"(?: \[#(?P<group>[A-Za-z0-9]+)\])?$")
IGNORE_LINE = re.compile(r"^\s*//\s*swift-format-ignore(?:-file)?\b")
COMMENT_LINE = re.compile(r"^\s*//")


class Context:
    def __init__(self, args: argparse.Namespace) -> None:
        self.root = os.path.abspath(args.root)
        self.paths: List[str] = [p for p in args.path if os.path.exists(os.path.join(self.root, p))]
        if not self.paths:
            fail("没有可检查的路径，请设置 SWIFT_PATHS（默认 Package.swift Sources Tests）")
        self.base: Optional[str] = args.base
        self.format_base: Optional[str] = args.format_base


def fail(msg: str) -> None:
    print("错误：" + msg, file=sys.stderr)
    sys.exit(1)


def run(ctx: Context, cmd: Sequence[str]) -> Tuple[int, str]:
    proc = subprocess.run(list(cmd), cwd=ctx.root, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          universal_newlines=True, check=False)
    return proc.returncode, ANSI.sub("", proc.stdout)


def git(root: str, *args: str) -> Tuple[int, str]:
    proc = subprocess.run(["git", "-C", root, *args], stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                          universal_newlines=True, check=False)
    return proc.returncode, proc.stdout


def rel(ctx: Context, path: str) -> str:
    full = path if os.path.isabs(path) else os.path.join(ctx.root, path)
    return os.path.relpath(os.path.realpath(full), os.path.realpath(ctx.root)).replace(os.sep, "/")


def swift_files(ctx: Context) -> List[str]:
    files: List[str] = []
    for path in ctx.paths:
        full = os.path.join(ctx.root, path)
        if os.path.isfile(full):
            files.append(path)
            continue
        for dirpath, dirnames, filenames in os.walk(full):
            dirnames[:] = sorted(d for d in dirnames if not d.startswith("."))
            files += [rel(ctx, os.path.join(dirpath, f)) for f in sorted(filenames) if f.endswith(".swift")]
    return files


# ---------- 基线读写 ----------

def parse_baseline(text: str) -> Dict[str, str]:
    """键 -> 原始行。"""
    entries: Dict[str, str] = {}
    for line in text.splitlines():
        line = line.rstrip()
        if line and not line.startswith("#"):
            entries[line] = line
    return entries


def read_baseline(ctx: Context, tool: str) -> Dict[str, str]:
    path = os.path.join(ctx.root, BASELINES[tool])
    if not os.path.exists(path):
        return {}
    with open(path, encoding="utf-8") as fh:
        return parse_baseline(fh.read())


def write_baseline(ctx: Context, tool: str, keys: Set[str]) -> None:
    path = os.path.join(ctx.root, BASELINES[tool])
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(HEADERS[tool] + "\n")
        for key in sorted(keys):
            fh.write(key + "\n")


# ---------- 各工具的违规 ----------

class Finding:
    def __init__(self, key: str, text: str) -> None:
        self.key = key
        self.text = text


def format_findings(ctx: Context) -> List[Finding]:
    code, out = run(ctx, ["swift", "format", "lint", "--strict", "--recursive", "--parallel", *ctx.paths])
    findings: List[Finding] = []
    for line in out.splitlines():
        match = FORMAT_LINE.match(line.strip())
        if match:
            path = rel(ctx, match.group("path"))
            findings.append(Finding("{}\t{}".format(path, match.group("rule")), line.strip()))
    if code != 0 and not findings:
        fail("swift format lint 执行失败：\n" + out[-2000:])
    return findings + ignore_reason_findings(ctx)


def ignore_reason_findings(ctx: Context) -> List[Finding]:
    """SW-02：swift-format-ignore 的上一行必须是写明原因的注释。

    swift-format 只认独占一行的 ignore 注释，原因写在同一行会让注释失效，所以原因写在上一行。
    """
    findings: List[Finding] = []
    for path in swift_files(ctx):
        with open(os.path.join(ctx.root, path), encoding="utf-8", errors="replace") as fh:
            lines = fh.read().splitlines()
        for i, line in enumerate(lines):
            if not IGNORE_LINE.match(line):
                continue
            prev = lines[i - 1] if i > 0 else ""
            if not COMMENT_LINE.match(prev) or IGNORE_LINE.match(prev):
                findings.append(Finding("{}\tSW-02".format(path),
                                        "{}:{}: [SW-02] swift-format-ignore 的上一行要用注释写明原因".format(path, i + 1)))
    return findings


def build(ctx: Context, strict: bool) -> Tuple[int, str]:
    """编译源码和测试。strict 时警告视为错误；否则先清理，保证所有警告都重新报告。"""
    if strict:
        return run(ctx, ["swift", "build", "--build-tests", "--scratch-path", SCRATCH, "-Xswiftc", "-warnings-as-errors"])
    code, out = run(ctx, ["swift", "package", "--scratch-path", SCRATCH, "clean"])
    if code != 0:
        fail("swift package clean 执行失败：\n" + out[-2000:])
    return run(ctx, ["swift", "build", "--build-tests", "--scratch-path", SCRATCH])


def diagnostics(ctx: Context, out: str, kind: str) -> List[Finding]:
    findings: Dict[str, Finding] = {}
    for line in out.splitlines():
        match = DIAG_LINE.match(line.strip())
        if not match or match.group("kind") != kind:
            continue
        path = rel(ctx, match.group("path"))
        if path.startswith("../") or path.startswith(".build/"):
            continue  # 依赖包和生成的代码
        what = "#" + match.group("group") if match.group("group") else match.group("msg")
        text = "{}:{}: {}".format(path, match.group("line"), match.group("msg"))
        findings.setdefault(text, Finding("{}\t{}".format(path, what), text))
    return list(findings.values())


def warning_findings(ctx: Context) -> List[Finding]:
    code, out = build(ctx, strict=False)
    if code != 0:
        errors = diagnostics(ctx, out, "error")
        detail = "\n".join("  " + e.text for e in errors) if errors else out[-3000:]
        fail("编译失败：\n" + detail)
    return diagnostics(ctx, out, "warning")


FINDERS = {"format": format_findings, "warnings": warning_findings}


# ---------- format、lint ----------

def changed_files(ctx: Context) -> List[str]:
    """相对基准分支分叉点有改动的 Swift 文件，含未提交和未跟踪的文件，只取检查路径内的。"""
    code, out = git(ctx.root, "merge-base", ctx.format_base or "", "HEAD")
    if code != 0:
        fail("找不到 {} 与当前分支的分叉点，请确认基准分支存在".format(ctx.format_base))
    fork = out.strip()
    files: Set[str] = set()
    for args in (["diff", "--name-only", "--diff-filter=ACMR", fork, "--", "*.swift"],
                 ["ls-files", "--others", "--exclude-standard", "--", "*.swift"]):
        code, out = git(ctx.root, *args)
        if code != 0:
            fail("无法列出相对 {} 的改动文件".format(ctx.format_base))
        files.update(line.strip() for line in out.splitlines() if line.strip())
    inside = set(swift_files(ctx))
    return sorted(f for f in files if f in inside)


def cmd_format(ctx: Context, _args: argparse.Namespace) -> None:
    targets = changed_files(ctx) if ctx.format_base else ctx.paths
    if not targets:
        print("没有相对 {} 改动的 Swift 文件。".format(ctx.format_base))
        return
    code, out = run(ctx, ["swift", "format", "format", "--in-place", "--recursive", "--parallel", *targets])
    print(out, end="")
    sys.exit(code)


def report(title: str, remaining: List[Finding], obsolete: int) -> bool:
    if remaining:
        print("{}失败，{} 处：".format(title, len(remaining)), file=sys.stderr)
        for finding in remaining:
            print("  " + finding.text, file=sys.stderr)
    else:
        print("{}通过。".format(title))
    if obsolete:
        print("  提示：{}的基线中有 {} 条已修复，可执行 make ratchet-tighten 收紧。".format(title, obsolete))
    return not remaining


def filtered(findings: List[Finding], baseline: Dict[str, str]) -> Tuple[List[Finding], int]:
    remaining = [f for f in findings if f.key not in baseline]
    return remaining, len(set(baseline) - {f.key for f in findings})


def cmd_lint(ctx: Context, _args: argparse.Namespace) -> None:
    ok = report("swift-format 检查", *filtered(format_findings(ctx), read_baseline(ctx, "format")))
    warnings = read_baseline(ctx, "warnings")
    if warnings:
        ok = report("编译警告检查", *filtered(warning_findings(ctx), warnings)) and ok
    else:
        code, out = build(ctx, strict=True)
        if code != 0:
            ok = False
            errors = diagnostics(ctx, out, "error")
            print("编译失败（警告视为错误）{}：".format("，{} 处".format(len(errors)) if errors else ""), file=sys.stderr)
            print("\n".join("  " + e.text for e in errors) if errors else out[-3000:], file=sys.stderr)
        else:
            print("编译通过，没有警告。")
    if not ok:
        sys.exit(1)


# ---------- test ----------

def cmd_test(ctx: Context, args: argparse.Namespace) -> None:
    # 与 lint 共用构建目录和编译参数，避免重新编译
    flags = [] if read_baseline(ctx, "warnings") else ["-Xswiftc", "-warnings-as-errors"]
    proc = subprocess.run(["swift", "test", "--scratch-path", SCRATCH, *flags, *args.test_args],
                          cwd=ctx.root, check=False)
    sys.exit(proc.returncode)


# ---------- init、tighten ----------

def tools_of(name: str) -> List[str]:
    return ["format", "warnings"] if name == "all" else [name]


def cmd_init(ctx: Context, args: argparse.Namespace) -> None:
    for tool in tools_of(args.tool):
        current = read_baseline(ctx, tool)
        if current:
            print("跳过 {}：基线已有 {} 条记录。基线只能用 tighten 收紧。".format(tool, len(current)))
            continue
        keys = {f.key for f in FINDERS[tool](ctx)}
        if not keys:
            print("{}：没有历史违规，不生成基线，按严格模式检查。".format(tool))
            continue
        write_baseline(ctx, tool, keys)
        print("已生成 {}：{} 条记录，请人工审查。".format(BASELINES[tool], len(keys)))


def cmd_tighten(ctx: Context, args: argparse.Namespace) -> None:
    for tool in tools_of(args.tool):
        baseline = read_baseline(ctx, tool)
        if not baseline:
            print("跳过 {}：没有基线。".format(tool))
            continue
        current = {f.key for f in FINDERS[tool](ctx)}
        keep = {key for key in baseline if key in current}
        write_baseline(ctx, tool, keep)
        print("{}：删除 {} 条已修复的记录，剩余 {} 条。".format(BASELINES[tool], len(baseline) - len(keep), len(keep)))


# ---------- check ----------

def resolve_base(root: str, explicit: Optional[str]) -> Optional[str]:
    candidates = []
    if explicit:
        candidates.append(explicit)
    else:
        target = os.environ.get("CHANGE_TARGET") or os.environ.get("GITHUB_BASE_REF")  # PR 的目标分支
        if target:
            candidates.append("origin/" + target)
        code, out = git(root, "symbolic-ref", "--short", "refs/remotes/origin/HEAD")
        if code == 0 and out.strip():
            candidates.append(out.strip())
        candidates += ["origin/main", "origin/master"]
    for ref in candidates:
        code, _ = git(root, "rev-parse", "--verify", "--quiet", ref + "^{commit}")
        if code == 0:
            return ref
    return None


def cmd_check(ctx: Context, _args: argparse.Namespace) -> None:
    present = {tool: read_baseline(ctx, tool) for tool in BASELINES}
    if not any(present.values()):
        print("棘轮检查通过：项目没有历史违规基线。")
        return
    base = resolve_base(ctx.root, ctx.base)
    if base is None:
        fail("找不到基准分支，无法检查基线是否增加。请用 RATCHET_BASE 指定，CI 中需检出完整历史和目标分支。")
        return
    failed = False
    for tool, current in present.items():
        if not current:
            continue
        code, text = git(ctx.root, "show", "{}:{}".format(base, BASELINES[tool]))
        if code != 0:
            print("注意：基准分支 {} 中没有 {}，视为首次接入，本次引入的 {} 条记录需人工审查。".format(
                base, BASELINES[tool], len(current)))
            continue
        previous = parse_baseline(text)
        added = sorted(set(current) - set(previous))
        if added:
            failed = True
            print("棘轮检查失败：{} 相对 {} 新增了 {} 条记录。基线只能减少，请修复问题而不是加入基线：".format(
                BASELINES[tool], base, len(added)), file=sys.stderr)
            for key in added:
                print("  " + key.replace("\t", "  "), file=sys.stderr)
        else:
            print("棘轮检查通过：{} 没有新增，已收紧 {} 条，剩余 {} 条。".format(
                BASELINES[tool], len(set(previous) - set(current)), len(current)))
    if failed:
        sys.exit(1)


def main() -> None:
    sys.stdout.reconfigure(line_buffering=True)  # type: ignore[attr-defined]  # 与 stderr 的输出保持先后顺序
    parser = argparse.ArgumentParser(description="Swift 统一检查入口和历史违规基线（棘轮）")
    parser.add_argument("--root", default=".", help="项目根目录，默认当前目录")
    parser.add_argument("--path", action="append", default=[], help="检查的文件或目录，可重复")
    parser.add_argument("--base", default=None, help="check 的基准分支，默认自动识别")
    parser.add_argument("--format-base", default=None, help="只格式化相对该分支有改动的文件（老项目）")
    sub = parser.add_subparsers(dest="command")
    sub.required = True
    sub.add_parser("format")
    sub.add_parser("lint")
    test = sub.add_parser("test")
    test.add_argument("test_args", nargs=argparse.REMAINDER)
    for name in ("init", "tighten"):
        p = sub.add_parser(name)
        p.add_argument("tool", choices=["format", "warnings", "all"])
    sub.add_parser("check")
    args = parser.parse_args()
    if not args.path:
        args.path = ["Package.swift", "Sources", "Tests"]
    ctx = Context(args)
    {"format": cmd_format, "lint": cmd_lint, "test": cmd_test, "init": cmd_init,
     "tighten": cmd_tighten, "check": cmd_check}[args.command](ctx, args)


if __name__ == "__main__":
    main()
