	before_windows="$("$tern_bin" inspect 2>/dev/null | grep -oE '窗口 [0-9]+' | awk '{print $2}' | sort -u || true)"
launch_session=""
launch_key=""
		if [ -n "$launch_session" ]; then
			"$tern_bin" ctl --control "$port" session close >/dev/null 2>&1 || true
			if [ -n "$launch_key" ]; then
				"$tern_bin" kill session "$launch_session" --window "$launch_key" --json >/dev/null 2>&1 || true
			fi
		fi
# --launch 时 --dir 只保证新会话的工作目录；守护进程可能恢复旧会话，
# 这里显式新建并切到本仓会话，避免活动 tab 停在别的目录。
if [ "$owned" -eq 1 ]; then
	key="$("$tern_bin" inspect 2>/dev/null | grep -oE '窗口 [0-9]+' | awk '{print $2}' | sort -u | while IFS= read -r k; do
		[ -n "$k" ] || continue
		printf '%s\n' "$before_windows" | grep -qx "$k" || printf '%s\n' "$k"
	done | tail -1)"
	if [ -n "$key" ]; then
		launch_key="$key"
		launch_session="e2e-github-$$"
		"$tern_bin" new session "$launch_session" --cwd "$repo_win" --window "$key" >/dev/null 2>&1 || true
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
			[ "$active" = "$expected" ] && break
			sleep 0.25
		done
		if [ "$active" != "$expected" ]; then
			echo "FAIL: --launch 会话未切到本仓（active=$active，expected=$expected）" >&2
			exit 2
		fi
	else
		echo "FAIL: 找不到新受控窗口的 window key" >&2
		exit 2
	fi
fi
