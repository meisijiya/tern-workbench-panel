#!/usr/bin/env bash
# 最小冒烟：静态检查总跑；本机有 tern 时再起受控窗口检查插件加载与运行时日志。
# 不依赖 gh、技能包或业务数据。
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo"

luau="${LUAU:-/c/tools/luau/luau.exe}"
luau_compile="${LUAU_COMPILE:-}"
if [ -z "$luau_compile" ] && [ -f "$(dirname "$luau")/luau-compile.exe" ]; then
	luau_compile="$(dirname "$luau")/luau-compile.exe"
fi
if [ -z "$luau_compile" ]; then
	luau_compile="$(command -v luau-compile || true)"
fi
if [ -z "$luau_compile" ] || [ ! -f "$luau_compile" ]; then
	echo "FAIL: 找不到 luau-compile（设置 LUAU_COMPILE）" >&2
	exit 1
fi
luau_analyze="${LUAU_ANALYZE:-}"
if [ -z "$luau_analyze" ] && [ -f "$(dirname "$luau")/luau-analyze.exe" ]; then
	luau_analyze="$(dirname "$luau")/luau-analyze.exe"
fi
if [ -z "$luau_analyze" ]; then
	luau_analyze="$(command -v luau-analyze || true)"
fi
if [ -z "$luau_analyze" ] || [ ! -f "$luau_analyze" ]; then
	echo "FAIL: 找不到 luau-analyze（设置 LUAU_ANALYZE）" >&2
	exit 1
fi

echo "smoke: Luau 编译宿主与窗口"
"$luau_compile" host.luau >/dev/null
"$luau_compile" window.luau >/dev/null

echo "smoke: 核心文件类型检查"
python test/check_types.py "$luau_analyze"

echo "smoke: 禁止知识模板误用"
python - <<'PY'
from pathlib import Path
import re, sys
text = Path("host.luau").read_text(encoding="utf-8")
allowed = {"commandName", "validCommandName"}
bad = []
for m in re.finditer(r"\bknowledge_templates\.([A-Za-z_][A-Za-z0-9_]*)", text):
    if m.group(1) not in allowed:
        line = text.count("\n", 0, m.start()) + 1
        bad.append(f"host.luau:{line}: knowledge_templates.{m.group(1)}")
if bad:
    print("\n".join(bad), file=sys.stderr)
    sys.exit(1)
PY

echo "smoke: CSS 已知不支持项"
if grep -n 'fit-content' styles.css; then
	echo "FAIL: Tern CSS 不支持 fit-content" >&2
	exit 1
fi

echo "smoke: 任务板失败分支"
python test/check_board_fail.py "$luau"
echo "smoke: 任务板缓存与快照一致性"
python test/check_host_board.py "$luau"

tern_bin="${TERN_BIN:-}"
if [ -z "$tern_bin" ]; then
	tern_bin="$(command -v tern || true)"
fi
if [ -z "$tern_bin" ]; then
	echo "smoke: SKIP 受控窗口（找不到 tern；静态检查已通过）"
	exit 0
fi

port="${SMOKE_PORT:-17331}"
log="$(mktemp "${TMPDIR:-/tmp}/tern-smoke.XXXXXX.log")"
pid=""
smoke_session=""
smoke_key=""
cleanup() {
	if [ -n "$smoke_session" ]; then
		"$tern_bin" ctl --control "$port" session close >/dev/null 2>&1 || true
		if [ -n "$smoke_key" ]; then
			"$tern_bin" kill session "$smoke_session" --window "$smoke_key" --json >/dev/null 2>&1 || true
		fi
	fi
	if [ -n "$pid" ]; then
		"$tern_bin" ctl --control "$port" quit >/dev/null 2>&1 || true
		kill "$pid" >/dev/null 2>&1 || true
	fi
	rm -f "$log"
}
trap cleanup EXIT INT TERM HUP

repo_win="$(cygpath -w "$repo" 2>/dev/null || printf '%s' "$repo")"
daemon_log="${TERN_DAEMON_LOG:-}"
if [ -z "$daemon_log" ]; then
	appdata="${LOCALAPPDATA:-}"
	if [ -z "$appdata" ]; then
		appdata="${USERPROFILE:-}/AppData/Local"
	fi
	daemon_log="$appdata/Tern/Logs/tern-daemon.log"
fi
daemon_offset=0
if [ -f "$daemon_log" ]; then
	daemon_offset="$(wc -c <"$daemon_log" | tr -d ' \r')"
fi
echo "smoke: 起受控窗口（端口 $port）"
before_windows="$("$tern_bin" inspect 2>/dev/null | grep -oE '窗口 [0-9]+' | awk '{print $2}' | sort -u || true)"
"$tern_bin" --control "$port" --dir "$repo_win" >"$log" 2>&1 &
pid=$!

ready=0
for _ in $(seq 1 30); do
	if "$tern_bin" ctl --control "$port" state >/dev/null 2>&1; then
		ready=1
		break
	fi
	sleep 1
done
if [ "$ready" -ne 1 ]; then
	echo "FAIL: 受控窗口 30 秒内未就绪" >&2
	tail -20 "$log" >&2 || true
	exit 1
fi

key="$("$tern_bin" inspect 2>/dev/null | grep -oE '窗口 [0-9]+' | awk '{print $2}' | sort -u | while IFS= read -r k; do
	[ -n "$k" ] || continue
	printf '%s\n' "$before_windows" | grep -qx "$k" || printf '%s\n' "$k"
done | tail -1)"
if [ -z "$key" ]; then
	echo "FAIL: 找不到新受控窗口的 window key" >&2
	exit 1
fi
smoke_key="$key"
smoke_session="smoke-$$"
"$tern_bin" new session "$smoke_session" --cwd "$repo_win" --window "$key" >/dev/null 2>&1 || true
sleep 1
"$tern_bin" ctl --control "$port" session switch "$smoke_session" >/dev/null 2>&1 || true
expected="$(basename "$repo")"
active=""
for _ in $(seq 1 60); do
	active="$(timeout 10 "$tern_bin" ctl --control "$port" state 2>/dev/null | python -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
for tab in data.get("tabs", []):
    if tab.get("active"):
        print(tab.get("title") or "")
        break
' 2>/dev/null | tr -d '\r' || true)"
	# 新建会话的标签标题可能是会话名，也可能是目录名；两者之一即已切到本会话。
	[ "$active" = "$expected" ] || [ "$active" = "$smoke_session" ] && break
	sleep 0.25
done
if [ "$active" != "$expected" ] && [ "$active" != "$smoke_session" ]; then
	echo "FAIL: smoke 会话未切到本仓（active=$active，expected=$expected）" >&2
	exit 1
fi

"$tern_bin" ctl --control "$port" palette "matt工作台" >/dev/null
"$tern_bin" ctl --control "$port" key Return >/dev/null
sleep 2
tree="$("$tern_bin" ctl --control "$port" tree 2>/dev/null || true)"
if ! printf '%s' "$tree" | grep -q '"role":"tablist"'; then
	echo "FAIL: 工作区 tabs 没有渲染" >&2
	exit 1
fi

if grep -nE 'plugin style sheet has errors|plugin handler failed|runtime error' "$log"; then
	echo "FAIL: Tern 启动日志出现插件错误" >&2
	exit 1
fi
if [ -f "$daemon_log" ]; then
	daemon_tail="$(tail -c +$((daemon_offset + 1)) "$daemon_log" 2>/dev/null || true)"
	plugin_tail="$(printf '%s' "$daemon_tail" | grep -E 'plugin="tern-workbench-panel"|plugin:local:tern-workbench-panel' || true)"
	if printf '%s' "$plugin_tail" | grep -nE 'plugin handler failed|plugin style sheet has errors|runtime error'; then
		echo "FAIL: Tern daemon 日志出现本插件错误" >&2
		exit 1
	fi
fi
if printf '%s' "$tree" | grep -q '执行失败\|runtime error'; then
	echo "FAIL: 渲染树出现执行失败" >&2
	exit 1
fi

echo "smoke: OK"
