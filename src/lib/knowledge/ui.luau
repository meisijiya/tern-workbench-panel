--!strict
-- 知识库 UI 与状态机：提示词/术语共用的列表、编辑、排序、详情浮层与按键路由。

local overlay = require("../common/overlay")
local workspace = require("../common/workspace")
local field = require("../common/field")
local text = require("../common/text")
local width = require("../common/width")
local catalog = require("./catalog")
local kfilter = require("./filter")
local kinds = require("./kinds")
local library = require("./library")
local knowledge_templates = require("./templates")
local sync = require("./sync")
local termlib = require("./terms")

local ui = tern.ui
type Node = any
type State = any
type BlockCx = any
local overlayPage = overlay.page
local closeButton = overlay.close

local M = {}
local deps = {
	sendAction = nil :: any,
	readResult = nil :: any,
}

-- ── 知识库：提示词 / 术语共用的页栈 ────────────────────────────────
local K_LIST_KEY = "klist"
local K_ORDER_KEY = "korder"
local K_TABS_KEY = "kcats"
local K_SCOPE_KEY = "kscope"
local K_WORKSPACE_KEY = "workspace"
local K_LIST_ID = "main." .. K_LIST_KEY .. "."
local K_ORDER_ID = "main." .. K_ORDER_KEY .. "."
local K_TABS_ID = "main." .. K_TABS_KEY
local K_SCOPE_ID = "main." .. K_SCOPE_KEY
local K_QUERY_ID = "main.f_query"
local K_DRAFT_CATEGORY_ID = "main.f_category"

local SCOPE_LABEL = { all = "全部", preset = "预置", custom = "自定义" }
local SCOPE_CYCLE = { all = "preset", preset = "custom", custom = "all" }

local function blurInput(cx: BlockCx)
	pcall(function()
		cx:frame({ { "focus", tern.json.null } })
	end)
end

local function kindOf(state: State): string
	return if state.workspace == "terms" then kinds.TERM else kinds.PROMPT
end

local function kcategory(state: State): string
	local kind = kindOf(state)
	return state.knowledge.categoryByKind[kind] or kinds.fallback[kind]
end

local function ksetCategory(state: State, category: string)
	local kind = kindOf(state)
	if kinds.isCategory(kind, category) then
		state.knowledge.categoryByKind[kind] = category
		state.knowledge.sel = nil
		state.knowledge.focus = nil
		state.knowledge.message = nil
	end
end

local function kAll(state: State, kind: string?): { any }
	return library.entries(state.lib, kind or kindOf(state))
end

local function kVisible(state: State, kind: string?): { any }
	local k = kind or kindOf(state)
	return kfilter.visible(k, state.presets[k].entries, state.lib, {
		category = state.knowledge.categoryByKind[k],
		scope = state.knowledge.scope,
		query = state.knowledge.query.text,
		showHidden = state.knowledge.showHidden,
	})
end

local function kSelected(state: State): any?
	local id = state.knowledge.sel
	if not id then
		return nil
	end
	for _, entry in ipairs(kAll(state)) do
		if entry.id == id then
			return entry
		end
	end
	return nil
end

local function kCounts(state: State): { [string]: number }
	local out: { [string]: number } = {}
	for _, entry in ipairs(kAll(state)) do
		out[entry.category] = (out[entry.category] or 0) + 1
	end
	return out
end

local function writeSummary(state: State)
	local prompts = #kfilter.visible(kinds.PROMPT, state.presets.prompt.entries, state.lib, { scope = "all", showHidden = false })
	local terms = #kfilter.visible(kinds.TERM, state.presets.term.entries, state.lib, { scope = "all", showHidden = false })
	tern.kv.set("wb_summary", {
		prompts = prompts,
		terms = terms,
		skillsVersion = state.skillsVersion or state.skillVersion or "",
	})
end

local function kPersist(state: State, kind: string): (boolean, number)
	library.write(state.lib)
	if kind == kinds.PROMPT then
		local changed, skipped = sync.sync(state.lib, library.entries(state.lib, kinds.PROMPT))
		library.write(state.lib)
		writeSummary(state)
		return changed, skipped
	end
	writeSummary(state)
	return false, 0
end

local function kWithSync(text: string, changed: boolean, skipped: number): string
	if skipped > 0 then
		return text .. "；" .. tostring(skipped) .. " 个命令名与手写文件冲突，已跳过"
	end
	if changed then
		return text .. "；命令文件已更新，omp 里执行 /reload-plugins"
	end
	return text
end

local function kButton(spec: any): Node
	local props: { [string]: any } = {
		size = "sm",
		variant = spec.variant,
		disabled = spec.disabled,
	}
	if spec.icon then
		props.icon = spec.icon
	end
	if spec.on ~= nil then
		props.on = spec.on
	end
	if spec.title then
		props.title = spec.title
	end
	if spec.key then
		props.key = spec.key
	end
	local node = ui.button(spec.text, props)
	if spec.act then
		local p: { [string]: any } = node.p or {}
		p.actions = { click = spec.act }
		node.p = p
	end
	return node
end

local function kbRows(specs: { any }, cols: number): { Node }
	local out: { Node } = {}
	local iconOnly = width.iconOnly(cols)
	for _, row in ipairs(width.packRows(specs, cols)) do
		local nodes: { Node } = {}
		for _, spec in ipairs(row) do
			if iconOnly and spec.icon then
				local copy = {}
				for k, v in pairs(spec) do
					copy[k] = v
				end
				copy.title = spec.text
				copy.text = ""
				table.insert(nodes, kButton(copy))
			else
				table.insert(nodes, kButton(spec))
			end
		end
		table.insert(out, ui.node("row", { gap = "sm", wrap = true }, nodes))
	end
	return out
end

local function categoryRow(state: State, cols: number): Node
	local kind = kindOf(state)
	local counts = kCounts(state)
	local active = kcategory(state)
	local items: { any } = {}
	for _, category in ipairs(kinds.categoriesOf(kind)) do
		local n = counts[category] or 0
		if n > 0 or category == active or category == kinds.fallback[kind] then
			table.insert(items, { id = category, label = if cols >= 64 then category .. " " .. tostring(n) else category })
		end
	end
	return ui.node("tabs", { key = K_TABS_KEY, variant = "underline", active = active, items = items })
end

local function scopeRow(state: State, cols: number): Node
	local items: { any } = {}
	for _, id in ipairs({ "all", "preset", "custom" }) do
		table.insert(items, { id = id, label = SCOPE_LABEL[id] })
	end
	return ui.node("tabs", { key = K_SCOPE_KEY, variant = "segmented", active = state.knowledge.scope, items = items })
end

local function browseKnowledge(state: State, cx: BlockCx): Node
	local visible = kVisible(state)
	local total = 0
	for _, entry in ipairs(kAll(state)) do
		if entry.category == kcategory(state) then
			total += 1
		end
	end
	local items: { any } = {}
	for _, entry in ipairs(visible) do
		if kindOf(state) == kinds.TERM then
			table.insert(items, {
				label = { ui.span(entry.name, "strong") },
				detail = { ui.span("  —  ", "dim"), ui.span(entry.summary, "muted") },
				value = { ui.span(entry.nameEn or "", "muted") },
				icon = "note",
				tone = if entry.hidden then "muted" else nil,
			})
		else
			table.insert(items, {
				label = { ui.span(entry.name, "strong") },
				detail = { ui.span("  —  ", "dim"), ui.span(if #entry.labels > 0 then table.concat(entry.labels, " · ") else "无标签", "muted") },
				value = { ui.span("/" .. knowledge_templates.commandName(entry), "muted") },
				icon = if entry.builtin then "prompt" else "note",
				tone = if entry.hidden then "muted" else nil,
			})
		end
	end
	local list = ui.list(items)
	local kids = list.c or {}
	for i, entry in ipairs(visible) do
		local p: { [string]: any } = kids[i].p or {}
		p.key = entry.id
		kids[i].p = p
	end
	local lp: { [string]: any } = list.p or {}
	lp.key = K_LIST_KEY
	lp.empty = { ui.span("没有匹配的条目", "muted") }
	lp.selected = if state.knowledge.sel then K_LIST_ID .. state.knowledge.sel else nil
	list.p = lp

	local search = ui.node("input", {
		key = "f_query",
		text = state.knowledge.query.text,
		cursor = state.knowledge.query.cursor,
		placeholder = "搜索名称、标签或正文",
	})
	return ui.col({ categoryRow(state, cx.cols), ui.node("row", { key = "kscope-row", gap = "sm", align = "center" }, { scopeRow(state, cx.cols), search }), list })
end

local function termEnvelope(entry: any): string
	local head = "【术语】" .. entry.name
	if entry.nameEn and entry.nameEn ~= "" then
		head ..= " · " .. entry.nameEn
	end
	return head .. "\n【定义】" .. entry.summary .. "\n\n" .. (entry.body or "") ..
		"\n\n---\n请用这个概念检查我当前的实现：哪里适用、哪里是反例、需要改什么。"
end

local function copyDefinition(state: State, entry: any, cx: BlockCx)
	local text = entry.summary .. "\n\n" .. (entry.body or "")
	if entry.source and entry.source ~= "" then
		text ..= "\n\n来源：" .. entry.source
	end
	cx:copy(text)
	cx:toast("success", "已复制定义：" .. entry.name)
	state.knowledge.message = "已复制定义 " .. entry.name
end

local function draftField(draft: any, key: string): field.Field
	if key == "name" then
		return draft.name
	elseif key == "nameEn" then
		return draft.nameEn
	elseif key == "aliases" then
		return draft.aliases
	elseif key == "labels" then
		return draft.labels
	elseif key == "summary" then
		return draft.summary
	elseif key == "source" then
		return draft.source
	end
	return draft.body
end

local function editKnowledge(state: State, cx: BlockCx): Node
	local draft = state.knowledge.draft
	if not draft then
		state.knowledge.mode = "browse"
		return browseKnowledge(state, cx)
	end
	local kind = draft.kind
	local kids: { Node } = {
		ui.text({
			ui.span(if draft.isNew then "新建" else "编辑", "strong"),
			ui.span(if kind == kinds.TERM then "术语" else "提示词", "muted"),
			ui.span("  点击字段编辑，保存或取消在底部", "muted"),
		}),
	}
	local function input(label: string, key: string, value: field.Field, placeholder: string?)
		table.insert(kids, ui.text({ ui.span(label, "muted") }))
		table.insert(kids, ui.node("input", {
			key = "f_" .. key,
			text = value.text,
			cursor = value.cursor,
			placeholder = placeholder,
		}))
	end
	input("中文名", "name", draft.name)
	if kind == kinds.TERM then
		input("英文名", "nameEn", draft.nameEn, "可选")
		input("别名", "aliases", draft.aliases, "逗号分隔")
	end
	input("标签", "labels", draft.labels, "逗号分隔，最多 3 个")
	if kind == kinds.PROMPT then
		input("命令名", "command", draft.command, "小写字母、数字、- 或 _")
	else
		input("一句话定义", "summary", draft.summary, "最多 120 字")
	end
	table.insert(kids, ui.text({ ui.span("分类", "muted") }))
	local categories: { any } = {}
	for _, category in ipairs(kinds.categoriesOf(kind)) do
		table.insert(categories, { id = category, label = category })
	end
	table.insert(kids, ui.node("tabs", { key = "f_category", variant = "segmented", active = draft.category, items = categories }))
	if kind == kinds.TERM then
		table.insert(kids, ui.text({ ui.span("正文", "muted") }))
		table.insert(kids, ui.node("editor", { key = "f_body", text = draft.body.text, cursor = draft.body.cursor, maxLines = 12, placeholder = "四个小节：为什么重要 / 怎么用 / 边界与反例 / 延伸阅读" }))
		table.insert(kids, ui.text({ ui.span("相关术语", "muted") }))
		local selected: { string } = {}
		for id in pairs(draft.related or {}) do
			for _, entry in ipairs(kAll(state, kinds.TERM)) do
				if entry.id == id then
					table.insert(selected, entry.name)
				end
			end
		end
		table.insert(kids, ui.node("row", { gap = "sm", wrap = true }, {
			ui.text({ ui.span(if #selected > 0 then table.concat(selected, " · ") else "未选择", "muted") }),
			ui.button("添加", { size = "sm", variant = "quiet", icon = "plus", actions = { click = "related-pick" } }),
		}))
		input("来源", "source", draft.source, "URL 或书名，可留空")
	else
		table.insert(kids, ui.text({ ui.span("正文", "muted") }))
		table.insert(kids, ui.node("editor", { key = "f_body", text = draft.body.text, cursor = draft.body.cursor, maxLines = 12, placeholder = "模板正文" }))
	end
	return ui.col(kids)
end

local function sortKnowledge(state: State, cx: BlockCx): Node
	local kind = kindOf(state)
	local entries = kfilter.visible(kind, state.presets[kind].entries, state.lib, {
		category = state.knowledge.categoryByKind[kind],
		scope = "all",
		showHidden = true,
	})
	local items: { any } = {}
	for i, entry in ipairs(entries) do
		table.insert(items, { label = entry.name, value = "#" .. tostring(i), icon = "grip", tone = if entry.hidden then "muted" else nil })
	end
	local node = ui.list(items)
	local kids = node.c or {}
	for i, entry in ipairs(entries) do
		local p: { [string]: any } = kids[i].p or {}
		p.key = entry.id
		kids[i].p = p
	end
	local lp: { [string]: any } = node.p or {}
	lp.key = K_ORDER_KEY
	lp.role = "order"
	lp.drag = "reorder"
	lp.selected = if state.knowledge.sel then K_ORDER_ID .. state.knowledge.sel else nil
	node.p = lp
	return ui.col({
		ui.text({ ui.span("排序 · " .. kcategory(state), "strong"), ui.span(" 拖动行调整顺序", "muted") }),
		categoryRow(state, cx.cols),
		node,
	})
end

local function knowledgeView(state: State, cx: BlockCx): Node
	local mode = state.knowledge.mode
	if mode == "detail" then
		mode = "browse"
		state.knowledge.mode = "browse"
	end
	if mode == "edit" and not state.knowledge.draft then
		mode = "browse"
		state.knowledge.mode = "browse"
	end
	if mode == "sort" and not state.knowledge.sel then
		mode = "browse"
		state.knowledge.mode = "browse"
	end
	local body: Node
	if mode == "edit" then
		body = editKnowledge(state, cx)
	elseif mode == "sort" then
		body = sortKnowledge(state, cx)
	else
		body = browseKnowledge(state, cx)
	end
	return ui.col({
		workspace.tabs(state, cx.cols),
		ui.el("div", { class = "wb-scroll" }, {
			ui.node("scroll", { key = "wbscroll-" .. state.workspace, report = true }, { body }),
		}),
	})
end

local function knowledgeDock(state: State, cx: BlockCx): Node
	local mode = state.knowledge.mode
	local rows: { Node } = {}
	if mode == "edit" then
		for _, row in ipairs(kbRows({
			{ text = "保存", act = "save", variant = "primary", icon = "check" },
			{ text = "取消", act = "cancel", variant = "quiet" },
		}, cx.cols)) do
			table.insert(rows, row)
		end
	elseif mode == "sort" then
		for _, row in ipairs(kbRows({
			{ text = "上移", act = "sortup", variant = "quiet", icon = "chev-up" },
			{ text = "下移", act = "sortdown", variant = "quiet", icon = "chev" },
			{ text = "完成", act = "sortdone", variant = "primary", icon = "check" },
		}, cx.cols)) do
			table.insert(rows, row)
		end
	else
		for _, row in ipairs(kbRows({
			{ text = "新建", act = "new", variant = "default", icon = "plus" },
			{ text = "排序", act = "sort", variant = "quiet", icon = "grip" },
			{ text = "含已屏蔽", act = "showhidden", variant = "quiet", on = state.knowledge.showHidden },
			{ text = "撤回删除", act = "undo", variant = "quiet", disabled = if state.knowledge.trash then nil else "没有可撤回的删除" },
			{ text = "更多", act = "more", variant = "quiet", icon = "more" },
			{ text = "刷新", act = "refresh", variant = "quiet", icon = "refresh", key = "refresh" },
			{ text = "状态", act = "open-status", variant = "quiet", icon = "info", key = "status" },
		}, cx.cols)) do
			table.insert(rows, row)
		end
	end
	if (state.scrollTop or 0) > 24 then
		table.insert(rows, ui.row({
			kButton({ text = "回到顶部", act = "scroll-top", variant = "quiet", icon = "chev-up" }),
		}))
	end
	if state.knowledge.message then
		table.insert(rows, ui.text({ ui.span(state.knowledge.message, "muted") }))
	end
	if rows[1] then
		local p: { [string]: any } = rows[1].p or {}
		p.key = "actions"
		rows[1].p = p
	end
	return ui.col(rows)
end

local function kDraft(state: State, entry: any?, kind: string): any
	local isNew = entry == nil
	local e = entry or {}
	return {
		id = e.id or library.nextCustomId(state.lib, kind),
		kind = kind,
		isNew = isNew,
		name = field.new(e.name or ""),
		nameEn = field.new(e.nameEn or ""),
		aliases = field.new(table.concat(e.aliases or {}, ", ")),
		labels = field.new(table.concat(e.labels or {}, ", ")),
		command = field.new(e.command or (if kind == kinds.PROMPT and e.id then knowledge_templates.commandName(e) else "")),
		summary = field.new(e.summary or ""),
		body = field.new(e.body or ""),
		source = field.new(e.source or ""),
		category = e.category or kinds.categoriesOf(kind)[1],
		related = (function()
			local map: { [string]: boolean } = {}
			for _, id in ipairs(e.related or {}) do
				map[id] = true
			end
			return map
		end)(),
	}
end

local function kSaveDraft(state: State): boolean
	local draft = state.knowledge.draft
	if not draft then
		return false
	end
	local kind = draft.kind
	local name = util.trim(draft.name.text)
	local body = draft.body.text
	if name == "" then
		state.knowledge.message = "名称不能为空"
		return false
	end
	if kind == kinds.PROMPT then
		local command = util.trim(draft.command.text)
		if not knowledge_templates.validCommandName(command) then
			state.knowledge.message = "命令名不合法"
			return false
		end
		if body == "" then
			state.knowledge.message = "正文不能为空"
			return false
		end
		for id, entry in pairs(state.lib.kinds.prompt.custom) do
			if id ~= draft.id and entry.command == command then
				state.knowledge.message = "命令名已被使用"
				return false
			end
		end
		state.lib.kinds.prompt.custom[draft.id] = {
			id = draft.id,
			name = name,
			labels = termlib.splitList(draft.labels.text),
			body = body,
			command = command,
			category = draft.category,
		}
	else
		local errorText = termlib.validate({
			name = name,
			category = draft.category,
			summary = draft.summary.text,
			labels = termlib.splitList(draft.labels.text),
		})
		if errorText then
			state.knowledge.message = errorText
			return false
		end
		local related: { string } = {}
		for id in pairs(draft.related) do
			table.insert(related, id)
		end
		state.lib.kinds.term.custom[draft.id] = {
			id = draft.id,
			name = name,
			nameEn = util.trim(draft.nameEn.text),
			aliases = termlib.splitList(draft.aliases.text),
			labels = termlib.splitList(draft.labels.text),
			category = draft.category,
			summary = draft.summary.text,
			body = body,
			related = related,
			source = util.trim(draft.source.text),
		}
	end
	-- 分类顺序：旧分类摘掉，新分类末尾追加。
	for _, category in ipairs(kinds.categoriesOf(kind)) do
		local ids = state.lib.kinds[kind].order[category]
		if ids then
			for i = #ids, 1, -1 do
				if ids[i] == draft.id then
					table.remove(ids, i)
				end
			end
		end
	end
	local order = state.lib.kinds[kind].order[draft.category] or {}
	table.insert(order, draft.id)
	state.lib.kinds[kind].order[draft.category] = order
	local changed, skipped = kPersist(state, kind)
	state.knowledge.categoryByKind[kind] = draft.category
	state.knowledge.sel = draft.id
	state.knowledge.mode = "browse"
	state.knowledge.detail = true
	state.knowledge.draft = nil
	state.knowledge.focus = nil
	state.knowledge.message = kWithSync("已保存 " .. name, changed, skipped)
	return true
end

local function kDelete(state: State)
	local entry = kSelected(state)
	if not entry then
		return
	end
	if entry.builtin then
		state.knowledge.message = "预置条目不能删除，可以屏蔽"
		return
	end
	local kind = kindOf(state)
	local custom = state.lib.kinds[kind].custom[entry.id]
	if not custom then
		return
	end
	state.knowledge.trash = { kind = kind, entry = custom, category = entry.category }
	state.lib.kinds[kind].custom[entry.id] = nil
	state.lib.kinds[kind].hidden[entry.id] = nil
	local changed, skipped = kPersist(state, kind)
	state.knowledge.mode = "browse"
	state.knowledge.sel = nil
	state.knowledge.detail = false
	state.knowledge.message = kWithSync("已删除 " .. entry.name .. "，点「撤回删除」恢复", changed, skipped)
end

local function kUndo(state: State)
	local trash = state.knowledge.trash
	if not trash then
		state.knowledge.message = "没有可撤回的删除"
		return
	end
	local kind = trash.kind
	if state.lib.kinds[kind].custom[trash.entry.id] then
		state.knowledge.message = "同 id 的条目已存在，撤回跳过"
		return
	end
	state.lib.kinds[kind].custom[trash.entry.id] = trash.entry
	state.knowledge.trash = nil
	local order = state.lib.kinds[kind].order[trash.category] or {}
	table.insert(order, trash.entry.id)
	state.lib.kinds[kind].order[trash.category] = order
	local changed, skipped = kPersist(state, kind)
	state.knowledge.sel = trash.entry.id
	state.knowledge.mode = "browse"
	state.knowledge.detail = false
	state.knowledge.message = kWithSync("已恢复 " .. trash.entry.name, changed, skipped)
end

local function kToggleHidden(state: State)
	local entry = kSelected(state)
	if not entry then
		return
	end
	local kind = kindOf(state)
	local ks = state.lib.kinds[kind]
	if ks.hidden[entry.id] then
		ks.hidden[entry.id] = nil
	else
		ks.hidden[entry.id] = true
	end
	local changed, skipped = kPersist(state, kind)
	state.knowledge.message = kWithSync(if entry.hidden then "已恢复 " .. entry.name else "已屏蔽 " .. entry.name, changed, skipped)
end

local function kEdit(state: State)
	local entry = kSelected(state)
	local kind = kindOf(state)
	if entry and entry.builtin then
		local id = library.nextCustomId(state.lib, kind)
		local copy = {}
		for k, v in pairs(entry) do
			copy[k] = v
		end
		copy.id = id
		state.knowledge.draft = kDraft(state, copy, kind)
	else
		state.knowledge.draft = kDraft(state, entry, kind)
	end
	state.knowledge.mode = "edit"
	state.knowledge.detail = false
	state.knowledge.focus = nil
	state.knowledge.message = if entry and entry.builtin then "复制为自定义，修改后保存" else nil
end

local function kNew(state: State)
	local kind = kindOf(state)
	local draft = kDraft(state, nil, kind)
	state.knowledge.draft = draft
	state.knowledge.mode = "edit"
	state.knowledge.detail = false
	state.knowledge.focus = nil
	state.knowledge.message = nil
end

local function kMoveSort(state: State, delta: number)
	local kind = kindOf(state)
	local id = state.knowledge.sel
	if not id then
		return
	end
	local category = state.knowledge.categoryByKind[kind]
	local ids = state.lib.kinds[kind].order[category] or {}
	local at = table.find(ids, id)
	if not at then
		return
	end
	local to = math.clamp(at + delta, 1, #ids)
	if to ~= at then
		ids[at], ids[to] = ids[to], ids[at]
		state.lib.kinds[kind].order[category] = ids
		kPersist(state, kind)
	end
end

local function kDropSort(state: State, id: string, value: number?)
	local kind = kindOf(state)
	local category = state.knowledge.categoryByKind[kind]
	local ids = state.lib.kinds[kind].order[category] or {}
	local at = table.find(ids, id)
	if not at then
		return
	end
	table.remove(ids, at)
	local to = math.clamp((value or 0) + 1, 1, #ids + 1)
	table.insert(ids, to, id)
	state.lib.kinds[kind].order[category] = ids
	state.knowledge.sel = id
	kPersist(state, kind)
end

local function kRun(state: State, act: string, cx: BlockCx): boolean
	local entry = kSelected(state)
	local kind = kindOf(state)
	if act == "fill" then
		if not entry then
			return false
		end
		local payload = if kind == kinds.TERM then termEnvelope(entry) else text.stripCursor(entry.body)
		if kind == kinds.PROMPT then
			cx:copy(payload)
		end
		local seq = deps.sendAction(state, cx, "inject", payload, entry.name)
		state.pendingSeq = seq
		state.pendingKind = "inject"
		state.knowledge.message = "填入中：" .. entry.name
		pcall(tern.timer, 500, function()
			deps.readResult(state)
			cx:render()
		end)
	elseif act == "send" then
		if not entry or kind ~= kinds.PROMPT then
			return false
		end
		local seq = deps.sendAction(state, cx, "ask", text.stripCursor(entry.body), entry.name)
		state.pendingSeq = seq
		state.pendingKind = "ask"
		state.knowledge.message = "发送中：" .. entry.name
		pcall(tern.timer, 500, function()
			deps.readResult(state)
			cx:render()
		end)
	elseif act == "copybody" then
		if entry then
			cx:copy(text.stripCursor(entry.body or ""))
			state.knowledge.message = "已复制正文 " .. entry.name
		end
	elseif act == "copydef" then
		if entry then
			copyDefinition(state, entry, cx)
		end
	elseif act == "edit" then
		kEdit(state)
	elseif act == "new" then
		kNew(state)
	elseif act == "delete" then
		kDelete(state)
	elseif act == "hide" then
		kToggleHidden(state)
	elseif act == "undo" then
		kUndo(state)
	elseif act == "showhidden" then
		state.knowledge.showHidden = not state.knowledge.showHidden
	elseif act == "back" then
		state.knowledge.mode = "browse"
		state.knowledge.detail = false
		state.knowledge.focus = nil
		blurInput(cx)
	elseif act == "sort" then
		state.knowledge.mode = "sort"
		state.knowledge.focus = nil
		local kind = kindOf(state)
		local category = state.knowledge.categoryByKind[kind]
		local ids: { string } = {}
		for _, entry in ipairs(kfilter.visible(kind, state.presets[kind].entries, state.lib, { category = category, scope = "all", showHidden = true })) do
			table.insert(ids, entry.id)
		end
		state.lib.kinds[kind].order[category] = ids
		state.knowledge.sel = if #ids > 0 then ids[1] else nil
	elseif act == "sortup" then
		kMoveSort(state, -1)
	elseif act == "sortdown" then
		kMoveSort(state, 1)
	elseif act == "sortdone" then
		state.knowledge.mode = "browse"
	elseif act == "cycle-scope" then
		state.knowledge.scope = SCOPE_CYCLE[state.knowledge.scope] or "all"
	elseif act == "more" then
		state.knowledge.more = true
	elseif act == "refresh" then
		catalog.reload(kinds.PROMPT)
		catalog.reload(kinds.TERM)
		state.presets.prompt = catalog.load(kinds.PROMPT)
		state.presets.term = catalog.load(kinds.TERM)
		deps.readResult(state)
	elseif act == "sync" then
		local changed, skipped = kPersist(state, kinds.PROMPT)
		state.knowledge.message = kWithSync("命令文件已同步", changed, skipped)
	elseif act == "hideall" then
		local ks = state.lib.kinds[kind]
		ks.hideAllPresets = not ks.hideAllPresets
		local changed, skipped = kPersist(state, kind)
		state.knowledge.message = kWithSync(if ks.hideAllPresets then "已屏蔽全部预置" else "已恢复全部预置", changed, skipped)
	elseif act == "related-pick" then
		local selected: { [string]: boolean } = {}
		if state.knowledge.draft then
			for id in pairs(state.knowledge.draft.related or {}) do
				selected[id] = true
			end
		end
		state.knowledge.related = { selected = selected }
	elseif act == "scroll-top" then
		state.scrollTop = 0
		if state.scrollId then
			pcall(function()
				cx:frame({ { "scroll", state.scrollId, "start" } })
			end)
		end
	elseif act == "save" then
		local saved = kSaveDraft(state)
		if saved then
			blurInput(cx)
		end
		return saved
	elseif act == "cancel" then
		state.knowledge.draft = nil
		state.knowledge.mode = "browse"
		state.knowledge.focus = nil
		blurInput(cx)
	else
		return false
	end
	return true
end
local function kFocusedField(state: State): field.Field?
	local focus = state.knowledge.focus
	if not focus then
		return nil
	end
	local key = string.match(focus, "%.f_([%w_]+)$")
	if not key then
		return nil
	end
	if key == "query" then
		return state.knowledge.query
	end
	local draft = state.knowledge.draft
	if not draft then
		return nil
	end
	if key == "name" or key == "nameEn" or key == "aliases" or key == "labels" or key == "command" or key == "summary" or key == "body" or key == "source" then
		return draftField(draft, key)
	end
	return nil
end

local function kEditField(f: field.Field, key: Key): boolean
	if key.ctrl or key.alt or key.meta then
		return false
	end
	if key.name == "backspace" then
		field.backspace(f)
		return true
	elseif key.name == "delete" then
		field.deleteForward(f)
		return true
	elseif key.name == "left" then
		field.moveLeft(f)
		return true
	elseif key.name == "right" then
		field.moveRight(f)
		return true
	elseif key.name == "home" then
		field.moveHome(f)
		return true
	elseif key.name == "end" then
		field.moveEnd(f)
		return true
	elseif key.name == "up" then
		field.moveUp(f)
		return true
	elseif key.name == "down" then
		field.moveDown(f)
		return true
	end
	return false
end

local function kTypeInto(f: field.Field, key: Key): boolean
	if key.ctrl or key.alt or key.meta then
		return false
	end
	if key.name == "paste" then
		field.insert(f, key.text or "")
		return true
	end
	if key.text and key.text ~= "" then
		field.insert(f, key.text)
		return true
	end
	-- 部分输入法/键盘只给 name，不给 text；单字符与空格补一条通路。
	if key.name == "space" then
		field.insert(f, " ")
		return true
	end
	if key.name and utf8.len(key.name) == 1 then
		field.insert(f, key.name)
		return true
	end
	return false
end

local function knowledgeKey(state: State, key: Key, cx: BlockCx): boolean?
	if state.overlay then
		if key.name == "escape" then
			state.overlay = nil
		end
		return true
	end
	if state.knowledge.detail then
		if key.name == "escape" then
			state.knowledge.detail = false
		end
		return true
	end
	if state.knowledge.more or state.knowledge.related then
		if key.name == "escape" then
			state.knowledge.more = nil
			state.knowledge.related = nil
		end
		return true
	end
	if state.knowledge.mode == "edit" then
		if key.name == "escape" then
			state.knowledge.draft = nil
			state.knowledge.mode = "browse"
			state.knowledge.focus = nil
			blurInput(cx)
			return true
		end
		local f = kFocusedField(state)
		if not f and state.knowledge.draft then
			f = state.knowledge.draft.name
		end
		if not f then
			return false
		end
		if key.name == "enter" and state.knowledge.draft and f == state.knowledge.draft.body then
			field.insert(f, "\n")
			return true
		end
		if kEditField(f, key) then
			return true
		end
		if kTypeInto(f, key) then
			return true
		end
		return false
	end
	if state.knowledge.mode == "sort" then
		if key.name == "escape" then
			state.knowledge.mode = "browse"
			return true
		end
		return false
	end
	if key.name == "escape" then
		if state.knowledge.focus then
			state.knowledge.focus = nil
			blurInput(cx)
			return true
		end
		return false
	end
	if kFocusedField(state) then
		local f = kFocusedField(state) :: field.Field
		if kEditField(f, key) then
			return true
		end
		if kTypeInto(f, key) then
			return true
		end
		return false
	end
	if key.name == "r" and not key.shift then
		catalog.reload(kindOf(state))
		state.presets.prompt = catalog.load(kinds.PROMPT)
		state.presets.term = catalog.load(kinds.TERM)
		state.knowledge.message = "已刷新"
		return true
	end
	-- 焦点事件偶发丢失时，编辑键与可打印字符仍落到搜索框。
	if not key.ctrl and not key.alt and not key.meta then
		if kEditField(state.knowledge.query, key) or kTypeInto(state.knowledge.query, key) then
			return true
		end
	end
	return false
end

local function knowledgeEvent(state: State, ev: UiEvent, cx: BlockCx)
	local evId = type(ev.id) == "string" and ev.id or ""
	local function idIs(key: string): boolean
		local base = string.gsub(key, "^main%.", "")
		return evId == key or evId == base or string.sub(evId, -#base - 1) == "." .. base
	end
	if ev.ev == "scroll" then
		local value = ev.value
		if evId ~= "" then
			state.scrollId = evId
		end
		if type(value) == "table" and type(value.top) == "number" then
			state.scrollTop = value.top
		end
		return
	end
	if ev.ev == "select" or ev.ev == "activate" then
		if type(ev.item) ~= "string" then
			return
		end
		if idIs(workspace.KEY) then
			return
		end
		if idIs(K_TABS_ID) then
			ksetCategory(state, ev.item)
			return
		end
		if idIs(K_SCOPE_ID) then
			if ev.item == "all" or ev.item == "preset" or ev.item == "custom" then
				state.knowledge.scope = ev.item
				state.knowledge.sel = nil
			end
			return
		end
		if idIs(K_DRAFT_CATEGORY_ID) and state.knowledge.draft then
			if kinds.isCategory(state.knowledge.draft.kind, ev.item) then
				state.knowledge.draft.category = ev.item
			end
			return
		end
		if idIs("related") then
			local selected = state.knowledge.related and state.knowledge.related.selected
			if selected then
				local id = string.match(ev.item, "([^%.]+)$") or ev.item
				selected[id] = not selected[id]
			end
			return
		end
		if state.knowledge.mode == "sort" then
			state.knowledge.sel = string.match(ev.item, "([^%.]+)$") or ev.item
			return
		end
		if state.knowledge.mode == "browse" then
			state.knowledge.sel = string.match(ev.item, "([^%.]+)$") or ev.item
			state.knowledge.detail = true
			state.knowledge.focus = nil
			state.knowledge.message = nil
		end
		return
	end
	if ev.ev == "focus" and type(ev.id) == "string" then
		local fieldKey = string.match(ev.id, "%.f_([%w_]+)$")
		if fieldKey and fieldKey ~= "category" then
			state.knowledge.focus = ev.id
			cx:frame({ { "focus", ev.id } })
		end
		return
	end
	if ev.ev ~= "action" or type(ev.act) ~= "string" then
		return
	end
	if ev.act == "close-overlay" then
		state.overlay = nil
		state.knowledge.more = nil
		state.knowledge.related = nil
		state.knowledge.detail = false
		return
	end
	if ev.act == "open-status" then
		state.overlay = { kind = "status" }
		return
	end
	if ev.act == "related-done" then
		local selected = state.knowledge.related and state.knowledge.related.selected or {}
		local draft = state.knowledge.draft
		if draft then
			draft.related = {}
			for id, on in pairs(selected) do
				if on then
					draft.related[id] = true
				end
			end
		end
		state.knowledge.related = nil
		return
	end
	if ev.act == "reorder" and state.knowledge.mode == "sort" and type(ev.item) == "string" and type(ev.value) == "number" then
		kDropSort(state, ev.item, ev.value)
		return
	end
	kRun(state, ev.act, cx)
end

local function knowledgeDetailOverlay(state: State): Node?
	local entry = kSelected(state)
	if not entry then
		return nil
	end
	local kind = kindOf(state)
	local body: { Node } = {
		ui.row({
			ui.badge(if kind == kinds.TERM then "术语" else "提示词", "info"),
			ui.text({
				ui.span(entry.name, "strong"),
				ui.span(if entry.nameEn and entry.nameEn ~= "" then "  " .. entry.nameEn else "", "muted"),
				ui.span("  " .. entry.category, "muted"),
			}),
		}),
	}
	if kind == kinds.PROMPT then
		table.insert(body, ui.text({
			ui.span("/" .. knowledge_templates.commandName(entry), "muted"),
			ui.span("  " .. (if #entry.labels > 0 then table.concat(entry.labels, " · ") else "无标签"), "muted"),
		}))
	else
		table.insert(body, ui.card({ ui.span("定义", "muted") }, { ui.text(ui.span(entry.summary, "strong")) }))
	end
	table.insert(body, ui.md(text.stripCursor(entry.body or ""), { cwd = state.root }))
	if kind == kinds.TERM then
		if entry.related and #entry.related > 0 then
			local names: { string } = {}
			for _, id in ipairs(entry.related) do
				local target = nil
				for _, candidate in ipairs(kAll(state, kinds.TERM)) do
					if candidate.id == id then
						target = candidate
						break
					end
				end
				table.insert(names, if target then target.name else id .. "（已删除）")
			end
			table.insert(body, ui.text({ ui.span("相关：" .. table.concat(names, " · "), "muted") }))
		end
		if entry.source and entry.source ~= "" then
			local spans: { Span } = { ui.span("来源：", "muted") }
			if string.sub(entry.source, 1, 7) == "http://" or string.sub(entry.source, 1, 8) == "https://" then
				table.insert(spans, ui.link(entry.source, entry.source))
			else
				table.insert(spans, ui.span(entry.source, "muted"))
			end
			table.insert(body, ui.text(spans))
		end
	end
	local manage: { any } = {
		{ text = if entry.builtin then "复制为自定义" else "编辑", act = "edit", variant = "quiet", icon = if entry.builtin then "copy" else "pen" },
		{ text = if entry.hidden then "恢复显示" else "屏蔽", act = "hide", variant = "quiet", icon = if entry.hidden then "eye" else "eye-off" },
		{ text = "删除", act = "delete", variant = "quiet", icon = "trash", disabled = if entry.builtin then "预置条目不能删除，可以屏蔽" else nil },
	}
	for _, row in ipairs(kbRows(manage, 80)) do
		table.insert(body, row)
	end
	local foot: { Node } = {
		ui.button("填入", { icon = "corner-down-right", size = "sm", variant = "primary", tone = "accent", actions = { click = "fill" } }),
	}
	if kind == kinds.PROMPT then
		table.insert(foot, ui.button("发送", { icon = "send", size = "sm", actions = { click = "send" } }))
		table.insert(foot, ui.button("复制正文", { icon = "copy", size = "sm", variant = "quiet", actions = { click = "copybody" } }))
	else
		table.insert(foot, ui.button("复制定义", { icon = "copy", size = "sm", variant = "quiet", actions = { click = "copydef" } }))
	end
	table.insert(foot, closeButton())
	return overlayPage("knowledge-detail", "note", if kind == kinds.TERM then "术语详情" else "提示词详情", entry.name, "lg", body, foot, false)
end

local function knowledgeLayer(state: State): Node?
	if state.knowledge.more then
		local kind = kindOf(state)
		local children: { Node } = {
			ui.button(if kind == kinds.PROMPT then "同步命令" else "术语不写命令文件", {
				size = "sm",
				variant = "quiet",
				disabled = if kind == kinds.TERM then "术语永远不绑定命令" else nil,
				actions = { click = "sync" },
			}),
			ui.button(if state.lib.kinds[kind].hideAllPresets then "恢复全部预置" else "屏蔽全部预置", {
				size = "sm",
				variant = "quiet",
				actions = { click = "hideall" },
			}),
		}
		return ui.col({ overlayPage("knowledge-more", "more", "更多", workspace.LABEL[state.workspace], "sm", children, { closeButton() }) })
	end
	if state.knowledge.related then
		local selected = state.knowledge.related.selected or {}
		local items: { any } = {}
		local entries: { any } = {}
		for _, entry in ipairs(kAll(state, kinds.TERM)) do
			if entry.id ~= state.knowledge.draft.id then
				table.insert(entries, entry)
				table.insert(items, {
					label = entry.name,
					detail = entry.category,
					value = entry.nameEn or "",
					icon = if selected[entry.id] then "check" else "note",
				})
			end
		end
		local list = ui.list(items)
		local kids = list.c or {}
		for i, entry in ipairs(entries) do
			if kids[i] then
				local p: { [string]: any } = kids[i].p or {}
				p.key = entry.id
				kids[i].p = p
			end
		end
		local lp: { [string]: any } = list.p or {}
		lp.key = "related"
		lp.max = { lines = 14 }
		list.p = lp
		return ui.col({ overlayPage("related", "link", "相关术语", "选中后点完成", "md", { list }, {
			ui.button("完成", { size = "sm", variant = "primary", actions = { click = "related-done" } }),
		}) })
	end
	if state.knowledge.detail then
		local node = knowledgeDetailOverlay(state)
		return if node then ui.col({ node }) else nil
	end
	return nil
end

M.configure = function(d: { sendAction: any, readResult: any })
	deps = d
end
M.view = knowledgeView
M.dock = knowledgeDock
M.layer = knowledgeLayer
M.key = knowledgeKey
M.event = knowledgeEvent
M.writeSummary = writeSummary
M.kindOf = kindOf
M.all = kAll

return M
