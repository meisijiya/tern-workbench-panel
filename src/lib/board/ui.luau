--!strict
-- 任务板视图：统一列表、地图详情、票详情及其辅助计算；状态读写由宿主传入。

local backend = require("../tracker/backend")
local boardfilter = require("../tracker/boardfilter")
local comments = require("../tracker/comments")
local overlay = require("../common/overlay")
local errors = require("../tracker/errors")
local sections = require("../tracker/sections")
local action_templates = require("../tracker/templates")
local timeline = require("../tracker/timeline")
local tracker = require("../tracker/tracker")
local autorefresh = require("./autorefresh")

local ui = tern.ui
local overlayPage = overlay.page
local closeButton = overlay.close
type Node = any
type State = any
type BlockCx = any

local M = {}
local deps: { sendAction: any? } = {}

local autoRefreshOptions: { any } = {}
for _, item in ipairs(autorefresh.OPTIONS) do
	table.insert(autoRefreshOptions, { value = tostring(item.sec), label = item.label })
end

function M.configure(d: { sendAction: any })
	deps.sendAction = d.sendAction
end

local function mdCwd(state: State): string?
	return state.root or state.localRoot
end

local function decodeJson(text: string): { any }?
	local ok, value = pcall(function()
		return tern.json.decode(text)
	end)
	if not ok or type(value) ~= "table" then
		return nil
	end
	return value
end

local function sendAction(
	state: State,
	cx: BlockCx,
	kind: string,
	body: string,
	name: string,
	extra: { [string]: any }?
): number
	if deps.sendAction == nil then
		state.message = "动作通道未就绪"
		return 0
	end
	return deps.sendAction(state, cx, kind, body, name, extra)
end

export type Row = {
	kind: "map" | "spec" | "ticket",
	id: string,
	map: tracker.Map?,
	ticket: tracker.Ticket?,
}

local function actionsFor(t: tracker.Ticket): { { kind: string, tpl: string, label: string, icon: string } }
	local out = {}
	if not t.type then
		return out
	end
	for _, tpl in ipairs(action_templates.TEMPLATES) do
		if tpl.id == t.type then
			table.insert(out, { kind = t.type, tpl = tpl.id, label = tpl.title, icon = "sparkle" })
		end
	end
	return out
end

--- 模板里 {repo} 的取值：GitHub 用 owner/repo，本地用仓库根路径。
local function repoLabel(state: State): string
	return state.repo or state.localRoot or "（先识别仓库）"
end

--- 给模板变量补上后端相关的句子与仓库标识。
local function templateVars(state: State, extra: { [string]: string }?): { [string]: string }
	local vars = action_templates.backendVars(state.backend, {})
	vars.backend = state.backend
	vars.repo = repoLabel(state)
	vars.root = state.root or repoLabel(state)
	for k, v in pairs(extra or {}) do
		vars[k] = v
	end
	return vars
end

-- 票类型 → 图标。tern 的图标集里没有 `ticket`，只能用现有名字；
-- wayfinder 的四类票各给一个形近的图标，好让行首能一眼分出类型。
local TYPE_ICON: { [string]: string } = {
	grilling = "message",
	prototype = "wrench",
	research = "search",
	task = "check",
}

--- 任务板顶部：数据源是哪个后端、依据从哪来、仓库是什么。
local function backendHint(state: State): string
	local source = if state.backendSource == "contract"
		then "按约定文件"
		elseif state.backendSource == "manual"
			then "按手动指定"
			elseif state.backendSource == "detected"
				then "按识别"
				else ""
	local parts: { string } = {}
	if source ~= "" then
		table.insert(parts, source)
	end
	if state.backendReason and state.backendReason ~= "" then
		table.insert(parts, state.backendReason)
	end
	return table.concat(parts, " · ")
end

--- 阻塞边显示：id 里带工作单元时只显示编号部分。
local function shortId(id: string): string
	return (string.match(id, "([^/]+)$")) or id
end

--- 本地后端的票文件/地图文件绝对路径（扫描结果给的是仓库相对路径）。
local function filePath(state: State, rel: string?): string?
	if not rel or not state.localRoot then
		return nil
	end
	return state.localRoot .. "/" .. rel
end

--- 票号显示：GitHub 用 #编号，本地用 `<工作单元>/<NN>`。
local function ticketLabel(state: State, t: tracker.Ticket): string
	if state.backend == "local" then
		return t.id
	end
	return "#" .. tostring(t.number)
end

local function shortDate(iso: string?): string?
	if iso == nil then
		return nil
	end
	local prefix = string.match(iso, "^(%d%d%d%d%-%d%d%-%d%d)")
	return prefix or iso
end

--- 所有出现过的标签名 → 色调；第一个有效颜色为准，无颜色的归 muted。
local function labelTones(state: State): { [string]: string }
	local tones: { [string]: string } = {}
	for _, m in ipairs(state.maps) do
		for name, color in pairs(m.labelColors or {}) do
			if tones[name] == nil then
				tones[name] = boardfilter.labelTone(color)
			end
		end
	end
	for _, t in ipairs(state.tickets) do
		for name, color in pairs(t.labelColors or {}) do
			if tones[name] == nil then
				tones[name] = boardfilter.labelTone(color)
			end
		end
	end
	for _, m in ipairs(state.maps) do
		for _, name in ipairs(m.labels or {}) do
			if tones[name] == nil then
				tones[name] = "muted"
			end
		end
	end
	for _, t in ipairs(state.tickets) do
		for _, name in ipairs(t.labels or {}) do
			if tones[name] == nil then
				tones[name] = "muted"
			end
		end
	end
	return tones
end

local function checklistNodes(checks: { any }): { Node }
	local nodes: { Node } = {}
	for _, c in ipairs(checks) do
		table.insert(nodes, ui.text({
			ui.span(if c.done then "☑ " else "☐ ", if c.done then "success" else "muted"),
			ui.span(c.text),
		}))
	end
	return nodes
end

local function ticketStatus(t: tracker.Ticket, byId: { [string]: tracker.Ticket }): { label: string, tone: string }
	if t.state ~= "OPEN" then
		return { label = "已关闭", tone = "muted" }
	end
	if tracker.isClaimed(t) then
		return { label = "已认领", tone = "info" }
	end
	if tracker.isBlocked(t, byId) then
		return { label = "被阻塞", tone = "warning" }
	end
	return { label = "可接", tone = "accent" }
end

local function mapProgressText(_state: State, m: tracker.Map): string
	local p = tracker.mapProgress(m.tickets)
	return string.format("%d%% · %d/%d", p.percent, p.closed, p.total)
end

local function specDetailText(state: State, specId: string): string
	for _, entry in ipairs(tracker.groupBySpec(state.tickets)) do
		if entry.spec.id == specId then
			local total = #entry.tickets
			local openCount = 0
			for _, kid in ipairs(entry.tickets) do
				if kid.state == "OPEN" then
					openCount += 1
				end
			end
			if total == 0 then
				return "未拆工单"
			elseif openCount == 0 then
				return string.format("%d 工单 · 已完成", total)
			end
			return string.format("%d 工单 · %d 未完成", total, openCount)
		end
	end
	return ""
end

local function rowState(row: Row): string
	if row.kind == "map" then
		local m = row.map
		return if m then m.state else "OPEN"
	end
	local t = row.ticket
	return if t then t.state else "OPEN"
end

local function rowLabels(row: Row): { string }
	if row.kind == "map" then
		local m = row.map
		return if m then (m.labels or {}) else {}
	end
	local t = row.ticket
	return if t then (t.labels or {}) else {}
end

local function rowCreatedAt(row: Row): string?
	if row.kind == "map" then
		local m = row.map
		return if m then m.createdAt else nil
	end
	local t = row.ticket
	return if t then t.createdAt else nil
end

local function rowNumber(row: Row): number
	if row.kind == "map" then
		local m = row.map
		return if m then m.number else 0
	end
	local t = row.ticket
	return if t then t.number else 0
end

function M.listRows(state: State): { Row }
	local rows: { Row } = {}
	for _, m in ipairs(state.maps) do
		table.insert(rows, { kind = "map", id = m.id, map = m, ticket = nil })
	end
	for _, t in ipairs(state.tickets) do
		table.insert(rows, {
			kind = if t.isSpec then "spec" else "ticket",
			id = t.id,
			map = nil,
			ticket = t,
		})
	end
	local filter = { state = state.filterState, queue = state.filterQueue, labels = state.filterLabels }
	local effectiveQueue = boardfilter.effectiveQueue(filter)
	local byId: { [string]: tracker.Ticket } = {}
	for _, t in ipairs(state.tickets) do
		byId[t.id] = t
	end
	local out: { Row } = {}
	for _, row in ipairs(rows) do
		local keep = true
		if not boardfilter.stateMatches(rowState(row), state.filterState) then
			keep = false
		end
		if keep and not boardfilter.matchesLabels(rowLabels(row), state.filterLabels) then
			keep = false
		end
		if keep and effectiveQueue ~= "all" then
			if row.kind ~= "ticket" or not row.ticket then
				keep = false
			elseif not boardfilter.matchesQueue(row.ticket, effectiveQueue, byId) then
				keep = false
			end
		end
		if keep then
			table.insert(out, row)
		end
	end
	local newest = state.sortNewest ~= false
	table.sort(out, function(a, b)
		local ca = rowCreatedAt(a)
		local cb = rowCreatedAt(b)
		if ca ~= nil and cb ~= nil and ca ~= cb then
			if newest then
				return ca > cb
			end
			return ca < cb
		end
		if ca == nil and cb ~= nil then
			return false
		end
		if ca ~= nil and cb == nil then
			return true
		end
		local na = rowNumber(a)
		local nb = rowNumber(b)
		if na ~= nb then
			return na < nb
		end
		return a.id < b.id
	end)
	return out
end

function M.findTicket(state: State, id: string): tracker.Ticket?
	for _, t in ipairs(state.tickets) do
		if t.id == id then
			return t
		end
	end
	for _, m in ipairs(state.maps) do
		for _, t in ipairs(m.tickets) do
			if t.id == id then
				return t
			end
		end
	end
	return nil
end

--- 二级页共用的页头：面包屑说明层级，徽标说明这是哪一级页面。
local function pageHeader(opts: {
	level: string,
	tone: string,
	title: string,
	breadcrumb: { string },
	meta: string?,
	backAct: string?,
	backLabel: string?,
}): Node
	local crumb: { any } = {}
	for i, part in ipairs(opts.breadcrumb) do
		if i > 1 then
			table.insert(crumb, ui.span("  ›  ", "muted"))
		end
		table.insert(crumb, ui.span(part, if i == #opts.breadcrumb then opts.tone else "muted"))
	end
	local top: { Node } = {}
	if opts.backAct then
		table.insert(top, ui.button(opts.backLabel or "返回", {
			icon = "back",
			size = "sm",
			variant = "quiet",
			tone = "muted",
			actions = { click = opts.backAct },
		}))
	end
	table.insert(top, ui.text(crumb))
	local main: { Node } = {
		ui.row(top),
		ui.row({
			ui.badge(opts.level, opts.tone),
			ui.text(ui.span(opts.title, "strong")),
		}),
	}
	if opts.meta and opts.meta ~= "" then
		table.insert(main, ui.text(ui.span(opts.meta, "muted")))
	end
	return ui.col(main)
end

--- 详情页的一节：图标 + 标题 + 可选计数 + 内容，统一层级。
local function sectionCard(icon: string, title: string, meta: string?, tone: string?, body: { Node }): Node
	local head: { any } = { ui.span(title, "strong") }
	if meta and meta ~= "" then
		table.insert(head, ui.span("  " .. meta, "muted"))
	end
	return ui.card(head, body, {
		icon = icon,
		tone = tone,
	})
end

--- 本地后端的票没有远端链接：复制与打开都落到仓库相对路径上。
local function ticketClip(state: State, t: tracker.Ticket): string
	local where = if state.backend == "local" then (t.path or "") else t.url
	return t.title .. "\n" .. where
end

--- 打开票：GitHub 开链接，本地 markdown 调文档视图。
local function openTicketTarget(state: State, cx: BlockCx, t: tracker.Ticket)
	if state.backend == "local" then
		local abs = filePath(state, t.path)
		if not abs then
			state.message = "这张票没有对应的本地文件"
			return
		end
		state.pendingSeq = sendAction(state, cx, "open-doc", abs, t.path or abs)
		state.pendingKind = "open-doc"
		state.message = "正在打开：" .. (t.path or abs)
		return
	end
	if t.url == "" then
		state.message = "这张票没有链接"
		return
	end
	cx:open(t.url)
end

--- 任务板里当前选中的地图。
local function selectedMap(state: State): tracker.Map?
	for _, m in ipairs(state.maps) do
		if m.id == state.mapSel then
			return m
		end
	end
	return state.maps[1]
end

local function hasLabel(list: { string }, name: string): boolean
	for _, l in ipairs(list) do
		if l == name then
			return true
		end
	end
	return false
end

local function boardFilterBar(state: State, tones: { [string]: string }): { Node }
	local out: { Node } = {}
	local filter = { state = state.filterState, queue = state.filterQueue, labels = state.filterLabels }
	local effectiveQueue = boardfilter.effectiveQueue(filter)
	local row1: { Node } = {}
	for _, item in ipairs({
		{ label = "全部", value = "all" },
		{ label = "Open", value = "open" },
		{ label = "已关闭", value = "closed" },
	}) do
		table.insert(row1, ui.button(item.label, {
			size = "sm",
			on = state.filterState == item.value,
			actions = { click = "filter-state:" .. item.value },
		}))
	end
	for _, item in ipairs({
		{ label = "全部", value = "all" },
		{ label = "可接", value = "claimable" },
		{ label = "已认领", value = "assigned" },
		{ label = "被阻塞", value = "blocked" },
	}) do
		local props: { [string]: any } = {
			size = "sm",
			on = effectiveQueue == item.value,
			actions = { click = "filter-queue:" .. item.value },
		}
		if state.filterState == "closed" then
			props.disabled = "已关闭票没有队列"
		end
		table.insert(row1, ui.button(item.label, props))
	end
	table.insert(row1, ui.button(if state.sortNewest then "降序" else "升序", {
		icon = "refresh",
		size = "sm",
		tone = "muted",
		actions = { click = "toggle-sort" },
	}))
	table.insert(out, ui.node("row", { gap = "sm", wrap = true }, row1))

	local names: { string } = {}
	for name in pairs(tones) do
		table.insert(names, name)
	end
	table.sort(names)
	if #names > 0 then
		local row2: { Node } = {}
		for _, name in ipairs(names) do
			table.insert(row2, ui.button(name, {
				size = "sm",
				on = hasLabel(state.filterLabels, name),
				tone = tones[name] or "muted",
				actions = { click = "filter-label:" .. name },
			}))
		end
		if #state.filterLabels > 0 then
			table.insert(row2, ui.button("清除标签", {
				size = "sm",
				variant = "quiet",
				actions = { click = "filter-labels-clear" },
			}))
		end
		table.insert(out, ui.node("row", { gap = "sm", wrap = true }, row2))
	end
	return out
end

local function boardView(state: State, cx: BlockCx): Node
	local main: { Node } = {}

	-- 已经有数据时刷新不清屏：清屏会让整块面板闪一下，
	-- 而焦点切换本来就可能每分钟触发一次刷新。空板才给占位。
	if state.loading and #state.tickets == 0 and #state.maps == 0 then
		table.insert(main, ui.text(ui.span("正在拉取…", "muted")))
		return ui.col(main)
	end
	if state.backend == "local" then
		table.insert(main, pageHeader({
			level = "任务板",
			tone = "info",
			title = state.localRoot or "本地仓库",
			breadcrumb = { "Matt 面板" },
			meta = "本地 markdown · " .. backendHint(state),
		}))
	elseif state.repo then
		local hint = backendHint(state)
		table.insert(main, pageHeader({
			level = "任务板",
			tone = "info",
			title = state.repo,
			breadcrumb = { "Matt 面板" },
			meta = (if state.repoManual then "手动指定 · 刷新仍用这个仓库" else "来自当前目录的 git remote")
				.. (if hint ~= "" then " · " .. hint else ""),
		}))
	end
	local autoRow: Node = ui.row({
		ui.node("select", {
			key = "auto-refresh",
			label = "自动刷新",
			variant = "quiet",
			size = "sm",
			value = tostring(state.autoRefreshSec or autorefresh.DEFAULT_SEC),
			options = autoRefreshOptions,
		}),
	})
	main[#main + 1] = autoRow
	-- 判不出后端：说清卡在哪，并给下一步。别把别的仓库的票画在这。
	if state.setupHint then
		table.insert(main, ui.text(ui.span("没识别到跟踪器", "warning")))
		table.insert(main, ui.text({
			ui.span("原因：", "muted"),
			ui.span(state.setupHint, "muted"),
		}))
		table.insert(main, ui.text(ui.span(
			"面板按仓库的跟踪器约定文件（" .. backend.CONTRACT_PATH .. "）判后端；没有就按 origin 与 .scratch 识别。"
				.. "先跑 /skill:setup-matt-pocock-skills 把跟踪器配好。", "muted"
		)))
		-- 手动指定只在 GitHub 侧有意义：后端由仓库契约决定，不是面板的选择。
		if state.backend ~= "local" then
			table.insert(main, ui.row({
				ui.button("手动指定 owner/repo", {
					icon = "repo",
					size = "sm",
					variant = "primary",
					actions = { click = "pick-repo" },
				}),
			}))
		end
	end

	-- 读不动的文件常驻显示：只报一次就消失，用户会把缺行当成「票没了」。
	if #state.scanErrors > 0 then
		local names: { string } = {}
		local onlyTickets = true
		for i, e in ipairs(state.scanErrors) do
			if string.find(e.path, "/issues/", 1, true) == nil then
				onlyTickets = false
			end
			if i > 8 then
				table.insert(names, string.format("…共 %d 个", #state.scanErrors))
				break
			end
			table.insert(names, e.path)
		end
		local what = if onlyTickets
			then string.format("%d 张票读不动：", #state.scanErrors)
			else string.format("%d 个文件读不动：", #state.scanErrors)
		table.insert(main, ui.text({
			ui.span(what, "warning"),
			ui.span(table.concat(names, "、"), "muted"),
		}))
	end

	-- 空仓库直接把「新增需求」按钮摆出来；有票时走工具条，二级选择都在浮层里。
	if #state.tickets == 0 and (state.repo or state.backend == "local") then
		table.insert(main, ui.row({
			ui.button("新增需求", {
				icon = "plus",
				size = "sm",
				variant = "primary",
				tone = "success",
				actions = { click = "new-demand" },
			}),
		}))
	end

	local tones = labelTones(state)

	if state.backend == "local" or state.repo ~= nil then
		for _, node in ipairs(boardFilterBar(state, tones)) do
			table.insert(main, node)
		end
	end

	local rows = M.listRows(state)
	local items: { any } = {}
	for _, row in ipairs(rows) do
		local labelSpans: { any } = {}
		local detailSpans: { any } = {}
		local icon = "check"
		local rowLabels: { string } = {}
		if row.kind == "map" and row.map then
			local m = row.map
			icon = "map"
			if state.backend == "local" then
				table.insert(labelSpans, ui.span((m.effort or "") .. " ", "muted"))
			else
				table.insert(labelSpans, ui.span("#" .. tostring(m.number) .. " ", "muted"))
			end
			table.insert(labelSpans, ui.span(m.title, "strong"))
			table.insert(detailSpans, ui.span(mapProgressText(state, m), "muted"))
			rowLabels = m.labels or {}
		elseif row.ticket then
			local t = row.ticket
			icon = if row.kind == "spec" then "file" else (TYPE_ICON[t.type] or "check")
			table.insert(labelSpans, ui.span(ticketLabel(state, t) .. " ", "muted"))
			table.insert(labelSpans, ui.span(t.title, "strong"))
			if row.kind == "spec" then
				table.insert(detailSpans, ui.span(specDetailText(state, t.id), "muted"))
			else
				local parts: { string } = {}
				if t.parent then
					table.insert(parts, "#" .. tostring(t.parent))
				end
				if #t.blockedBy > 0 then
					local nums: { string } = {}
					for _, n in ipairs(t.blockedBy) do
						table.insert(nums, "#" .. shortId(n))
					end
					table.insert(parts, "等 " .. table.concat(nums, ","))
				end
				if #t.assignees > 0 then
					table.insert(parts, "@" .. t.assignees[1])
				end
				if #parts > 0 then
					table.insert(detailSpans, ui.span(table.concat(parts, " · "), "muted"))
				end
			end
			rowLabels = t.labels or {}
		end
		for _, label in ipairs(rowLabels) do
			table.insert(detailSpans, ui.span("  " .. label, tones[label] or "muted"))
		end
		local closed = rowState(row) ~= "OPEN"
		local tone = if row.id == state.boardSel then
			"accent"
		elseif closed then
			"muted"
		else
			nil
		local item: { [string]: any } = {
			label = labelSpans,
			icon = icon,
			tone = tone,
		}
		if #detailSpans > 0 then
			item.detail = detailSpans
		end
		table.insert(items, item)
	end

	local filterActive = state.filterState ~= "all"
		or boardfilter.effectiveQueue({ state = state.filterState, queue = state.filterQueue, labels = state.filterLabels }) ~= "all"
		or #state.filterLabels > 0
	local emptyHint = if filterActive
		then "没有符合条件的条目"
		elseif state.backend == "local" then "没有 map.md · 跑 /skill:wayfinder 建一张"
		else "没有 wayfinder:map 地图 · 跑 /wayfinder 建一张"

	local list = ui.list(items)
	local listProps: { [string]: any } = list.p or {}
	listProps.key = "boardlist"
	listProps.selected = state.boardSel
	listProps.empty = ui.span(emptyHint, "muted")
	listProps.max = { lines = math.max(8, cx.rows - 28) }
	list.p = listProps
	local kids = list.c or {}
	for i, row in ipairs(rows) do
		local p: { [string]: any } = kids[i] and kids[i].p or {}
		p.key = row.id
		if kids[i] then
			kids[i].p = p
		end
	end
	table.insert(main, list)

	local effectiveQueue = boardfilter.effectiveQueue({ state = state.filterState, queue = state.filterQueue, labels = state.filterLabels })
	local closedRowsShown = state.filterState == "closed"
		or (state.filterState == "all" and effectiveQueue == "all")
	if closedRowsShown and state.backend == "github" and state.closedHasNext
		and not state.loading and #state.closedIssues < 500 then
		table.insert(main, ui.row({
			ui.button(
				(if state.closedLoading then "加载中…" else string.format("加载更多（已 %d 条）", #state.closedIssues)),
				{
					icon = "refresh",
					size = "sm",
					actions = { click = "load-more-closed" },
				}
			),
		}))
	end

	return ui.el("div", { class = "wb-board" }, { ui.col(main) })
end

--- 地图详情区：地图子票卡片、统计、迷雾与范围外。
local function mapView(state: State, cx: BlockCx): Node
	local m = selectedMap(state)
	if not m then
		return ui.text(ui.span("从任务板点一张地图", "muted"))
	end
	local main: { Node } = {}
	local localMode = state.backend == "local"
	local progText = mapProgressText(state, m)
	local meta = if localMode
		then string.format("%s · %s", m.path or "本地文件", progText)
		else string.format("#%d · %s", m.number, progText)
	local foot: { Node } = {}
	if localMode and m.path then
		table.insert(foot, ui.button("打开文档", {
			icon = "file",
			size = "sm",
			variant = "primary",
			tone = "info",
			actions = { click = "open-doc" },
		}))
	end
	table.insert(foot, closeButton())
	if not localMode then
		table.insert(main, ui.text(ui.link(m.url, m.url, "muted")))
	end
	if localMode and m.path then
		table.insert(main, ui.text(ui.span("该文件 agent 也会写：改完按 r 刷新。", "warning")))
	end

	-- 地图级前沿：该地图里未关闭、未阻塞、未认领的票。
	local mapFrontier = tracker.computeFrontier(m.tickets)
	local buckets = tracker.classify(m.tickets)
	table.insert(main, ui.row({
		ui.badge(string.format("可接 %d", #buckets.claimable), "accent"),
		ui.badge(string.format("已认领 %d", #buckets.assigned), "info"),
		ui.badge(string.format("被阻塞 %d", #buckets.blocked), "warning"),
		ui.badge(string.format("已关闭 %d", #buckets.closed), "muted"),
	}))
	local progress = tracker.mapProgress(m.tickets)
	table.insert(main, ui.progress(
		progress.percent / 100,
		ui.span(string.format("地图进度 %d%% · %d/%d", progress.percent, progress.closed, progress.total))
	))

	local byId: { [string]: tracker.Ticket } = {}
	for _, t in ipairs(state.tickets) do
		byId[t.id] = t
	end
	for _, t in ipairs(m.tickets) do
		byId[t.id] = t
	end
	local tones = labelTones(state)
	local ordered = tracker.sortByCreated(m.tickets, state.sortNewest)
	if #ordered == 0 then
		table.insert(main, ui.text(ui.span("这张地图还没有票", "muted")))
	else
		for _, t in ipairs(ordered) do
			local nodes: { Node } = {}
			local status = ticketStatus(t, byId)
			local chips: { Node } = { ui.badge(status.label, status.tone) }
			if t.type then
				table.insert(chips, ui.badge(t.type, "accent"))
			end
			for _, label in ipairs(t.labels) do
				table.insert(chips, ui.badge(label, tones[label] or "muted"))
			end
			table.insert(nodes, ui.row(chips))
			local summaryParts: { string } = {}
			if t.parent then
				table.insert(summaryParts, "#" .. tostring(t.parent))
			end
			for _, a in ipairs(t.assignees) do
				table.insert(summaryParts, "@" .. a)
			end
			if #t.blockedBy > 0 then
				local nums: { string } = {}
				for _, n in ipairs(t.blockedBy) do
					table.insert(nums, "#" .. shortId(n))
				end
				table.insert(summaryParts, "等 " .. table.concat(nums, ","))
			end
			if #summaryParts > 0 then
				table.insert(nodes, ui.text(ui.span(table.concat(summaryParts, " · "), "muted")))
			end
			local actionRow: { Node } = {}
			local tpl = action_templates.byTicketType(t.type)
			if tpl then
				table.insert(actionRow, ui.button(tpl.title, {
					icon = "sparkle",
					variant = "primary",
					tone = "accent",
					size = "sm",
					actions = { click = "ticket-template:" .. tpl.id .. ":" .. t.id },
				}))
			end
			table.insert(actionRow, ui.button("新会话", {
				icon = "send",
				size = "sm",
				actions = { click = "ticket-new-session:" .. t.id },
			}))
			table.insert(actionRow, ui.button("查看", {
				icon = "eye",
				size = "sm",
				tone = "muted",
				actions = { click = "open-ticket-row:" .. t.id },
			}))
			table.insert(actionRow, ui.button("复制", {
				icon = "copy",
				size = "sm",
				tone = "muted",
				actions = { click = "ticket-copy:" .. t.id },
			}))
			table.insert(actionRow, ui.button(if localMode then "打开文档" else "打开 GitHub", {
				icon = "link",
				size = "sm",
				tone = "info",
				actions = { click = "ticket-open:" .. t.id },
			}))
			table.insert(nodes, ui.row(actionRow))
			table.insert(main, ui.card(
				ui.span(ticketLabel(state, t) .. " " .. t.title, "strong"),
				nodes,
				{ icon = TYPE_ICON[t.type] or "check", key = "mticket-" .. t.id }
			))
		end
	end

	if #mapFrontier > 0 then
		local frontierNodes: { Node } = {}
		for _, t in ipairs(mapFrontier) do
			table.insert(frontierNodes, ui.text({
				ui.span("· ", "accent"),
				ui.span(t.title),
			}))
		end
		table.insert(main, sectionCard("help", "前沿", string.format("%d 张", #mapFrontier), "accent", frontierNodes))
	end

	-- 迷雾与范围外：地图正文里 wayfinder 的几节，只呈现不解析。
	if not m.bodyLoaded then
		local reason = m.bodyError or ""
		table.insert(main, ui.text(ui.span(
			if reason ~= "" then "地图正文没取到：" .. reason else "正在读地图正文…",
			if reason ~= "" then "warning" else "muted"
		)))
	end
	local cwd = mdCwd(state)
	if m.destination and m.destination ~= "" then
		table.insert(main, sectionCard("map", "目的地", nil, "accent", { ui.md(m.destination, { cwd = cwd }) }))
	end
	if m.fog and m.fog ~= "" then
		table.insert(main, sectionCard("help", "尚未明确（迷雾）", nil, "warning", { ui.md(m.fog, { cwd = cwd }) }))
	end
	if m.decisions and m.decisions ~= "" then
		table.insert(main, sectionCard("check", "已有决策", nil, "info", { ui.md(m.decisions, { cwd = cwd }) }))
	end
	if m.outOfScope and m.outOfScope ~= "" then
		table.insert(main, sectionCard("file", "范围外", nil, "muted", { ui.md(m.outOfScope, { cwd = cwd }) }))
	end

	return overlayPage(
		"board-map",
		"map",
		"地图详情",
		if localMode then (m.path or "本地文件") else meta,
		"lg",
		main,
		foot,
		false
	)
end

--- 用 REST 取一张票的正文。与时间线。
local function loadTicketBody(state: State, cx: BlockCx, t: tracker.Ticket)
	local repo = state.repo
	if not repo then
		state.ticketBodyLoading = nil
		state.timelineLoading = nil
		return
	end
	state.ticketBodyGen += 1
	local gen = state.ticketBodyGen
	state.ticketBodyLoading = t.number
	state.timelineLoading = t.number
	tern.process.run({
		"gh", "api",
		string.format("repos/%s/issues/%d", repo, t.number),
		"--jq",
		"{number: .number, title: .title, state: .state, url: .html_url, body: (.body // \"\"), comments: (.comments // 0), author: (.user.login // \"\"), createdAt: (.created_at // \"\"), updatedAt: (.updated_at // \"\"), stateReason: (.state_reason // \"\"), labels: [(.labels // [])[] | {name: .name, color: .color}], assignees: [(.assignees // [])[] | .login], milestone: (.milestone.title // \"\")}",
	}):next(function(result: any, _err: any, _cx: any)
		if gen ~= state.ticketBodyGen then
			return
		end
		state.ticketBodyLoading = nil
		if not state.ticket or state.ticket.number ~= t.number then
			return
		end
		if result ~= nil and result.status == 0 then
			local payload = decodeJson(tostring(result.stdout or ""))
			if payload == nil then
				state.ticketBody = nil
				state.ticketBodyError = "返回内容不是预期的 JSON"
				state.ticketCommentTotal = nil
				state.message = "取票正文失败：" .. state.ticketBodyError
			else
				state.ticketBody = if type(payload.body) == "string" then payload.body else ""
				state.ticketBodyError = nil
				local total = payload.comments
				state.ticketCommentTotal = if type(total) == "number" then total else nil
				local fresh = tracker.parseIssue(payload)
				if fresh then
					local function apply(dst: tracker.Ticket)
						dst.title = fresh.title
						dst.body = fresh.body
						dst.state = fresh.state
						dst.url = fresh.url
						dst.labels = fresh.labels
						dst.labelColors = fresh.labelColors
						dst.assignees = fresh.assignees
						dst.author = fresh.author
						dst.createdAt = fresh.createdAt
						dst.updatedAt = fresh.updatedAt
						dst.stateReason = fresh.stateReason
						dst.milestone = fresh.milestone
						if fresh.parent ~= nil then
							dst.parent = fresh.parent
						end
						if #fresh.blockedBy > 0 then
							dst.blockedBy = fresh.blockedBy
						end
						dst.type = fresh.type
						dst.isSpec = fresh.isSpec
					end
					apply(state.ticket)
					local ticketId = state.ticket.id
					for _, item in ipairs(state.tickets) do
						if item.id == ticketId then
							apply(item)
						end
					end
					for _, m in ipairs(state.maps) do
						for _, item in ipairs(m.tickets) do
							if item.id == ticketId then
								apply(item)
							end
						end
					end
				end
			end
		else
			state.ticketBody = nil
			local err = errors.describe(errors.fromRun(result))
			state.ticketBodyError = err
			state.ticketCommentTotal = nil
			state.message = "取票正文失败：" .. err
		end
		cx:render()
	end)
	tern.process.run({
		"gh", "api",
		string.format("repos/%s/issues/%d/timeline?per_page=50&page=1", repo, t.number),
	}):next(function(result: any, _err: any, _cx: any)
		if gen ~= state.ticketBodyGen then
			return
		end
		state.timelineLoading = nil
		if not state.ticket or state.ticket.number ~= t.number then
			return
		end
		if result ~= nil and result.status == 0 then
			local payload = decodeJson(tostring(result.stdout or ""))
			local events = if payload ~= nil then timeline.parse(payload) else nil
			if events == nil then
				state.timeline = nil
				state.timelineError = "时间线回包形状认不出来"
				state.message = "取时间线失败：时间线回包形状认不出来"
			else
				state.timeline = events
				state.timelineError = nil
				state.timelineNextPage = 2
				state.timelineHasMore = #payload >= timeline.PAGE_SIZE
			end
		else
			state.timeline = nil
			local err = errors.describe(errors.fromRun(result))
			state.timelineError = err
			state.message = "取时间线失败：" .. err
		end
		cx:render()
	end)
end

--- 时间线加载更多一页。
local function loadMoreTimeline(state: State, cx: BlockCx, t: tracker.Ticket)
	if not state.repo or type(state.timeline) ~= "table" or not state.timelineHasMore or state.timelineLoadingMore then
		return
	end
	local gen = state.timelineGen
	state.timelineLoadingMore = true
	local page = state.timelineNextPage
	tern.process.run({
		"gh", "api",
		string.format("repos/%s/issues/%d/timeline?per_page=50&page=%d", state.repo, t.number, page),
	}):next(function(result: any, _err: any, _cx: any)
		if gen ~= state.timelineGen then
			return
		end
		state.timelineLoadingMore = false
		if not state.ticket or state.ticket.number ~= t.number then
			return
		end
		if result ~= nil and result.status == 0 then
			local payload = decodeJson(tostring(result.stdout or ""))
			local events = if payload ~= nil then timeline.parse(payload) else nil
			if events == nil then
				state.message = "时间线加载更多失败：回包认不出来"
			else
				state.timeline = timeline.merge(state.timeline or {}, events)
				state.timelineNextPage = page + 1
				state.timelineHasMore = #payload >= timeline.PAGE_SIZE
			end
		else
			state.message = "时间线加载更多失败：" .. errors.describe(errors.fromRun(result))
		end
		cx:render()
	end)
end

--- 地图正文也只按需拉：列表查询不含 body，迷雾/范围外靠它解析。
local function loadMapBody(state: State, cx: BlockCx, repo: string, m: tracker.Map)
	if m.bodyLoaded or state.mapBodyLoading == m then
		return
	end
	state.mapBodyLoading = m
	-- 每次拉取给一个世代号：同一张地图连着点两次会有两条请求在途，
	-- 旧的那条回包不能覆盖新的。
	state.mapBodyGen += 1
	local gen = state.mapBodyGen
	tern.process.run({
		"gh", "api",
		string.format("repos/%s/issues/%d", repo, m.number),
		"--jq", ".body",
	}):next(function(result: any, _err: any, _cx: any)
		if gen ~= state.mapBodyGen then
			return
		end
		state.mapBodyLoading = nil
		if state.mapSel ~= m.id then
			return
		end
		if result ~= nil and result.status == 0 then
			local body = tostring(result.stdout or "")
			m.body = body
			m.bodyLoaded = true
			m.bodyError = nil
			local secs = tracker.parseSections(body)
			m.fog = secs.fog
			m.decisions = secs.decisions
			m.outOfScope = secs.outOfScope
			m.destination = secs.destination
		else
			m.bodyLoaded = false
			m.body = ""
			local reason = errors.describe(errors.fromRun(result))
			m.bodyError = reason
			state.message = "取地图正文失败：" .. reason
		end
		cx:render()
	end)
end

--- 刷新后仍停在地图页时补拉当前地图正文。
ensureMapBody = function(state: State, cx: BlockCx, repo: string)
	if not state.overlay or state.overlay.kind ~= "board-map" then
		return
	end
	local m = selectedMap(state)
	if m then
		loadMapBody(state, cx, repo, m)
	end
end

--- 票详情区：动作、元信息、正文、阻塞关系、时间线。
local function ticketView(state: State, cx: BlockCx): Node
	local t = state.ticket
	if not t then
		return ui.text(ui.span("从任务板点一张票", "muted"))
	end
	local main: { Node } = {}
	local localMode = state.backend == "local"
	local open = t.state == "OPEN"
	local stateTone = if open then "success" else "muted"
	local level: string
	if open then
		level = "打开"
	elseif localMode then
		level = "已关闭"
	elseif t.stateReason == "not_planned" then
		level = "已关闭 · 不计划"
	elseif t.stateReason == "completed" then
		level = "已关闭 · 已完成"
	else
		level = "已关闭"
	end
	local actions = actionsFor(t)
	local foot: { Node } = {}
	for _, a in ipairs(actions) do
		table.insert(foot, ui.button(a.label, {
			icon = a.icon,
			variant = "primary",
			tone = "accent",
			size = "sm",
			actions = { click = "act:" .. a.tpl },
		}))
	end
	if #actions > 0 then
		table.insert(foot, ui.button("新会话", {
			icon = "send",
			size = "sm",
			tone = "accent",
			actions = { click = "new-session" },
		}))
	end
	table.insert(foot, ui.button("复制", {
		icon = "copy",
		size = "sm",
		tone = "muted",
		actions = { click = "copy-ticket" },
	}))
	if localMode then
		if t.path then
			table.insert(foot, ui.button("打开文档", {
				icon = "file",
				size = "sm",
				tone = "info",
				actions = { click = "open-doc" },
			}))
		end
	else
		table.insert(foot, ui.button("打开 GitHub", {
			icon = "link",
			size = "sm",
			tone = "info",
			actions = { click = "open-ticket" },
		}))
	end
	table.insert(foot, closeButton())
	table.insert(main, ui.row({
		ui.badge(level, stateTone),
		ui.text(ui.span(ticketLabel(state, t) .. " ", "muted"), ui.span(t.title, "strong")),
	}))
	table.insert(main, ui.text(ui.span(if localMode then (t.path or "") else t.url, "muted")))

	local tones = labelTones(state)
	local chips: { Node } = {}
	if t.type then
		table.insert(chips, ui.badge(t.type, "accent"))
	end
	if localMode and t.claimed then
		table.insert(chips, ui.badge("已认领", "info"))
	end
	for _, label in ipairs(t.labels) do
		table.insert(chips, ui.badge(label, tones[label] or "muted"))
	end
	if #chips > 0 then
		table.insert(main, ui.row(chips))
	end

	local metaParts: { string } = {}
	if #t.assignees > 0 then
		local names: { string } = {}
		for _, a in ipairs(t.assignees) do
			table.insert(names, "@" .. a)
		end
		table.insert(metaParts, "指派 " .. table.concat(names, ", "))
	end
	if not localMode then
		table.insert(metaParts, if t.author and t.author ~= "" then "作者 @" .. t.author else "作者 未知")
		if t.createdAt then
			table.insert(metaParts, "创建 " .. (shortDate(t.createdAt) or t.createdAt))
		end
		if t.updatedAt then
			table.insert(metaParts, "更新 " .. (shortDate(t.updatedAt) or t.updatedAt))
		end
		if t.parent then
			table.insert(metaParts, "所属 #" .. tostring(t.parent))
		end
		if t.milestone and t.milestone ~= "" then
			table.insert(metaParts, "里程碑 " .. t.milestone)
		end
	end
	if #metaParts > 0 then
		table.insert(main, ui.text(ui.span(table.concat(metaParts, " · "), "muted")))
	end

	if localMode and t.path then
		table.insert(main, ui.text(ui.span("该文件 agent 也会写：你在文档视图里改，agent 可能在别处改同一份文件。", "warning")))
	end

	local icon = if t.isSpec then "file" else (TYPE_ICON[t.type] or "check")
	local function wrap(): Node
		return overlayPage(
			"board-ticket",
			icon,
			"票详情",
			if localMode then (t.path or "") else t.url,
			"lg",
			main,
			foot,
			false
		)
	end

	local commentsList: { comments.Comment } = {}
	local commentsKnown = true
	if localMode then
		local answer = sections.answer(t.body)
		local checks = sections.checklist(t.body)
		local parsedComments = comments.fromMarkdown(t.body)
		commentsKnown = parsedComments ~= nil
		commentsList = parsedComments or {}
		local description = sections.withoutChecklist(
			sections.withoutSection(
				sections.withoutSection(t.body, sections.ANSWER_ALIASES, "any"),
				sections.COMMENTS_ALIASES,
				"structural"
			)
		)
		if description ~= "" then
			table.insert(main, ui.md(description, { cwd = mdCwd(state) }))
		end
		if checks then
			table.insert(main, sectionCard("check", "验收标准", nil, "success", checklistNodes(checks)))
		end
		if answer and answer ~= "" then
			table.insert(main, sectionCard("check", "答案", nil, "info", { ui.md(answer, { cwd = mdCwd(state) }) }))
		end
	else
		local needBody = state.ticketBody == nil and state.ticketBodyError == nil
		local needTimeline = state.timeline == nil and state.timelineError == nil
		if state.ticketBodyLoading ~= t.number and state.timelineLoading ~= t.number and (needBody or needTimeline) then
			loadTicketBody(state, cx, t)
		end
		local body = state.ticketBody
		if body == nil and state.ticketBodyError ~= nil then
			table.insert(main, ui.text(ui.span("正文没取到：" .. state.ticketBodyError, "warning")))
			if not (state.timelineError and state.timeline == nil) then
				table.insert(main, ui.row({
					ui.button("重试", {
						icon = "refresh",
						size = "sm",
						actions = { click = "retry-ticket" },
					}),
				}))
			end
		elseif body == nil then
			table.insert(main, ui.text(ui.span("正在取正文…", "muted")))
		elseif body == "" then
			table.insert(main, ui.text(ui.span("这张票没有正文", "muted")))
		else
			local checks = sections.checklist(body)
			table.insert(main, ui.md(sections.withoutChecklist(body), { cwd = mdCwd(state) }))
			if checks then
				table.insert(main, sectionCard("check", "验收标准", nil, "success", checklistNodes(checks)))
			end
		end
	end

	if #t.blockedBy > 0 or t.unresolvedBlockers then
		local parts: { string } = {}
		if #t.blockedBy > 0 then
			local nums: { string } = {}
			for _, n in ipairs(t.blockedBy) do
				table.insert(nums, "#" .. shortId(n))
			end
			table.insert(parts, "等这些先完成：" .. table.concat(nums, "、"))
		end
		if t.unresolvedBlockers then
			table.insert(parts, "有阻塞引用指向不存在的票")
		end
		table.insert(main, ui.text(ui.span(table.concat(parts, " · "), "warning")))
	end

	if localMode then
		if not commentsKnown then
			table.insert(main, ui.text(ui.span("评论 未知", "muted")))
		elseif #commentsList == 0 then
			table.insert(main, ui.text(ui.span("这张票还没有评论", "muted")))
		else
			for i, c in ipairs(commentsList) do
				local head = "@" .. c.author
				local date = shortDate(c.createdAt)
				if date then
					head = head .. " · " .. date
				end
				local children: { Node } = {}
				if c.body ~= "" then
					table.insert(children, ui.md(c.body, { cwd = mdCwd(state) }))
				end
				table.insert(main, ui.card(ui.span(head, "strong"), children, {
					icon = "message",
					key = "lc-" .. tostring(i),
				}))
			end
			table.insert(main, ui.text(ui.span(string.format("评论 %d", #commentsList), "muted")))
		end
		return wrap()
	end

	local events = state.timeline
	if state.timelineError and events == nil then
		table.insert(main, ui.text(ui.span("时间线没取到：" .. state.timelineError, "warning")))
		table.insert(main, ui.row({
			ui.button("重试", {
				icon = "refresh",
				size = "sm",
				actions = { click = "retry-ticket" },
			}),
		}))
	elseif events == nil then
		table.insert(main, ui.text(ui.span("正在取时间线…", "muted")))
	elseif #events == 0 then
		table.insert(main, ui.text(ui.span("这张票还没有评论或事件", "muted")))
	else
		for _, e in ipairs(events) do
			if e.kind == "comment" then
				local head = "@" .. (e.actor or "匿名")
				if e.association and e.association ~= "" then
					head = head .. " · " .. e.association
				end
				local children: { Node } = {}
				if e.createdAt then
					table.insert(children, ui.text(ui.span(shortDate(e.createdAt) or e.createdAt, "muted")))
				end
				table.insert(children, ui.md(e.body or "", { cwd = mdCwd(state) }))
				table.insert(main, ui.card(ui.span(head, "strong"), children, {
					icon = "message",
					key = "tl-" .. e.id,
				}))
			else
				local spans: { any } = {}
				if e.actor then
					table.insert(spans, ui.span("@" .. e.actor .. " ", "muted"))
				end
				table.insert(spans, ui.span(e.summary or "", "muted"))
				if e.createdAt then
					table.insert(spans, ui.span(" · " .. (shortDate(e.createdAt) or e.createdAt), "muted"))
				end
				table.insert(main, ui.row({
					ui.button("", {
						icon = e.icon,
						size = "sm",
						variant = "quiet",
						tone = "muted",
						disabled = true,
						title = e.summary or "",
					}),
					ui.text(spans),
				}))
			end
		end
	end

	if events ~= nil and (#events > 0 or state.timelineHasMore) then
		table.insert(main, ui.text(ui.span(
			timeline.footerText(#events, timeline.commentsOf(events), state.ticketCommentTotal),
			"muted"
		)))
		if state.timelineHasMore then
			table.insert(main, ui.row({
				ui.button(if state.timelineLoadingMore then "加载中…" else "加载更多", {
					icon = "refresh",
					size = "sm",
					busy = state.timelineLoadingMore,
					actions = { click = "load-more-timeline" },
				}),
			}))
		end
	end

	return wrap()
end

M.board = boardView
M.map = mapView
M.ticket = ticketView
M.selectedMap = selectedMap
M.ticketClip = ticketClip
M.openTicketTarget = openTicketTarget
M.filePath = filePath
M.loadMapBody = loadMapBody
M.loadTicketBody = loadTicketBody
M.loadMoreTimeline = loadMoreTimeline
M.templateVars = templateVars
M.backendHint = backendHint
M.ensureMapBody = ensureMapBody

return M
