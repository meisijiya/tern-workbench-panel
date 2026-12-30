#!/usr/bin/env bash
# 本地后端 e2e 用例：由 test/e2e-local.sh 调用（窗口已落在夹具仓库上）。
set -eu

port="${TERNS_E2E_PORT:?e2e-local.sh 未设 TERNS_E2E_PORT}"
fixture="${TERNS_E2E_FIXTURE:?e2e-local.sh 未设 TERNS_E2E_FIXTURE}"
tern_bin="${TERNS_BIN:?e2e-local.sh 未设 TERNS_BIN}"

PASS=0
FAIL=0
FAILED=""

ctl() { timeout 10 "$tern_bin" ctl --control "$port" "$@"; }
scen() { "$tern_bin" ctl --control "$port" --file "$1" >/dev/null 2>&1 || true; }

tree() {
	ctl tree 2>/dev/null | python -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(0)
roots = d.get("tree") or d.get("nodes") or []
parents = {}
def index(n, p):
    if isinstance(n, dict):
        parents[id(n)] = p
        for c in n.get("children") or []:
            index(c, n)
    elif isinstance(n, list):
        for c in n:
            index(c, p)
index(roots, None)
def find_panel(n):
    if isinstance(n, dict):
        cls = (n.get("class") or "").split()
        if "wb-scroll" in cls:
            return n
        for c in n.get("children") or []:
            hit = find_panel(c)
            if hit:
                return hit
    elif isinstance(n, list):
        for c in n:
            hit = find_panel(c)
            if hit:
                return hit
    return None
panel = find_panel(roots)
if panel is None:
    json.dump(d, sys.stdout, ensure_ascii=False)
    sys.exit(0)
cur = panel
pane = panel
while cur is not None:
    pane = cur
    if cur.get("tag") == "section":
        break
    cur = parents.get(id(cur))
json.dump({"tree": [pane]}, sys.stdout, ensure_ascii=False)
' || true
}

kv_action_seq() {
	if [ -f "$kv" ]; then
		python -c '
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
print(int((d.get("wb_action") or {}).get("seq") or 0))
' "$kv" 2>/dev/null || echo 0
	else
		echo 0
	fi
}

wait_open_doc() {
	local rel="$1"
	local ticks=$(( ${2:-8000} / 300 ))
	while [ "$ticks" -gt 0 ]; do
		if [ -f "$kv" ]; then
			if python -c '
import json, sys
p, rel, min_seq = sys.argv[1], sys.argv[2], int(sys.argv[3])
d = json.load(open(p, encoding="utf-8"))
a = d.get("wb_action") or {}
r = d.get("wb_inject_result") or {}
ok = a.get("kind") == "open-doc" and int(a.get("seq") or 0) > min_seq and r.get("seq") == a.get("seq") and r.get("ok") is True and r.get("name") == rel
sys.exit(0 if ok else 1)
' "$kv" "$rel" "${doc_seq_before:-0}" 2>/dev/null; then
				return 0
			fi
		fi
		ticks=$((ticks - 1))
		sleep 0.3
	done
	echo "  FAIL 等不到打开文档回执：$rel"
	return 1
}

assert_has() {
	if tree | grep -qF -- "$1"; then
		return 0
	fi
	echo "  FAIL 没找到：$1"
	return 1
}

assert_lacks() {
	if tree | grep -qF -- "$1"; then
		echo "  FAIL 不该出现：$1"
		return 1
	fi
	return 0
}

wait_not_for() {
	local needle="$1"
	local ticks=$(( ${2:-10000} / 300 ))
	while [ "$ticks" -gt 0 ]; do
		if ! tree | grep -qF -- "$needle"; then
			return 0
		fi
		ticks=$((ticks - 1))
		sleep 0.3
	done
	echo "  FAIL 还在：$needle"
	return 1
}

wait_for() {
	local needle="$1"
	local ticks=$(( ${2:-20000} / 300 ))
	local blind=0
	while [ "$ticks" -gt 0 ]; do
		local out
		if out="$(tree)" && [ -n "$out" ]; then
			blind=0
			printf '%s' "$out" | grep -qF -- "$needle" && return 0
		else
			blind=$((blind + 1))
			if [ "$blind" -ge 5 ]; then
				echo "  FAIL 窗口失联，中止"
				exit 2
			fi
		fi
		ticks=$((ticks - 1))
		sleep 0.3
	done
	echo "  FAIL 等不到：$needle"
	return 1
}

# 按可见文字点元素（按钮与列表行都用它）：先取 rect，再按中心点。
click_text() {
	local want="$1"
	local coords
	coords="$(tree | python -c '
import json, sys
want = sys.argv[1]
wants = [want]
if want == "任务板":
    wants.append("任务")
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(1)
stack = list(d.get("tree") or d.get("nodes") or [])
while stack:
    n = stack.pop(0)
    if n.get("text") in wants:
        r = n.get("rect")
        if r and r[2] > 0 and r[3] > 0:
            print(int(r[0] + r[2] / 2), int(r[1] + r[3] / 2))
            sys.exit(0)
    stack.extend(n.get("children") or [])
sys.exit(1)
' "$want" 2>/dev/null || true)"
	if [ -z "$coords" ]; then
		echo "  FAIL 找不到可点元素：$want"
		return 1
	fi
	# shellcheck disable=SC2086
	ctl click $coords >/dev/null 2>&1 || true
	return 0
}

run_case() {
	local name="$1"
	shift
	echo "CASE $name"
	local ok=1
	for a in "$@"; do
		case "$a" in
		has:*) assert_has "${a#has:}" || ok=0 ;;
		has-sel:*)
			rest="${a#has-sel:}"
			sel="${rest%%:*}"
			needle="${rest#*:}"
			out="$(ctl tree "$sel" 2>/dev/null || true)"
			if ! printf '%s' "$out" | grep -qF -- "$needle"; then
				echo "  FAIL 没找到（$sel）：$needle"
				ok=0
			fi
			;;
		lacks:*) assert_lacks "${a#lacks:}" || ok=0 ;;
		lacks-wait:*) wait_not_for "${a#lacks-wait:}" || ok=0 ;;
		click:*) click_text "${a#click:}" || ok=0 ;;
		wait:*) sleep "$(awk "BEGIN { print ${a#wait:} / 1000 }")" ;;
		wait-for:*) wait_for "${a#wait-for:}" || ok=0 ;;
		wait-open-doc:*)
			rest="${a#wait-open-doc:}"
			idx="${rest##*:}"
			sel="${rest%:*}"
			wait_open_doc "$sel" "$idx" || ok=0
			;;
		esac
	done
	if [ "$ok" -eq 1 ]; then
		PASS=$((PASS + 1))
		echo "  PASS $name"
	else
		FAIL=$((FAIL + 1))
		FAILED="$FAILED$name
"
	fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
: > "$TMP/noop.sc"

# ---- 开面板 ----
if tree | grep -qF '刷新'; then
	echo "e2e-local: 复用已开的面板"
else
	cat > "$TMP/open.sc" <<EOF
palette "matt工作台"
wait 1500
key return
wait 8000
EOF
	scen "$TMP/open.sc"
fi

run_case "本地后端识别与依据来源" "$TMP/noop.sc" \
	"click:任务板" \
	"wait-for:本地 markdown" \
	"has:按约定文件"

run_case "统一列表与筛选条" "$TMP/noop.sc" \
	"wait-for:被阻塞" \
	"has:全部" \
	"has:Open" \
	"has:已关闭" \
	"has:可接" \
	"has:已认领" \
	"has:被阻塞" \
	"has:降序" \
	"has:alpha" \
	"has:第二张票" \
	"has:另一条线的第一张票"

run_case "票详情：全文 + 结构化状态 + 打开文档" "$TMP/noop.sc" \
	"click:第二张票" \
	"wait-for:验收二" \
	"has:已认领" \
	"has:.scratch/alpha/issues/02-second.md" \
	"has:打开文档" \
	"has:该文件 agent 也会写" \
	"lacks:作者"

# 票详情分块：验收标准、答案段、评论段各自单列。
# 单元测试覆盖渲染函数，这里覆盖真机上票文件确实按段分开显示。
# 上一个用例停在票详情里，先回任务板再点票。
run_case "票详情：验收标准、答案段、评论段各自单列" "$TMP/noop.sc" \
	"click:关闭" \
	"wait-for:可接" \
	"click:第二张票" \
	"wait-for:验收二" \
	"has:验收二" \
	"has:答案" \
	"has:走 B 方案" \
	"has:评论" \
	"has:补一句说明" \
	"lacks:正在取"

run_case "地图详情：迷雾与已决，不显示笔记" "$TMP/noop.sc" \
	"click:关闭" \
	"wait-for:可接" \
	"click:alpha" \
	"wait-for:迷雾" \
	"has:目的地" \
	"has:已有决策" \
	"has:先做第一张票" \
	"has:地图进度" \
	"has:可接 0" \
	"has:已认领 1" \
	"has:被阻塞 0" \
	"has:已关闭 1" \
	"lacks:笔记段不该出现"

run_case "刷新任务板后浮层不残留空白" "$TMP/noop.sc" \
	"click:刷新" \
	"wait-for:已刷新" \
	"wait:1500" \
	"lacks:从任务板点一张票" \
	"has:可接"

run_case "筛选已关闭与全部" "$TMP/noop.sc" \
	"wait-for:全部" \
	"click:已关闭" \
	"wait-for:第一张票" \
	"lacks-wait:第二张票" \
	"click:全部" \
	"wait-for:第二张票"

run_case "规格卡：单独成卡，点开是规格正文" "$TMP/noop.sc" \
	"wait-for:规格 · alpha" \
	"click:规格 · alpha" \
	"wait-for:目标：把 A 做完" \
	"has:.scratch/alpha/spec.md" \
	"has:打开文档"

# 注入正文：读插件 kv，不读剪贴板（Windows 上不可靠）。
kv="${TERNS_E2E_KV:-$LOCALAPPDATA/Tern/plugin-data/tern-workbench-panel/kv.json}"
inject_seq_before="$(kv_action_seq)"
run_case "盘问注入：仓库相对路径，无远端命令" "$TMP/noop.sc" \
	"click:关闭" \
	"wait-for:可接" \
	"click:第二张票" \
	"wait-for:盘问" \
	"click:盘问"

found=0
body=""
for _ in $(seq 1 20); do
	if [ -f "$kv" ]; then
		body="$(python -c '
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
a = d.get("wb_action") or d.get("action") or {}
if a.get("kind") == "inject" and int(a.get("seq") or 0) > int(sys.argv[2]):
    print(a.get("body") or "")
' "$kv" "$inject_seq_before" 2>/dev/null || true)"
		if printf '%s' "$body" | grep -qF '.scratch/alpha/issues/02-second.md' \
			&& ! printf '%s' "$body" | grep -qF 'gh issue view' \
			&& ! printf '%s' "$body" | grep -qF 'gh issue list'; then
			found=1
			break
		fi
	fi
	sleep 0.3
done
if [ "$found" -eq 1 ]; then
	PASS=$((PASS + 1))
	echo "  PASS 注入正文（kv）"
elif [ ! -f "$kv" ]; then
	echo "  SKIP 读不到插件 kv（$kv）"
else
	FAIL=$((FAIL + 1))
	FAILED="$FAILED注入正文（kv）
"
	echo "  FAIL 注入正文不含仓库相对路径或仍带远端命令"
fi

run_case "技能详情：底部固定栏按钮可点击" "$TMP/noop.sc" \
	"click:关闭" \
	"wait-for:可接" \
	"click:技能" \
	"wait-for:入口与诊断" \
	"click:ask-matt" \
	"wait-for:技能详情" \
	"has:sf-ov-foot" \
	"has:注入技能" \
	"click:关闭" \
	"lacks-wait:技能详情"

run_case "技能双轴切换" "$TMP/noop.sc" \
	"click:技能" \
	"wait-for:入口与诊断" \
	"has:开发流程" \
	"click:场景" \
	"wait-for:前端与界面" \
	"has-sel:.sf-card:工程治理" \
	"click:开发流程" \
	"wait-for:入口与诊断"

doc_seq_before="$(kv_action_seq)"
run_case "打开文档：调出 tern 文档视图" "$TMP/noop.sc" \
	"click:任务板" \
	"wait-for:可接" \
	"click:第二张票" \
	"wait-for:打开文档" \
	"click:打开文档" \
	"wait-open-doc:.scratch/alpha/issues/02-second.md:8000"

echo
echo "e2e-local: PASS=$PASS FAIL=$FAIL"
if [ "$FAIL" -ne 0 ]; then
	printf 'failed cases:\n%s' "$FAILED" >&2
	exit 1
fi
if [ "$PASS" -eq 0 ]; then
	echo "e2e-local: 一个用例都没跑到（环境不可用）" >&2
	exit 2
fi
exit 0
