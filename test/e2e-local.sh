#!/usr/bin/env bash
# 本地 markdown 后端的真机 e2e。默认 attach 已开着的受控窗口；加 --launch 会自起
# 一个新受控窗口，并在独立会话里跑完后清理。
#
#   test/e2e-local.sh [--port N] [--fixture DIR] [--launch]
#
# attach 模式要求窗口 cwd 是夹具仓库（默认 ../wt/local-fixture），且窗口 cwd 不对时
# SKIP（退出码 2），不去猜、不改别人的窗口。--launch 自己创建夹具仓库与窗口。
#
# 依赖：tern、本机已装中文技能包。全程不联网、不调 gh。
set -eu

case "${WSL_DISTRO_NAME:-}" in
"") ;;
*)
	echo "检测到 WSL（WSL_DISTRO_NAME=$WSL_DISTRO_NAME）：本脚本要在 Git Bash 下跑。" >&2
	exit 2
	;;
esac
case "$PWD" in
/mnt/*)
	echo "当前目录在 WSL 的 /mnt 下：本脚本要在 Git Bash 下跑。" >&2
	exit 2
	;;
esac

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/.." && pwd)"

resolve_tool() {
	local name="$1"
	shift
	local c
	if command -v "$name" >/dev/null 2>&1; then
		command -v "$name"
		return 0
	fi
	for c in "$@"; do
		if [ -f "$c" ]; then
			echo "$c"
			return 0
		fi
	done
	return 1
}

local_tern=""
if [ -n "${LOCALAPPDATA:-}" ]; then
	local_appdata="$(cygpath -u "$LOCALAPPDATA" 2>/dev/null || printf '%s' "$LOCALAPPDATA")"
	local_tern="$local_appdata/Tern/tern.exe"
elif [ -n "${USERPROFILE:-}" ]; then
	local_home="$(cygpath -u "$USERPROFILE" 2>/dev/null || printf '%s' "$USERPROFILE")"
	local_tern="$local_home/AppData/Local/Tern/tern.exe"
elif [ -n "${HOME:-}" ]; then
	local_home="$(cygpath -u "$HOME" 2>/dev/null || printf '%s' "$HOME")"
	local_tern="$local_home/AppData/Local/Tern/tern.exe"
fi
tern_bin="$(resolve_tool tern \
	"/c/programs/Tern/tern.exe" \
	"/c/Program Files/Tern/tern.exe" \
	${local_tern:+"$local_tern"} || true)"
if [ -z "$tern_bin" ]; then
	echo "SKIP: 找不到 tern"
	exit 2
fi

fixture="${TERNS_E2E_FIXTURE:-}"
port=""
launch=0
while [ $# -gt 0 ]; do
	case "$1" in
	--port) port="$2"; shift 2 ;;
	--fixture) fixture="$2"; shift 2 ;;
	--launch) launch=1; shift ;;
	*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
fixture="${fixture:-$repo/../wt/local-fixture}"
mkdir -p "$fixture"
fixture="$(cd "$fixture" && pwd)"
fixture_win="$(cygpath -w "$fixture" 2>/dev/null || echo "$fixture")"
if [ ! -d "$fixture/.git" ]; then
	git -C "$fixture" init -q .
fi

# ---- 夹具内容：不联网、不依赖任何远程 ----
mkdir -p "$fixture/docs/agents" "$fixture/.scratch/alpha/issues" "$fixture/.scratch/beta/issues"
cat > "$fixture/docs/agents/issue-tracker.md" <<'EOF'
# Issue tracker: Local Markdown（本地 Markdown）

本仓库的 issue 和 spec 以 markdown 文件形式存放在 `.scratch/` 中。
EOF
cat > "$fixture/.scratch/alpha/map.md" <<'EOF'
## 目的地

把 A 这条线做完。

## 笔记

夹具仓库，笔记段不该出现在面板上。

## 已有决策

- 已定：先做第一张票

## 尚未明确

- 迷雾：第二张票的验收怎么定
EOF
cat > "$fixture/.scratch/alpha/spec.md" <<'EOF'
# 规格 A

目标：把 A 做完。验收：面板能看到这条线。
EOF
cat > "$fixture/.scratch/alpha/issues/01-first.md" <<'EOF'
# 01: 第一张票

**What to build:** 让面板看到第一张票。

**Blocked by:** None (can start immediately)

**Status:** resolved

**Type:** task

- [ ] 验收一
EOF
cat > "$fixture/.scratch/alpha/issues/02-second.md" <<'EOF'
# 02: 第二张票

**What to build:** 验证盘问动作注入的正文。

**Blocked by:** 01

**Status:** claimed

**Type:** grilling

- [ ] 验收二

## Answer

已经定了：走 B 方案。

## Comments

### me — 2026-11-01T00:00:00Z

补一句说明。
EOF
cat > "$fixture/.scratch/beta/issues/01-other.md" <<'EOF'
# 01: 另一条线的第一张票

**What to build:** 证明同号票不互相覆盖。

**Blocked by:** None (can start immediately)

**Status:** ready-for-agent

**Type:** task

- [ ] 验收三
EOF

ctl() { timeout 10 "$tern_bin" ctl --control "$port" "$@"; }
probe() { "$tern_bin" ctl --control "$1" state >/dev/null 2>&1; }

launch_pid=""
launch_session=""
launch_key=""
launch_log=""
cleanup_launch() {
	if [ -n "$launch_session" ]; then
		"$tern_bin" ctl --control "$port" session close >/dev/null 2>&1 || true
		if [ -n "$launch_key" ]; then
			"$tern_bin" kill session "$launch_session" --window "$launch_key" --json >/dev/null 2>&1 || true
		fi
	fi
	if [ -n "$port" ]; then
		"$tern_bin" ctl --control "$port" quit >/dev/null 2>&1 || true
	fi
	if [ -n "$launch_pid" ]; then
		for _ in $(seq 1 20); do
			kill -0 "$launch_pid" 2>/dev/null || break
			sleep 0.1
		done
		kill "$launch_pid" 2>/dev/null || true
		wait "$launch_pid" 2>/dev/null || true
	fi
	if [ -n "$launch_log" ]; then
		rm -f "$launch_log"
	fi
}

if [ "$launch" -eq 1 ]; then
	if [ -z "$port" ]; then
		for cand in 17312 17321 17322 17323 17324 17325; do
			if ! probe "$cand"; then
				port="$cand"
				break
			fi
		done
	fi
	if [ -z "$port" ] || probe "$port"; then
		echo "FAIL: --launch 找不到空闲控制端口" >&2
		exit 2
	fi
	before_windows="$("$tern_bin" inspect 2>/dev/null | grep -oE '窗口 [0-9]+' | awk '{print $2}' | sort -u || true)"
	launch_log="$(mktemp "${TMPDIR:-/tmp}/tern-e2e-local.XXXXXX.log")"
	"$tern_bin" --control "$port" --dir "$fixture_win" >"$launch_log" 2>&1 &
	launch_pid=$!
	trap cleanup_launch EXIT
	ready=0
	for _ in $(seq 1 40); do
		if probe "$port"; then
			ready=1
			break
		fi
		sleep 0.25
	done
	if [ "$ready" -ne 1 ]; then
		echo "FAIL: 受控窗口未就绪" >&2
		tail -20 "$launch_log" >&2 || true
		exit 2
	fi
	key="$("$tern_bin" inspect 2>/dev/null | grep -oE '窗口 [0-9]+' | awk '{print $2}' | sort -u | while IFS= read -r k; do
		[ -n "$k" ] || continue
		printf '%s\n' "$before_windows" | grep -qx "$k" || printf '%s\n' "$k"
	done | tail -1)"
	if [ -z "$key" ]; then
		echo "FAIL: 找不到新受控窗口的 window key" >&2
		exit 2
	fi
	launch_key="$key"
	launch_session="e2e-local-$$"
	"$tern_bin" new session "$launch_session" --cwd "$fixture_win" --window "$key" >/dev/null 2>&1 || true
	sleep 1
	"$tern_bin" ctl --control "$port" session switch "$launch_session" >/dev/null 2>&1 || true
	expected="$(basename "$fixture")"
	active=""
	for _ in $(seq 1 60); do
		active="$("$tern_bin" ctl --control "$port" state 2>/dev/null | python -c '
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
		[ "$active" = "$expected" ] || [ "$active" = "$launch_session" ] && break
		sleep 0.25
	done
	if [ "$active" != "$expected" ] && [ "$active" != "$launch_session" ]; then
		echo "FAIL: --launch 会话未切到夹具目录（active=$active，expected=$expected）" >&2
		exit 2
	fi
else
	if [ -z "$port" ]; then
		for cand in 17312 17311 17313 17314 17315; do
			if probe "$cand"; then
				port="$cand"
				break
			fi
		done
	fi
	if [ -z "$port" ] || ! probe "$port"; then
		cat >&2 <<EOF
SKIP: 没有可接的受控窗口。先手动开一个，窗口 cwd 必须是夹具仓库：
  cd "$fixture" && "$tern_bin" --control 17312 .
然后重跑本脚本。跑完 "$tern_bin" ctl --control 17312 quit。
EOF
		exit 2
	fi
fi

# ---- 核对窗口 cwd 就是夹具仓库：不符合就 SKIP，不去猜别人的窗口 ----
if [ "$launch" -eq 0 ]; then
	inspected="$("$tern_bin" inspect 2>/dev/null || true)"
	if [ -n "$inspected" ] && ! printf '%s' "$inspected" | grep -qF -- "$fixture_win" \
		&& ! printf '%s' "$inspected" | grep -qF -- "$fixture"; then
		echo "SKIP: 受控窗口 $port 的 cwd 不是夹具仓库（$fixture_win）；先在那里开窗口" >&2
		exit 2
	fi
fi

TERNS_E2E_PORT="$port" \
	TERNS_E2E_FIXTURE="$fixture" \
	TERNS_BIN="$tern_bin" \
	bash "$here/e2e-local-cases.sh"
