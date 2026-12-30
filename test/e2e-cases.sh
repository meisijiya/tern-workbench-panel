#!/usr/bin/env bash
# e2e 用例：由 test/e2e.sh 调用，拿到端口与路径后逐条跑。
#
# 断言方式：读回 tern ctl 的渲染树，检查文本在不在。
# 用选择器而不是坐标 —— 坐标随窗口大小变，选择器不会。
#
# 面板只开一次：重复开面板会让旧面板留在树上，点击命中的是旧面板，
# 断言就成了在测别的面板。各用例只做交互。
set -eu

port="${TERNS_E2E_PORT:?e2e.sh 未设 TERNS_E2E_PORT}"
repo="${TERNS_E2E_REPO:?e2e.sh 未设 TERNS_E2E_REPO}"
skill_pkg="${TERNS_E2E_SKILL_PKG:?e2e.sh 未设 TERNS_E2E_SKILL_PKG}"
tern_bin="${TERNS_BIN:?e2e.sh 未设 TERNS_BIN}"

PASS=0
FAIL=0
FAILED_NAMES=""

# 每次 ctl 都套超时：窗口崩了或卡死时立刻返回失败，
# 否则整段用例会无限等，跑不完就只能被外面切断 —— 一切断就留孤儿进程。
ctl() {
	timeout 10 "$tern_bin" ctl --control "$port" "$@"
}

# 跑一段场景（.sc 语法）
scen() {
	local file="$1"
	"$tern_bin" ctl --control "$port" --file "$file" >/dev/null 2>&1 || true
}

# 断言：树里有这段文本（窄面板的工作区 tab 会缩成短标签）
assert_has() {
	local needle="$1"
	local what="$2"
	local out alt=""
	out="$(ctl tree 2>/dev/null || true)"
	case "$needle" in
	任务板) alt="任务" ;;
	技能包) alt="包" ;;
	提示词) alt="提示" ;;
	esac
	if printf '%s' "$out" | grep -qF -- "$needle"; then
		return 0
	fi
	if [ -n "$alt" ] && printf '%s' "$out" | python -c '
import json, sys
want = sys.argv[1]
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(1)
if isinstance(d, dict):
    roots = d.get("tree") or d.get("nodes")
    if roots is None:
        roots = [d]
else:
    roots = d
stack = list(roots or [])
while stack:
    n = stack.pop(0)
    if not isinstance(n, dict):
        continue
    if n.get("text") == want:
        sys.exit(0)
    stack.extend(n.get("children") or [])
sys.exit(1)
' "$alt"; then
		return 0
	fi
	echo "  FAIL [$what] 没找到：$needle"
	return 1
}

# 点元素：按可见文字找元素，点它的中心（按钮、tab 与列表行都走这里）。
# 窄面板的工作区 tab 用短标签（任务/包/提示），这里按全名兼容。
click_text() {
	local want="$1"
	local coords
	coords="$(ctl tree 2>/dev/null | python -c '
import json, sys
want = sys.argv[1]
wants = [want]
if want == "任务板":
    wants.append("任务")
elif want == "技能包":
    wants.append("包")
elif want == "提示词":
    wants.append("提示")
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(1)
matches = []
stack = [(n, False) for n in (d.get("tree") or d.get("nodes") or [])]
while stack:
    n, in_overlay = stack.pop(0)
    cls = str(n.get("class") or "")
    ov = in_overlay or "sf-overlay" in cls.split()
    if n.get("text") in wants:
        r = n.get("rect")
        if r and r[2] > 0 and r[3] > 0:
            matches.append((ov, int(r[0] + r[2] / 2), int(r[1] + r[3] / 2)))
    for c in n.get("children") or []:
        stack.append((c, ov))
chosen = None
for item in matches:
    if item[0]:
        chosen = item
        break
if chosen is None and matches:
    chosen = matches[0]
if chosen is None:
    sys.exit(1)
print(chosen[1], chosen[2])
' "$want" 2>/dev/null || true)"
	if [ -z "$coords" ]; then
		echo "  FAIL 找不到可点元素：$want"
		return 1
	fi
	# shellcheck disable=SC2086
	ctl click $coords >/dev/null 2>&1 || true
	return 0
}

# 断言：树里没有这段文本
assert_lacks() {
	local needle="$1"
	local what="$2"
	local out
	out="$(ctl tree 2>/dev/null || true)"
	if printf '%s' "$out" | grep -qF -- "$needle"; then
		echo "  FAIL [$what] 不该出现：$needle"
		return 1
	fi
	return 0
}

# 点列表里的第 n 项：选择器与序号用空格分开（"选择器 序号"）。
# 地图列表按序号点 —— 地图标题会变，按序号更稳。
click_item() {
	local sel="$1"
	local nth="$2"
	local nodes coords
	nodes="$(ctl tree "$sel" 2>/dev/null || true)"
	coords="$(printf '%s' "$nodes" | python -c '
import json, sys
nth = int(sys.argv[1])
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(1)
nodes = d.get("nodes", [])
if nth > len(nodes):
    sys.exit(1)
r = nodes[nth - 1].get("rect")
if r:
    print(int(r[0] + r[2] / 2), int(r[1] + r[3] / 2))
    sys.exit(0)
sys.exit(1)
' "$nth" 2>/dev/null || true)"
	if [ -z "$coords" ]; then
		echo "  FAIL 点不到第 $nth 项（$sel）"
		return 1
	fi
	# shellcheck disable=SC2086
	ctl click $coords >/dev/null 2>&1 || true
	return 0
}

# 反复点列表项直到目标文本出现。
# 竞态来源有两个：① 视图切换后布局会变，取坐标与实际点击之间可能错位；
# ② 外部数据（gh 拉取）可能还没到，列表此刻是空的。
# 幂等做法：点一次，等一小会儿，目标没出现就再点一次，直到超时。
# 点法用选择器而非坐标 —— 平台自己定位元素，命中率高得多。
click_item_until() {
	local sel="$1"
	local nth="$2"
	local needle="$3"
	local timeout_ms="$4"
	local ticks=$(( timeout_ms / 500 ))
	while [ "$ticks" -gt 0 ]; do
		ctl click "$sel" >/dev/null 2>&1 || true
		local out
		out="$(ctl tree 2>/dev/null || true)"
		if printf '%s' "$out" | grep -qF -- "$needle"; then
			return 0
		fi
		ticks=$((ticks - 1))
		sleep 0.5
	done
	echo "  FAIL 点「$sel」后等不到：$needle"
	return 1
}

# 反复点按钮直到目标文本出现（点空了就是"点了没反应"，重试即可）。
click_until() {
	local want="$1"
	local needle="$2"
	local timeout_ms="$3"
	local ticks=$(( timeout_ms / 500 ))
	while [ "$ticks" -gt 0 ]; do
		if click_text "$want" >/dev/null 2>&1; then
			local out
			out="$(ctl tree 2>/dev/null || true)"
			if printf '%s' "$out" | grep -qF -- "$needle"; then
				return 0
			fi
		fi
		ticks=$((ticks - 1))
		sleep 0.5
	done
	echo "  FAIL 点「$want」后等不到：$needle"
	return 1
}

# 点第 n 个指定文字的按钮（1-based，按树顺序）。
click_text_nth() {
	local want="$1"
	local nth="$2"
	local nodes coords
	nodes="$(ctl tree '.sf-button' 2>/dev/null || true)"
	coords="$(printf '%s' "$nodes" | python -c '
import json, sys
want = sys.argv[1]
nth = int(sys.argv[2])
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(1)
count = 0
for n in d.get("nodes", []):
    if n.get("text") == want and n.get("rect"):
        count += 1
        if count == nth:
            r = n["rect"]
            print(int(r[0] + r[2] / 2), int(r[1] + r[3] / 2))
            sys.exit(0)
sys.exit(1)
' "$want" "$nth" 2>/dev/null || true)"
	if [ -z "$coords" ]; then
		echo "  FAIL 找不到第 $nth 个按钮：$want"
		return 1
	fi
	# shellcheck disable=SC2086
	ctl click $coords >/dev/null 2>&1 || true
	return 0
}

# 在技能页找到指定内置技能行并点击（自动滚动到可见区域）。
click_skill_row() {
	local name="$1"
	local box cx cy top height
	box="$(ctl tree '.wb-scroll' 2>/dev/null | python -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(1)
nodes = d.get("nodes", [])
if not nodes:
    sys.exit(1)
r = nodes[0]["rect"]
print(int(r[0] + r[2] / 2), int(r[1] + r[3] / 2), int(r[1]), int(r[3]))
' 2>/dev/null || true)"
	if [ -z "$box" ]; then
		echo "  FAIL 找不到技能滚动区"
		return 1
	fi
	# shellcheck disable=SC2086
	set -- $box
	cx="$1"; cy="$2"; top="$3"; height="$4"
	local ticks=0 target tx ty rawy
	while [ "$ticks" -lt 40 ]; do
		target="$(ctl tree '.sf-item' 2>/dev/null | python -c '
import json, sys
name = sys.argv[1]
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(1)
for n in d.get("nodes", []):
    t = n.get("text") or ""
    if t.startswith(name) and n.get("rect"):
        r = n["rect"]
        print(int(r[0] + r[2] / 2), int(r[1] + r[3] / 2), int(r[1]))
        sys.exit(0)
sys.exit(1)
' "$name" 2>/dev/null || true)"
		if [ -n "$target" ]; then
			# shellcheck disable=SC2086
			set -- $target
			tx="$1"; ty="$2"; rawy="$3"
			if [ "$rawy" -ge $((top + 8)) ] && [ "$rawy" -le $((top + height - 32)) ]; then
				# shellcheck disable=SC2086
				ctl click $tx $ty >/dev/null 2>&1 || true
				return 0
			fi
			ctl move "$cx" "$cy" >/dev/null 2>&1 || true
			if [ "$rawy" -gt $((top + height - 32)) ]; then
				ctl wheel 0 250 >/dev/null 2>&1 || true
			else
				ctl wheel 0 -250 >/dev/null 2>&1 || true
			fi
		else
			ctl move "$cx" "$cy" >/dev/null 2>&1 || true
			ctl wheel 0 250 >/dev/null 2>&1 || true
		fi
		sleep 0.3
		ticks=$((ticks + 1))
	done
	echo "  FAIL 找不到技能行：$name"
	return 1
}

# 反复按选择器点（ctl click 选择器）直到目标文本出现。
# ctl 的选择器点击点的是元素本身，命中与否受布局影响，点空了要重试。
click_sel_until() {
	local sel="$1"
	local needle="$2"
	local timeout_ms="$3"
	local ticks=$(( timeout_ms / 500 ))
	while [ "$ticks" -gt 0 ]; do
		ctl click "$sel" >/dev/null 2>&1 || true
		local out
		out="$(ctl tree 2>/dev/null || true)"
		if printf '%s' "$out" | grep -qF -- "$needle"; then
			return 0
		fi
		ticks=$((ticks - 1))
		sleep 0.5
	done
	echo "  FAIL 点「$sel」后等不到：$needle"
	return 1
}

# 等待某段文本出现（最多 timeout 毫秒）。
# 异步数据（gh 拉取、窗口回写）落盘时间不定，固定 sleep 会偶发失败 ——
# 等条件成立才是稳定的判据。
wait_for() {
	local needle="$1"
	local timeout_ms="$2"
	local ticks=$(( timeout_ms / 300 ))
	local blind=0
	while [ "$ticks" -gt 0 ]; do
		local out
		if out="$(ctl tree 2>/dev/null)" && [ -n "$out" ]; then
			blind=0
			if printf '%s' "$out" | grep -qF -- "$needle"; then
				return 0
			fi
		else
			# 连续读不到渲染树 = 窗口已经没了（GPU 崩、进程被杀）。
			# 这时再等下去毫无意义，还会把进程拖成孤儿。
			blind=$((blind + 1))
			if [ "$blind" -ge 5 ]; then
				echo "  FAIL 窗口失联（连续 5 次读不到渲染树），中止本轮"
				exit 2
			fi
		fi
		ticks=$((ticks - 1))
		sleep 0.3
	done
	echo "  FAIL 等不到：$needle"
	return 1
}

# 依赖不可用时跳过整个用例（不算失败）。
# GitHub GraphQL 有配额，e2e 连跑多次会触发限流 —— 那是环境问题不是产品缺陷。
skip=0
SKIPPED_NAMES=""

# 断言：底部动作条按钮占了几行（按 rect 的 y 去重）。窄面板下换行生效、按钮没被挤掉。
assert_toolbar_rows() {
	local want="$1"
	local out rows
	out="$(ctl tree '.sf-button' 2>/dev/null || true)"
	rows="$(printf '%s' "$out" | python -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    print(0)
    sys.exit(0)
ys = sorted({round(n["rect"][1]) for n in d.get("nodes", []) if n.get("rect") and n["rect"][2] > 0 and n["rect"][3] > 0})
rows = 0
last = None
for y in ys:
    # 同一行的按钮 y 可能有 1~2px 抖动，按容差归并，避免把一行数成两行
    if last is None or y - last > 3:
        rows += 1
        last = y
print(rows)
' 2>/dev/null || echo 0)"
	if [ "${rows:-0}" -ge "$want" ]; then
		return 0
	fi
	echo "  FAIL 底部动作条只有 ${rows:-0} 行，期望至少 $want 行（按钮被裁或没换行）"
	return 1
}

# 断言：第二个按钮在同一行、且紧挨在第一个按钮的右边（底部动作条顺序）。
assert_btn_right_of() {
	local left="$1"
	local right="$2"
	local out
	out="$(ctl tree '.sf-button' 2>/dev/null || true)"
	if printf '%s' "$out" | python -c '
import json, sys
left, right = sys.argv[1], sys.argv[2]
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(1)
rect = {}
for n in d.get("nodes", []):
    r = n.get("rect")
    if n.get("text") in (left, right) and r:
        rect.setdefault(n["text"], r)
a, b = rect.get(left), rect.get(right)
if not a or not b:
    sys.exit(1)
same_row = abs(a[1] - b[1]) <= 3
sys.exit(0 if same_row and b[0] > a[0] else 1)
' "$left" "$right" 2>/dev/null; then
		return 0
	fi
	echo "  FAIL 「$right」不在「$left」右边同一行"
	return 1
}

# 一个用例：名字 + 场景文件 + 断言序列
case_run() {
	local name="$1"
	local file="$2"
	shift 2
	echo "CASE $name"
	scen "$file"
	local ok=1
	# 每条用例开跑前数一遍面板：两个面板时按文字取坐标会命中另一个，
	# 表现为随机失败，不查清就查不出真因。
	local panels
	panels="$(ctl tree '.sf-button' 2>/dev/null | grep -o '"text": "刷新"' | wc -l | tr -d ' ')"
	if [ "${panels:-0}" -gt 1 ]; then
		echo "  FAIL 窗口里有 $panels 个面板，断言会串台"
		failed=$((failed + 1))
		continue
	fi
	local a
	local rest idx sel tmo needle
	local skipped=0
	for a in "$@"; do
		case "$a" in
		skip-if:*)
			# 前置依赖不可用时跳过本用例（不算失败）。
			# GitHub GraphQL 有配额，e2e 连跑多次会触发限流 —— 那是环境问题。
			needle="${a#skip-if:}"
			local out
			out="$(ctl tree 2>/dev/null || true)"
			if printf '%s' "$out" | grep -qF -- "$needle"; then
				echo "  (跳过原因：树上出现「$needle」）"
				skipped=1
				break
			fi
			;;
		skip-unless:*)
			# 树上没有所需内容时跳过本用例（例如当前仓库没有 wayfinder:map）。
			needle="${a#skip-unless:}"
			local out
			out="$(ctl tree 2>/dev/null || true)"
			if ! printf '%s' "$out" | grep -qF -- "$needle"; then
				echo "  (跳过原因：树上没有「$needle」）"
				skipped=1
				break
			fi
			;;
		has:*) assert_has "${a#has:}" "$name" || ok=0 ;;
		has-sel:*)
			rest="${a#has-sel:}"
			sel="${rest%%:*}"
			needle="${rest#*:}"
			local out
			out="$(ctl tree "$sel" 2>/dev/null || true)"
			if ! printf '%s' "$out" | grep -qF -- "$needle"; then
				echo "  FAIL [$name] 没找到（$sel）：$needle"
				ok=0
			fi
			;;
		adjacent:*)
			# 格式：adjacent:<左按钮>:<右按钮>
			rest="${a#adjacent:}"
			local lt="${rest%%:*}"
			assert_btn_right_of "$lt" "${rest#*:}" || ok=0
			;;
		toolbar-rows:*) assert_toolbar_rows "${a#toolbar-rows:}" || ok=0 ;;
		lacks:*) assert_lacks "${a#lacks:}" "$name" || ok=0 ;;
		click:*) click_text "${a#click:}" || ok=0 ;;
		click-once:*) click_text "${a#click-once:}" || ok=0 ;;
		click-nth:*)
			# 格式：click-nth:<按钮文字>:<序号>
			rest="${a#click-nth:}"
			nth="${rest##*:}"
			sel="${rest%:*}"
			click_text_nth "$sel" "$nth" || ok=0
			;;
		click-item:*)
			# 格式：click-item:<选择器>:<序号>
			rest="${a#click-item:}"
			idx="${rest##*:}"
			sel="${rest%:*}"
			click_item "$sel" "$idx" || ok=0
			;;
		wait:*) sleep "$((${a#wait:} / 1000))" ;;
		wait-for:*)
			rest="${a#wait-for:}"
			idx="${rest##*:}"
			sel="${rest%:*}"
			wait_for "$sel" "$idx" || ok=0
			;;
		wait-any:*)
			# 格式：wait-any:<文本1>|<文本2>|...:<超时毫秒>
			rest="${a#wait-any:}"
			idx="${rest##*:}"
			pats="${rest%:*}"
			any_ok=0
			any_ticks=$(( idx / 300 ))
			IFS='|' read -r -a pat_list <<< "$pats"
			while [ "$any_ticks" -gt 0 ]; do
				any_out="$(ctl tree 2>/dev/null || true)"
				for pat in "${pat_list[@]}"; do
					if printf '%s' "$any_out" | grep -qF -- "$pat"; then
						any_ok=1
						break
					fi
				done
				[ "$any_ok" -eq 1 ] && break
				any_ticks=$((any_ticks - 1))
				sleep 0.3
			done
			if [ "$any_ok" -ne 1 ]; then
				echo "  FAIL 等不到任一文本：$pats"
				ok=0
			fi
			;;
		click-until:*)
			# 格式：click-until:<选择器>:<序号>:<目标文本>:<超时毫秒>
			rest="${a#click-until:}"
			tmo="${rest##*:}"
			rest="${rest%:*}"
			needle="${rest##*:}"
			rest="${rest%:*}"
			idx="${rest##*:}"
			sel="${rest%:*}"
			click_item_until "$sel" "$idx" "$needle" "$tmo" || ok=0
			;;
		click-btn-until:*)
			# 格式：click-btn-until:<按钮文字>:<目标文本>:<超时毫秒>
			rest="${a#click-btn-until:}"
			tmo="${rest##*:}"
			rest="${rest%:*}"
			needle="${rest##*:}"
			sel="${rest%:*}"
			click_until "$sel" "$needle" "$tmo" || ok=0
			;;
		click-sel-until:*)
			# 格式：click-sel-until:<选择器>:<目标文本>:<超时毫秒>
			rest="${a#click-sel-until:}"
			tmo="${rest##*:}"
			rest="${rest%:*}"
			needle="${rest##*:}"
			sel="${rest%:*}"
			click_sel_until "$sel" "$needle" "$tmo" || ok=0
			;;
		*) echo "  FAIL [$name] 未知断言：$a"; ok=0 ;;
		esac
	done
	if [ "$skipped" -eq 1 ]; then
		skip=$((skip + 1))
		SKIPPED_NAMES="$SKIPPED_NAMES$name
"
		echo "  SKIP $name（前置依赖不可用）"
		return 0
	fi
	if [ "$ok" -eq 1 ]; then
		PASS=$((PASS + 1))
		echo "  PASS $name"
	else
		FAIL=$((FAIL + 1))
		FAILED_NAMES="$FAILED_NAMES$name
"
	fi
}

TMP="$(mktemp -d)"
created_test_link=0
home_win="${USERPROFILE:-$HOME}"
dest_unix="$(cygpath -u "$home_win" 2>/dev/null || printf '%s' "$home_win")/.omp/agent/skills/control-ui"
dest_win="$(cygpath -w "$dest_unix" 2>/dev/null || printf '%s' "$dest_unix")"
vendor_unix="$repo/vendor/skills/control-ui"
vendor_win="$(cygpath -w "$vendor_unix" 2>/dev/null || printf '%s' "$vendor_unix")"
cleanup_test_link() {
	[ "$created_test_link" -eq 1 ] || return 0
	if [ "${OS:-}" = "Windows_NT" ] && command -v powershell.exe >/dev/null 2>&1; then
		TWP_TEST_DEST="$dest_win" TWP_TEST_EXPECT="$vendor_win" powershell.exe -NoProfile -NonInteractive -Command '
$ErrorActionPreference="Stop"
try {
  $p=$env:TWP_TEST_DEST; $want=$env:TWP_TEST_EXPECT
  $item=Get-Item -LiteralPath $p -Force -ErrorAction Stop
  $lt=$item.LinkType
  if($lt -ne "Junction" -and $lt -ne "SymbolicLink"){ exit 1 }
  $t=$item.Target; if($t -is [array]){ $t=$t[0] }
  $raw=[string]$t
  if($raw.StartsWith("\\?\UNC\")){ $raw="\\" + $raw.Substring(8) }
  elseif($raw.StartsWith("\\?\")){ $raw=$raw.Substring(4) }
  $norm=($raw -replace "\\","/").TrimEnd("/").ToLowerInvariant()
  $rawW=[string]$want
  if($rawW.StartsWith("\\?\UNC\")){ $rawW="\\" + $rawW.Substring(8) }
  elseif($rawW.StartsWith("\\?\")){ $rawW=$rawW.Substring(4) }
  $normW=($rawW -replace "\\","/").TrimEnd("/").ToLowerInvariant()
  if($norm -ne $normW){ exit 1 }
  if($item.PSIsContainer){ [System.IO.Directory]::Delete($p, $false) } else { [System.IO.File]::Delete($p) }
} catch { exit 1 }
' >/dev/null 2>&1 || true
	else
		if [ -L "$dest_unix" ] && [ "$(readlink "$dest_unix")" = "$vendor_unix" ]; then
			unlink "$dest_unix" >/dev/null 2>&1 || true
		fi
	fi
	created_test_link=0
}
cleanup_all() {
	cleanup_test_link
	rm -rf "$TMP"
}
trap cleanup_all EXIT INT TERM HUP

# 空场景：只做断言不动作
: > "$TMP/noop.sc"

# ---------------------------------------------------------------- 准备 ----
# 面板只开一次。窗口可能被复用，里面已经开着面板了 —— 那就别叠第二个：
# 每个 panel 都是一块真 UI，叠起来 GPU 与内存一路涨。
# 判据用底部动作条按钮（面板的标志性控件），别用说明文字：文案会改，按钮不会消失。
# 一个窗口里同时开着两个面板时，按文字取坐标会命中另一个面板的按钮，
# 断言就全落在错的树上。先数一遍，多了就让人先关掉。
panels="$(ctl tree '.sf-button' 2>/dev/null | grep -o '"text": "刷新"' | wc -l | tr -d ' ')"
if [ "${panels:-0}" -gt 1 ]; then
	echo "FAIL 窗口里有 $panels 个面板，先关掉多余的再跑（tern ctl quit 后重开一个窗口）" >&2
	exit 2
fi
if [ "${panels:-0}" -eq 1 ]; then
	echo "e2e: 复用已开的面板"
else
	# 不能用 palette + return 开面板：调色板第一条是最近提交（Git 面板那条），
	# 敲回车打开的是内置 Git 面板，断言就全落在错的面板上。走插件动作精确打开。
	cat > "$TMP/open.sc" <<EOF
plugins run plugin.tern-workbench-panel.panel
wait 10000
EOF
	scen "$TMP/open.sc"
fi

# ---------------------------------------------------------------- 用例 ----

# 1. 面板能打开，技能按泳道列出
case_run "面板打开并列出技能" "$TMP/noop.sc" \
	"click-btn-until:技能:ask-matt:20000" \
	"wait-for:ask-matt:20000" \
	"has:ask-matt" \
	"has:to-spec" \
	"has:tdd" \
	"has:code-review" \
	"has:技能"

# 2. 泳道分组出现在 detail 列
case_run "技能按泳道分组" "$TMP/noop.sc" \
	"has-sel:.sf-card:入口与诊断" \
	"has-sel:.sf-card:规划与对齐" \
	"has-sel:.sf-card:实施" \
	"has-sel:.sf-card:验证与审查" \
	"has-sel:.sf-card:交付与集成" \
	"has-sel:.sf-card:复盘与治理" \
	"has:开发流程" \
	"has:场景"

case_run "技能场景轴" "$TMP/noop.sc" \
	"click-btn-until:场景:前端与界面:15000" \
	"has-sel:.sf-card:规划与调研" \
	"has-sel:.sf-card:前端与界面" \
	"has-sel:.sf-card:后端与数据" \
	"has-sel:.sf-card:测试与排错" \
	"has-sel:.sf-card:审查与交付" \
	"has-sel:.sf-card:文档与办公" \
	"has-sel:.sf-card:工程治理" \
	"click-btn-until:开发流程:入口与诊断:15000"

# 3. 底部动作条按钮齐全（鼠标可操作）
case_run "底部动作条按钮齐全" "$TMP/noop.sc" \
	"has:技能" \
	"has:任务板" \
	"has:刷新" \
	"has:换仓库"

# 4. 点技能行开二级页看原文（frontmatter 不应出现在正文里）
cat > "$TMP/open_doc.sc" <<EOF
wait 100
EOF
case_run "点技能行开技能详情二级页" "$TMP/open_doc.sc" \
	"click-sel-until:.sf-item:sf-md:20000" \
	"has:技能详情" \
	"click-btn-until:关闭:技能:15000"

# 5. 切到任务板：地图卡片与统一列表
cat > "$TMP/board.sc" <<EOF
wait 100
EOF
# 等「地图」出现再断言：数据是异步拉的，先断言会撞上「正在拉取」。
# 点「任务板」是幂等的视图切换，重试安全。
case_run "切到任务板" "$TMP/board.sc" \
	"click-btn-until:任务板:可接:20000" \
	"skip-unless:地图" \
	"has:地图" \
	"has:可接" \
	"has:全部"

# 6. 点地图行进地图详情：迷雾 / 范围外 / 进度
cat > "$TMP/map.sc" <<EOF
wait 100
EOF
case_run "地图详情视图" "$TMP/map.sc" \
	"click-btn-until:任务板:可接:20000" \
	"skip-unless:地图" \
	"click-btn-until:wayfinder:map:清除标签:20000" \
	"click-until:.sf-item:1:地图进度:20000" \
	"has:地图详情" \
	"click-btn-until:关闭:技能:15000"

# 6b. 票行单击直接进详情。
cat > "$TMP/ticket_row.sc" <<EOF
wait 100
EOF
case_run "票行单击进详情" "$TMP/ticket_row.sc" \
	"click-btn-until:任务板:可接:20000" \
	"click-until:.sf-item:1:打开 GitHub:20000" \
	"wait-for:评论:15000" \
	"has:评论" \
	"click-btn-until:关闭:技能:15000"

# 6c. 排序切换：默认降序，点一下变升序
cat > "$TMP/sort.sc" <<EOF
wait 100
EOF
case_run "任务板排序切换" "$TMP/sort.sc" \
	"click-btn-until:任务板:降序:20000" \
	"has:降序" \
	"click-btn-until:降序:升序:15000"

# 7. 技能视图有注入按钮（鼠标入口）
# 用例之间共享同一个面板，所以先切回技能视图。
cat > "$TMP/back_skills.sc" <<EOF
wait 100
EOF
case_run "技能注入有鼠标入口" "$TMP/back_skills.sc" \
	"click-btn-until:技能:ask-matt:15000" \
	"has:注入技能"

# 8. 注入后提示从"填入中"变成结果（结果回写通道）
# 断言"不再是填入中"而不是断言具体成功失败 —— 测试环境里可能没有邻近 agent，
# 成功与否取决于环境，回写通道本身才是被测对象。
cat > "$TMP/inject.sc" <<EOF
wait 100
EOF
case_run "注入结果回写" "$TMP/inject.sc" \
	"click-sel-until:.sf-item:sf-md:20000" \
	"click-btn-until:注入技能:填入中:10000" \
	"wait-any:已填入|未填入|填入失败:40000" \
	"lacks:填入中" \
	"click-btn-until:关闭:技能:15000"

# 9. 「刷新」按钮从 GitHub 全量重拉数据（它的动作名与窗口戳宿主用的 refresh 刻意分开）
cat > "$TMP/reload.sc" <<EOF
wait 100
EOF
# 断言只到「已全量刷新」为止 —— 不再要求有票：
# 配额不足时刷新会拉取失败，分组自然是空的，那是有意跳过而非缺陷。
case_run "刷新按钮重新拉数据" "$TMP/reload.sc" \
	"click-btn-until:任务板:可接:20000" \
	"skip-if:没有 wayfinder:map 地图" \
	"click-once:刷新" \
	"wait-for:已全量刷新:20000"

# 10. 面板变窄时底部动作条折行：按钮不许被裁掉（裁掉就是点不到）
cat > "$TMP/narrow.sc" <<EOF
wait 100
resize-pane left
resize-pane left
resize-pane left
resize-pane left
resize-pane left
resize-pane left
wait 500
EOF
case_run "窄面板底部动作条折行不丢按钮" "$TMP/narrow.sc" \
	"click-btn-until:任务板:可接:20000" \
	"toolbar-rows:2" \
	"has:换仓库" \
	"has:问下一步" \
	"has:前端" \
	"has:刷新"

# 10b. 把面板宽度复原：窄屏拖不回，后面用例（尤其相邻断言）会跟着抖。
cat > "$TMP/wide.sc" <<EOF
resize-pane right
resize-pane right
resize-pane right
resize-pane right
resize-pane right
resize-pane right
wait 500
EOF
case_run "面板宽度复原" "$TMP/wide.sc" \
	"has:刷新"

# 11. 收尾：常驻按钮能注入一条完整正文（消息从「填入中」走到结果）
cat > "$TMP/wrapup.sc" <<EOF
wait 100
EOF
case_run "收尾注入有鼠标入口" "$TMP/wrapup.sc" \
	"click-btn-until:任务板:可接:20000" \
	"skip-if:没识别到跟踪器" \
	"click-btn-until:收尾:待注入确认:15000" \
	"has:注入" \
	"has:发送" \
	"has:复制正文" \
	"click-btn-until:注入:填入:20000" \
	"lacks:待注入确认"

# 11b. 总览：常驻按钮叫出待注入卡并能注入
cat > "$TMP/overview.sc" <<EOF
wait 100
EOF
case_run "总览注入有鼠标入口" "$TMP/overview.sc" \
	"click-btn-until:任务板:可接:20000" \
	"skip-if:没识别到跟踪器" \
	"click-btn-until:总览:待注入确认:15000" \
	"has:复制正文" \
	"click-btn-until:注入:填入:20000" \
	"lacks:待注入确认"

# 12. 技能包视图：七套外部包的卡在，且有自己的刷新按钮
cat > "$TMP/packs.sc" <<EOF
wait 100
EOF
case_run "技能包视图列出七套外部包，刷新按钮能点" "$TMP/packs.sc" \
	"click-btn-until:技能包:外部技能包:15000" \
	"has:Matt 与单技能包探测本机安装，其余随插件内置，默认未启用" \
	"has:mattpocock 技能组" \
	"has:土豆姐技能合集" \
	"has:oil-dev 工程治理技能组" \
	"has:oil-skill-creator" \
	"has:answer-me-with-html" \
	"has:find-skills" \
	"has:taste-skill" \
	"has:vibehub" \
	"has:随插件内置" \
	"has:全部启用" \
	"has:全部停用" \
	"has:刷新版本" \
	"click-btn-until:刷新版本:版本检查:15000"

# 12a2. 内置技能包详情：随插件内置、无安装指引、无复制安装按钮
case_run "内置技能包详情随插件内置且无安装指引" "$TMP/noop.sc" \
	"click-btn-until:技能包:随插件内置:15000" \
	"click-nth:查看详情:2" \
	"wait-for:内置技能:10000" \
	"has:随插件内置" \
	"has:3f7f415a493a" \
	"has:启用本组" \
	"has:停用本组" \
	"lacks:安装指引" \
	"lacks:复制安装" \
	"click-btn-until:关闭:技能:15000"

# 12a. 底部状态按钮：数据时刻、配额与提示收进二级页
cat > "$TMP/status.sc" <<EOF
wait 100
EOF
case_run "底部状态按钮打开面板状态" "$TMP/status.sc" \
	"click-btn-until:状态:面板状态:10000" \
	"has:数据时刻" \
	"click-btn-until:关闭:技能:15000"

# 12b. 「前端」入口：三条路线卡、注入与收起
# 用受控窗口所在仓库（本仓，GitHub 后端）—— 三条路线都可用，只看能否注入。
cat > "$TMP/frontend.sc" <<EOF
wait 100
EOF
# 路线卡只验渲染与相邻位置：点进待注入那一步由「收尾注入」用例覆盖，
# 这里再点一次会撞上任务板刷新引起的重排（坐标取到即失效）。
case_run "前端入口三条路线" "$TMP/frontend.sc" \
	"click-btn-until:任务板:可接:20000" \
	"adjacent:新增需求:前端" \
	"click-btn-until:前端:新建设计:15000" \
	"has:设计迭代" \
	"has:只解释术语" \
	"click-btn-until:选这条:待注入确认:15000"

# 13. 内置技能启用/停用：只在目标不存在时执行，避免碰用户已有同名副本
if [ -e "$dest_unix" ] || [ -L "$dest_unix" ]; then
	echo "CASE 内置技能启用停用"
	echo "  SKIP 目标已存在：$dest_unix"
	skip=$((skip + 1))
	SKIPPED_NAMES="${SKIPPED_NAMES}内置技能启用停用
"
else
	echo "CASE 内置技能启用停用"
	enable_ok=1
	click_text "关闭" >/dev/null 2>&1 || true
	sleep 0.3
	click_until "技能" "ask-matt" 20000 || enable_ok=0
	if [ "$enable_ok" -eq 1 ]; then
		click_skill_row "control-ui" || enable_ok=0
	fi
	wait_for "技能详情" 10000 || enable_ok=0
	assert_has "随插件内置" "内置技能启用停用" || enable_ok=0
	assert_has "启用技能" "内置技能启用停用" || enable_ok=0
	created_test_link=1
	click_text "启用技能" || enable_ok=0
	wait_for "已启用技能：control-ui" 20000 || enable_ok=0
	link_ok=1
	if [ "${OS:-}" = "Windows_NT" ] && command -v powershell.exe >/dev/null 2>&1; then
		TWP_TEST_DEST="$dest_win" TWP_TEST_EXPECT="$vendor_win" powershell.exe -NoProfile -NonInteractive -Command '
$ErrorActionPreference="Stop"
try {
  $p=$env:TWP_TEST_DEST; $want=$env:TWP_TEST_EXPECT
  $item=Get-Item -LiteralPath $p -Force -ErrorAction Stop
  $lt=$item.LinkType
  if($lt -ne "Junction" -and $lt -ne "SymbolicLink"){ exit 1 }
  $t=$item.Target; if($t -is [array]){ $t=$t[0] }
  $raw=[string]$t
  if($raw.StartsWith("\\?\UNC\")){ $raw="\\" + $raw.Substring(8) }
  elseif($raw.StartsWith("\\?\")){ $raw=$raw.Substring(4) }
  $norm=($raw -replace "\\","/").TrimEnd("/").ToLowerInvariant()
  $rawW=[string]$want
  if($rawW.StartsWith("\\?\UNC\")){ $rawW="\\" + $rawW.Substring(8) }
  elseif($rawW.StartsWith("\\?\")){ $rawW=$rawW.Substring(4) }
  $normW=($rawW -replace "\\","/").TrimEnd("/").ToLowerInvariant()
  if($norm -ne $normW){ exit 1 }
} catch { exit 1 }
' >/dev/null 2>&1 || link_ok=0
	else
		if [ ! -L "$dest_unix" ] || [ "$(readlink "$dest_unix")" != "$vendor_unix" ]; then link_ok=0; fi
	fi
	if [ "$link_ok" -ne 1 ]; then echo "  FAIL 链接不是指向当前 vendor 源"; enable_ok=0; fi
	if command -v omp >/dev/null 2>&1; then
		if ! omp render-system 2>/dev/null | grep -qF "control-ui"; then
			echo "  FAIL omp render-system 输出不含 control-ui"
			enable_ok=0
		fi
	else
		echo "  FAIL 找不到 omp（无法验证 render-system）"
		enable_ok=0
	fi
	click_text "停用技能" || enable_ok=0
	wait_for "已停用技能：control-ui" 20000 || enable_ok=0
	if [ -e "$dest_unix" ] || [ -L "$dest_unix" ]; then
		echo "  FAIL 停用后目标仍存在：$dest_unix"
		enable_ok=0
	fi
	if [ ! -f "$vendor_unix/SKILL.md" ]; then
		echo "  FAIL vendor 源不完整"
		enable_ok=0
	fi
	created_test_link=0
	click_text "关闭" >/dev/null 2>&1 || true
	if [ "$enable_ok" -eq 1 ]; then
		PASS=$((PASS + 1))
		echo "  PASS 内置技能启用停用"
	else
		FAIL=$((FAIL + 1))
		FAILED_NAMES="${FAILED_NAMES}内置技能启用停用
"
	fi
fi

# ---------------------------------------------------------------- 汇总 ----

echo
echo "e2e: passed=$PASS failed=$FAIL skipped=$skip"
if [ "$FAIL" -gt 0 ]; then
	echo "$FAILED_NAMES" | while IFS= read -r n; do
		if [ -n "$n" ]; then echo "  FAILED: $n"; fi
	done
	exit 1
fi
# 全部跳过 = 依赖不可用（如 GitHub 配额耗尽），不是"通过"。
# 退出码 2 = 环境故障主导，让流水线知道这一轮什么都没验到。
if [ "$PASS" -eq 0 ]; then
	echo "e2e: 全部用例被跳过 —— 依赖不可用，本轮未验证到任何东西"
	exit 2
fi
if [ "$skip" -gt 0 ]; then
	echo "$SKIPPED_NAMES" | while IFS= read -r n; do
		if [ -n "$n" ]; then echo "  SKIPPED: $n"; fi
	done
fi
exit 0
