#!/usr/bin/env python3
"""Type-check core Luau files with luau-analyze and fail on new diagnostics.

luau-analyze has no definition-file option, so target files are copied next to
their originals with a minimal `tern` stub prelude. Before analyzing targets a
throwaway probe file must produce a TypeError, so a missing DLL or broken
analyzer cannot silently pass as "zero errors". Baseline entries are diagnostic
message counts, not line numbers; line shifts keep the baseline valid while an
extra occurrence or a new message fails.
"""
import io
import json
import os
import re
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BASELINE = ROOT / "test" / "typecheck_baseline.json"

TARGETS = {
    "src/lib/tracker/boardstate.luau": [],
    "host.luau": ["local tern: any = nil :: any", "type BlockCx = any"],
    "src/lib/board/ui.luau": ["local tern: any = nil :: any"],
}

DIAG_RE = re.compile(r"^(.+)\((\d+),(\d+)\):\s*((?:TypeError|Unknown|Lint):\s*.+)$")
ROOT_POSIX = ROOT.as_posix()


def normalize_message(message: str) -> str:
    out = message.replace(ROOT_POSIX + "/", "").replace(ROOT_POSIX, ".")
    root_bs = str(ROOT)
    out = out.replace(root_bs + "\\", "").replace(root_bs, ".")
    for rel in TARGETS:
        out = out.replace("_typecheck_" + Path(rel).name, rel)
    return out.strip()


def make_stub(rel: str, prelude: list[str]) -> Path:
    src = ROOT / rel
    text = src.read_text(encoding="utf-8")
    strict = text.startswith("--!strict\n") or text.startswith("--!strict\r\n")
    if strict:
        text = text.split("\n", 1)[1]
    body = ("--!strict\n" if strict else "") + "\n".join(prelude) + ("\n" if prelude else "") + text
    stub = src.with_name("_typecheck_" + src.name)
    stub.write_text(body, encoding="utf-8", newline="\n")
    return stub


def run_analyzer(analyzer: str, paths: list[str]) -> tuple[int, str]:
    proc = subprocess.run([analyzer, *paths], capture_output=True, text=True)
    return proc.returncode, (proc.stdout or "") + (proc.stderr or "")


def analyzer_works(analyzer: str) -> tuple[bool, str]:
    fd, probe = tempfile.mkstemp(prefix="tern-typecheck-probe-", suffix=".luau")
    os.close(fd)
    try:
        Path(probe).write_text('--!strict\nlocal probe: number = "bad"\n', encoding="utf-8", newline="\n")
        rc, output = run_analyzer(analyzer, [probe])
        if "TypeError" not in output or "probe" not in output:
            return False, output
        return True, output
    except OSError as err:
        return False, str(err)
    finally:
        try:
            os.unlink(probe)
        except FileNotFoundError:
            pass


def collect(output: str, rel_by_name: dict[str, str]) -> tuple[dict[str, Counter], dict[str, list[str]]]:
    counts = {rel: Counter() for rel in rel_by_name.values()}
    diagnostics = {rel: [] for rel in rel_by_name.values()}
    for line in output.splitlines():
        normalized = line.replace("\\", "/")
        match = DIAG_RE.match(normalized)
        if not match:
            continue
        name = match.group(1).rsplit("/", 1)[-1]
        rel = rel_by_name.get(name)
        if rel is None:
            continue
        counts[rel][normalize_message(match.group(4))] += 1
        diagnostics[rel].append(line)
    return counts, diagnostics


def main() -> int:
    update = "--update-baseline" in sys.argv
    args = [a for a in sys.argv[1:] if a != "--update-baseline"]
    analyzer = args[0] if args else os.environ.get("LUAU_ANALYZE", "luau-analyze")
    if re.match(r"^/[A-Za-z]/", analyzer):
        analyzer = analyzer[1].upper() + ":/" + analyzer[3:]

    ok, probe_output = analyzer_works(analyzer)
    if not ok:
        print("FAIL: luau-analyze 未能对探针文件产出 TypeError，分析器不可用或无输出：", file=sys.stderr)
        print("\n".join(probe_output.splitlines()[:20]), file=sys.stderr)
        return 1

    stubs: dict[str, Path] = {}
    rel_by_name: dict[str, str] = {}
    try:
        for rel, prelude in TARGETS.items():
            stubs[rel] = make_stub(rel, prelude)
            rel_by_name[stubs[rel].name] = rel
        rel_paths = [str(stubs[rel]) for rel in TARGETS]
        try:
            rc, output = run_analyzer(analyzer, rel_paths)
        except OSError as err:
            print(f"FAIL: 运行 luau-analyze 失败: {err}", file=sys.stderr)
            return 1
        if rc not in (0, 1):
            print(f"FAIL: luau-analyze 异常退出（exit={rc}）：", file=sys.stderr)
            print("\n".join(output.splitlines()[:20]), file=sys.stderr)
            return 1
        counts, diagnostics = collect(output, rel_by_name)
    finally:
        for stub in stubs.values():
            try:
                stub.unlink()
            except FileNotFoundError:
                pass

    if update:
        payload = {
            "version": 2,
            "files": {
                rel: dict(sorted(counts[rel].items()))
                for rel in TARGETS
            },
        }
        BASELINE.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        print("typecheck baseline updated:", {rel: sum(counts[rel].values()) for rel in TARGETS})
        return 0

    try:
        baseline = json.loads(BASELINE.read_text(encoding="utf-8"))
    except (FileNotFoundError, json.JSONDecodeError) as err:
        print(f"FAIL: 读不到类型检查基线 {BASELINE}: {err}", file=sys.stderr)
        return 1
    files = baseline.get("files") if baseline.get("version") == 2 else None
    if not isinstance(files, dict):
        print("FAIL: 类型检查基线格式过期，运行 python test/check_types.py --update-baseline <analyzer>", file=sys.stderr)
        return 1

    failed = False
    extra: list[str] = []
    for rel in TARGETS:
        current = counts[rel]
        allowed = files.get(rel)
        if not isinstance(allowed, dict):
            print(f"FAIL: 基线缺少 {rel}", file=sys.stderr)
            failed = True
            continue
        for message, count in current.items():
            limit = allowed.get(message, 0)
            if count > limit:
                failed = True
                extra.append(f"{rel}: +{count - limit} × {message}")
        total = sum(current.values())
        base_total = sum(allowed.values())
        if total < base_total:
            print(f"typecheck: {rel} {total}/{base_total}（可运行 --update-baseline 下调基线）")
        else:
            print(f"typecheck: {rel} {total}/{base_total}")

    if failed:
        print("\n新增类型诊断：", file=sys.stderr)
        for item in extra[:20]:
            print("  " + item, file=sys.stderr)
        print("\n前 20 条核心文件诊断：", file=sys.stderr)
        shown = 0
        for rel in TARGETS:
            for line in diagnostics[rel]:
                print("  " + line, file=sys.stderr)
                shown += 1
                if shown >= 20:
                    break
            if shown >= 20:
                break
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
