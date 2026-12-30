--!strict
-- knowledge-core tests; bundled with modules by test/build.sh.

local kvStore: { [string]: any } = {}
local fsFiles: { [string]: string } = {}
local fsDirs: { [string]: boolean } = { ["presets/prompts"] = true, ["presets/terms"] = true }
local logWarnings: { string } = {}
local env = { HOME = "C:/home", USERPROFILE = "C:/home" }

local function dirOf(path: string): string
	return string.match(path, "^(.*)/[^/]*$") or ""
end
local function baseOf(path: string): string
	return string.match(path, "([^/]*)$") or path
end

local tern: any = {
	kv = {
		get = function(key: string): any
			return kvStore[key]
		end,
		set = function(key: string, value: any)
			kvStore[key] = value
		end,
	},
	fs = {
		list = function(dir: string): { string }
			local out: { string } = {}
			for path in pairs(fsFiles) do
				if dirOf(path) == dir or dirOf(path):sub(1, #dir + 1) == dir .. "/" then
					table.insert(out, baseOf(path))
				end
			end
			return out
		end,
		read = function(path: string): string
			assert(fsFiles[path], "missing fixture " .. path)
			return fsFiles[path]
		end,
		exists = function(path: string): boolean
			return fsFiles[path] ~= nil or fsDirs[path] == true
		end,
		write = function(path: string, text: string)
			fsFiles[path] = text
		end,
		mkdir = function(path: string)
			fsDirs[path] = true
		end,
		remove = function(path: string)
			fsFiles[path] = nil
			return true
		end,
	},
	json = {
		decode = function(text: string): any
			return loadstring("return " .. text)()
		end,
	},
	log = { warn = function(_scope: string, msg: string) table.insert(logWarnings, msg) end },
	getenv = function(name: string): string? return env[name] end,
	plugin = { data = "C:/plugin-data/tern-workbench-panel", dir = "C:/plugin" },
	ui = {
		node = function(kind: string, props: any?, children: any?): any
			return { k = kind, p = props or {}, c = children or {} }
		end,
		span = function(text: string, style: string?): any
			return { k = "span", p = { text = text, s = style } }
		end,
		button = function(text: string, props: any?): any
			return { k = "button", p = props or {}, c = { { k = "text", p = { text = text } } } }
		end,
	},
}

-- ==== MODULES ====

local passed = 0
local failed = 0
local function check(ok: boolean, name: string)
	if ok then
		passed += 1
	else
		failed += 1
		print("FAIL " .. name)
	end
end
local function eq(a: any, b: any, name: string)
	check(a == b, name .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")")
end

-- kinds
eq(#kinds.categoriesOf(kinds.TERM), 5, "term has five categories")
check(kinds.isCategory(kinds.TERM, "测试"), "测试 is a term category")
check(not kinds.isCategory(kinds.TERM, "编程"), "prompt category is not a term category")

-- term preset parse
local valid = "---\nid: t\nname: 测试\nnameEn: test\nlabels: a, b, c, d\ncategory: 测试\nsummary: 定义\nsource: https://example.com\nrelated: x, y\n---\n## 为什么重要\n内容\n"
local t = terms.parsePreset("t", valid)
check(t ~= nil, "term parses")
if t then
	eq(t.category, "测试", "term category")
	eq(#t.labels, 3, "labels capped at 3")
	eq(#t.related, 2, "related split")
end
check(terms.parsePreset("bad", "---\nname: x\n---\n") == nil, "term without summary rejected")
check(terms.validate({ name = "x", summary = "y", category = "测试" }) == nil, "term validation accepts")
check(terms.validate({ name = "x", summary = "", category = "测试" }) ~= nil, "term validation rejects empty summary")

-- v1 library normalization
kvStore.library = {
	custom = { c1 = { name = "旧模板", labels = { "a" }, body = "b", command = "old", category = "编程" } },
	hidden = { c1 = true },
	hideAllPresets = false,
	order = { ["编程"] = { "c1" } },
	files = { c1 = "old" },
	nextId = 2,
	seq = 9,
}
local lib = library.read()
eq(lib.version, 2, "v1 normalizes to v2")
check(lib.kinds.prompt.custom.c1 ~= nil, "v1 custom moved under prompt")
eq(lib.kinds.prompt.custom.c1.name, "旧模板", "custom name kept")
eq(lib.kinds.prompt.hidden.c1, true, "hidden moved")
eq(lib.nextId, 2, "nextId kept")
eq(lib.seq, 9, "legacy seq kept")

-- catalog parses real fixtures
fsFiles["presets/prompts/p.md"] = "---\nid: p\nname: 提示\nlabels: a, b\ncategory: 编程\n---\n正文\n"
fsFiles["presets/terms/t.md"] = "---\nid: t\nname: 术语\nnameEn: term\nlabels: a\ncategory: 测试\nsummary: 定义\n---\n## 为什么重要\n正文\n"
catalog.reload()
eq(#catalog.load("prompt").entries, 1, "prompt catalog")
eq(#catalog.load("term").entries, 1, "term catalog")
eq(#catalog.load("term").errors, 0, "term catalog errors")

-- filter
local lib2 = library.empty()
local visible = filter.visible("term", catalog.load("term").entries, lib2, { scope = "all", showHidden = false })
eq(#visible, 1, "filter returns term")
eq(visible[1].id, "t", "filter id")
local q = filter.visible("term", catalog.load("term").entries, lib2, { scope = "all", showHidden = false, query = "TERM" })
eq(#q, 1, "filter matches nameEn")

-- next custom id collision
lib2.kinds.term.custom.t1 = { id = "t1", name = "x", summary = "y", category = "测试" }
eq(library.nextCustomId(lib2, "term"), "t2", "next id skips collision")

-- migration
kvStore = {}
fsFiles["C:/plugin-data/tern-prompt-panel/kv.json"] = '{ library = { custom = { c9 = { name = "迁移", labels = {}, body = "b", command = "mig", category = "编程" } }, hidden = {}, hideAllPresets = false, order = {}, files = {}, nextId = 10, seq = 4 } }'
local ok = migrate.run()
check(ok, "migration runs")
eq(kvStore.wb_migrated, true, "migration marker")
eq(kvStore.wb_seq, 4, "migration initializes wb_seq")
local migrated = library.read()
check(migrated.kinds.prompt.custom.c9 ~= nil, "migration imported prompt")

-- tracker: GraphQL 形状的票字段
local graphTicket = tracker.parseIssue({
	number = 7,
	title = "图谱票",
	state = "OPEN",
	url = "https://example.com/7",
	body = "",
	labels = { nodes = { { name = "bug", color = "D73A4A" }, { name = "wayfinder:task", color = "" } } },
	author = { login = "alice" },
	updatedAt = "2026-01-02T03:04:05Z",
	stateReason = "completed",
	milestone = { title = "M1" },
	assignees = { nodes = { { login = "carol" } } },
	blockedBy = { nodes = {} },
})
check(graphTicket ~= nil, "graph ticket parses")
if graphTicket then
	eq(#graphTicket.labels, 2, "graph labels count")
	eq(graphTicket.labelColors.bug, "d73a4a", "graph label color normalized")
	eq(graphTicket.author, "alice", "graph author")
	eq(graphTicket.updatedAt, "2026-01-02T03:04:05Z", "graph updatedAt")
	eq(graphTicket.stateReason, "completed", "graph stateReason")
	eq(graphTicket.milestone, "M1", "graph milestone")
	eq(graphTicket.type, "task", "graph ticket type")
end

-- tracker: REST 形状的票字段
local restTicket = tracker.parseIssue({
	number = 8,
	title = "REST 票",
	state = "CLOSED",
	url = "https://example.com/8",
	body = "b",
	user = { login = "bob" },
	created_at = "2026-01-01T00:00:00Z",
	updated_at = "2026-01-02T00:00:00Z",
	state_reason = "not_planned",
	labels = { { name = "bug", color = "d73a4a" } },
	assignees = { { login = "carol" } },
	milestone = { title = "M2" },
})
check(restTicket ~= nil, "rest ticket parses")
if restTicket then
	eq(restTicket.author, "bob", "rest author")
	eq(restTicket.createdAt, "2026-01-01T00:00:00Z", "rest createdAt")
	eq(restTicket.updatedAt, "2026-01-02T00:00:00Z", "rest updatedAt")
	eq(restTicket.stateReason, "not_planned", "rest stateReason")
	eq(restTicket.milestone, "M2", "rest milestone")
	eq(restTicket.labelColors.bug, "d73a4a", "rest label color")
	eq(restTicket.assignees[1], "carol", "rest assignee")
end
local flatAuthor = tracker.parseIssue({
	number = 9,
	title = "扁平作者",
	state = "OPEN",
	url = "https://example.com/9",
	author = "dave",
})
check(flatAuthor ~= nil, "flat author ticket parses")
if flatAuthor then
	eq(flatAuthor.author, "dave", "rest payload author string")
end
eq(tracker.orderDirection(true), "DESC", "newest direction")
eq(tracker.orderDirection(false), "ASC", "oldest direction")
local mergedIssues = tracker.mergeIssues(
	{ { number = 1 }, { number = 2 } },
	{ { number = 2 }, { number = 3 }, { number = 3 } }
)
eq(#mergedIssues, 3, "mergeIssues dedupes incoming pages")
eq(mergedIssues[1].number, 1, "mergeIssues keeps page order")
eq(mergedIssues[3].number, 3, "mergeIssues appends new numbers")

local resetPlan = tracker.planClosedPage(true, true, false, "old-cursor", false)
check(resetPlan ~= nil and resetPlan.reset == true and resetPlan.direction == "DESC" and resetPlan.cursor == nil, "reset plan restarts DESC without cursor")
local keepPlan = tracker.planClosedPage(false, false, false, "cursor-2", true)
check(keepPlan ~= nil and keepPlan.reset == false and keepPlan.direction == "ASC" and keepPlan.cursor == "cursor-2", "continuation plan keeps direction and cursor")
local mismatchPlan = tracker.planClosedPage(false, false, true, "cursor-old", true)
check(mismatchPlan ~= nil and mismatchPlan.reset == true and mismatchPlan.direction == "ASC" and mismatchPlan.cursor == nil, "direction mismatch resets page")
local cursorPlan = tracker.planClosedPage(false, true, true, nil, true)
check(cursorPlan ~= nil and cursorPlan.reset == true and cursorPlan.direction == "DESC", "missing cursor resets page")
check(tracker.planClosedPage(false, true, true, "cursor-1", false) == nil, "no next page skips fetch")

-- boardstate: 缓存校验与回退、快照合并、已关分页计划、详情查找
local bsOpen = {
	{ number = 1, title = "open", state = "OPEN" },
	{ number = 2, title = "dup", state = "OPEN" },
}
local bsClosed = {
	{ number = 2, title = "dup", state = "CLOSED" },
	{ number = 3, title = "closed", state = "CLOSED" },
}
local bsMerged = boardstate.mergeIssues(bsOpen, bsClosed)
eq(#bsMerged, 3, "boardstate merge dedupes")
local bsMergedNum = {}
for _, raw in ipairs(bsMerged) do
	bsMergedNum[raw.number] = raw.state
end
eq(bsMergedNum[2], "CLOSED", "boardstate merge prefers closed snapshot")

local bsBuilt = boardstate.build({
	{ number = 10, title = "map", state = "OPEN", labels = { nodes = { { name = "wayfinder:map" } } } },
	{ number = 11, title = "kid", state = "OPEN", parent = { number = 10 } },
}, {})
eq(#bsBuilt.maps, 1, "boardstate build map")
eq(#bsBuilt.tickets, 1, "boardstate build ticket")
eq(#bsBuilt.maps[1].tickets, 1, "boardstate build map child")

local function blankBoard()
	return {
		repo = "o/r",
		tickets = {},
		maps = {},
		openIssues = {},
		closedIssues = {},
		closedCursor = "cur",
		closedSortNewest = false,
		closedHasNext = true,
		closedLoading = true,
		loading = true,
		fetchedAtSec = nil,
		legacyFetchedAt = "old",
	}
end
local bsCache = blankBoard()
check(boardstate.applyCache(bsCache, "o/r", {
	repo = "o/r",
	issues = { { number = 1, state = "OPEN" }, { number = 2, state = "CLOSED" } },
	fetchedAtSec = 100,
}), "boardstate apply cache")
eq(#bsCache.tickets, 2, "boardstate cache tickets")
eq(bsCache.fetchedAtSec, 100, "boardstate cache fetchedAt")
eq(bsCache.closedCursor, nil, "boardstate cache resets cursor")
check(not bsCache.loading and not bsCache.closedLoading and not bsCache.closedHasNext, "boardstate cache clears loading")
check(not boardstate.applyCache(blankBoard(), "x/y", {
	repo = "o/r",
	issues = {},
	fetchedAtSec = 100,
}), "boardstate rejects other repo")

local bsOld = {
	repo = "o/r",
	issues = { { number = 9, state = "OPEN" } },
	fetchedAtSec = 90,
}
check(not boardstate.applyCache(bsCache, "o/r", bsOld), "boardstate rejects older cache")
eq(bsCache.fetchedAtSec, 100, "boardstate keeps newer fetchedAt")
check(not boardstate.applyCache(bsCache, "o/r", { repo = "o/r", issues = {} }), "boardstate rejects untimed cache with data")
check(boardstate.applyCache(bsCache, "o/r", {
	repo = "o/r",
	issues = { { number = 7, state = "OPEN" } },
	fetchedAtSec = 110,
}), "boardstate applies newer cache")
eq(#bsCache.tickets, 1, "boardstate newer cache tickets")

local bsLegacy = blankBoard()
check(boardstate.applyCache(bsLegacy, "o/r", {
	repo = "o/r",
	issues = { { number = 5, state = "OPEN" } },
	fetchedAt = "2026-01-01 00:00",
}), "boardstate applies legacy cache when empty")
eq(bsLegacy.fetchedAtSec, nil, "boardstate legacy cache has no seconds")
eq(bsLegacy.legacyFetchedAt, "2026-01-01 00:00", "boardstate legacy cache label")

local bsRec = boardstate.cacheRecord("o/r", {}, 100, nil, nil)
check(bsRec ~= nil and bsRec.fetchedAtSec == 100 and bsRec.startedAtSec == 100, "boardstate cache record defaults start")
check(boardstate.cacheRecord("o/r", {}, 100, 50, { repo = "o/r", fetchedAtSec = 101, startedAtSec = 40 }) == nil, "boardstate blocks older fetchedAt")
check(boardstate.cacheRecord("o/r", {}, 100, 50, { repo = "o/r", fetchedAtSec = 90, startedAtSec = 60 }) == nil, "boardstate blocks older start")
check(boardstate.cacheRecord("o/r", {}, 100, 50, { repo = "o/r", fetchedAtSec = 90, startedAtSec = 40 }) ~= nil, "boardstate allows newer snapshot")
check(boardstate.cacheRecord("o/r", {}, 100, 50, { repo = "other/repo", fetchedAtSec = 200, startedAtSec = 200 }) ~= nil, "boardstate replaces other repo")

local bsPlan = boardstate.closedPlan(true, false, "old", true)
check(bsPlan ~= nil and bsPlan.reset and bsPlan.direction == "DESC" and bsPlan.cursor == nil, "boardstate closed reset fixed DESC")
local bsCont = boardstate.closedPlan(false, true, "c1", true)
check(bsCont ~= nil and not bsCont.reset and bsCont.direction == "DESC" and bsCont.cursor == "c1", "boardstate closed continue DESC")
local bsMismatch = boardstate.closedPlan(false, false, "c1", true)
check(bsMismatch ~= nil and bsMismatch.reset and bsMismatch.direction == "DESC", "boardstate closed legacy mismatch resets DESC")
check(boardstate.closedPlan(false, true, "c1", false) == nil, "boardstate closed no next page")

local bsBase = { { number = 1 }, { number = 2 } }
local bsMergedClosed = boardstate.mergeClosedPage(true, bsBase, { { number = 2 }, { number = 3 } }, true, "cur", 10)
eq(#bsMergedClosed.issues, 2, "boardstate closed reset replaces base")
eq(bsMergedClosed.cursor, "cur", "boardstate closed cursor")
eq(bsMergedClosed.hasNext, true, "boardstate closed has next")
local bsNoNew = boardstate.mergeClosedPage(false, bsBase, { { number = 2 } }, true, "cur", 10)
eq(#bsNoNew.issues, 2, "boardstate closed dedupe")
eq(bsNoNew.hasNext, false, "boardstate closed no new stops paging")
local bsCapped = boardstate.mergeClosedPage(false, bsBase, { { number = 3 }, { number = 4 }, { number = 5 } }, true, "cur", 3)
eq(#bsCapped.issues, 3, "boardstate closed cap")
eq(bsCapped.hasNext, false, "boardstate closed cap stops paging")

check(boardstate.findTicket(bsBuilt.tickets, bsBuilt.maps, "11") ~= nil, "boardstate find ticket in list")
check(boardstate.findTicket(bsBuilt.tickets, bsBuilt.maps, "missing") == nil, "boardstate missing ticket")
check(boardstate.findMap(bsBuilt.maps, "10") ~= nil, "boardstate find map")
check(boardstate.findMap(bsBuilt.maps, "missing") == nil, "boardstate missing map")

local boardOverlay = overlay.page("board-ticket", "check", "票详情", "", "lg", {}, { { k = "button" } })
eq(boardOverlay.p.foot, "layer.board-ticket.foot", "overlay foot id follows overlay key")
local boardFoot = boardOverlay.c[#boardOverlay.c]
eq(boardFoot.p.key, "foot", "overlay foot row key")
eq(#boardFoot.c, 1, "overlay foot row keeps actions")
local knowledgeOverlay = overlay.page("knowledge-detail", "note", "提示词详情", "", "lg", {}, {})
eq(knowledgeOverlay.p.foot, "layer.knowledge-detail.foot", "knowledge overlay foot id follows key")

-- boardfilter: 颜色分桶
eq(boardfilter.labelTone("#d73a4a"), "error", "tone red")
eq(boardfilter.labelTone("#0e8a16"), "success", "tone green")
eq(boardfilter.labelTone("#1d76db"), "info", "tone blue")
eq(boardfilter.labelTone("#6f42c1"), "accent", "tone purple")
eq(boardfilter.labelTone("#fbca04"), "warning", "tone yellow")
eq(boardfilter.labelTone("#ededed"), "muted", "tone gray")
eq(boardfilter.labelTone(nil), "muted", "tone nil")

-- boardfilter: normalize 与过滤判定
local badFilter = boardfilter.normalize({ state = "bogus", queue = "nope", labels = "x" })
eq(badFilter.state, "all", "normalize invalid state")
eq(badFilter.queue, "all", "normalize invalid queue")
eq(#badFilter.labels, 0, "normalize invalid labels")
local okFilter = boardfilter.normalize({ state = "open", queue = "blocked", labels = { "a", "a", "", 3, "b" } })
eq(okFilter.state, "open", "normalize valid state")
eq(okFilter.queue, "blocked", "normalize valid queue")
eq(#okFilter.labels, 2, "normalize labels deduped")
eq(okFilter.labels[1], "a", "normalize label 1")
eq(okFilter.labels[2], "b", "normalize label 2")
eq(boardfilter.effectiveQueue({ state = "closed", queue = "assigned", labels = {} }), "all", "closed effective queue")
check(boardfilter.matchesLabels({ "a", "b" }, { "a", "b" }), "labels AND matches")
check(not boardfilter.matchesLabels({ "a" }, { "a", "b" }), "labels AND missing")
check(boardfilter.stateMatches("OPEN", "all"), "state all open")
check(boardfilter.stateMatches("CLOSED", "all"), "state all closed")
check(boardfilter.stateMatches("OPEN", "open"), "state open match")
check(not boardfilter.stateMatches("CLOSED", "open"), "state open reject")
check(boardfilter.stateMatches("CLOSED", "closed"), "state closed match")
check(not boardfilter.stateMatches("OPEN", "closed"), "state closed reject")

local openTicket = { id = "2", state = "OPEN", assignees = {}, blockedBy = {} }
local assignedTicket = { id = "4", state = "OPEN", assignees = { "alice" }, blockedBy = {} }
local blockedTicket = { id = "3", state = "OPEN", assignees = {}, blockedBy = { "2" } }
local closedTicket = { id = "5", state = "CLOSED", assignees = {}, blockedBy = {} }
local byId = { ["2"] = openTicket }
check(boardfilter.matchesQueue(openTicket, "claimable", byId), "queue claimable")
check(not boardfilter.matchesQueue(openTicket, "assigned", byId), "queue open not assigned")
check(boardfilter.matchesQueue(assignedTicket, "assigned", byId), "queue assigned")
check(not boardfilter.matchesQueue(assignedTicket, "claimable", byId), "queue assigned not claimable")
check(boardfilter.matchesQueue(blockedTicket, "blocked", byId), "queue blocked")
check(not boardfilter.matchesQueue(blockedTicket, "claimable", byId), "queue blocked not claimable")
check(not boardfilter.matchesQueue(closedTicket, "claimable", byId), "queue closed none 1")
check(not boardfilter.matchesQueue(closedTicket, "assigned", byId), "queue closed none 2")
check(not boardfilter.matchesQueue(closedTicket, "blocked", byId), "queue closed none 3")

local toggled = boardfilter.toggleLabel({}, "a")
eq(#toggled, 1, "toggle add")
eq(toggled[1], "a", "toggle add value")
toggled = boardfilter.toggleLabel(toggled, "b")
eq(#toggled, 2, "toggle add second")
toggled = boardfilter.toggleLabel(toggled, "a")
eq(#toggled, 1, "toggle remove")
eq(toggled[1], "b", "toggle remove value")

-- timeline: 解析、合并、评论计数与页脚
local parsed = timeline.parse({
	{ event = "commented", id = 11, user = { login = "alice" }, created_at = "2026-01-01T00:00:00Z", body = "hello", author_association = "OWNER" },
	{ event = "labeled", id = 12, user = { login = "bob" }, created_at = "2026-01-01T00:01:00Z", label = { name = "bug" } },
	{ event = "closed", id = 13, user = { login = "bob" }, created_at = "2026-01-01T00:02:00Z", state_reason = "not_planned" },
	{ event = "assigned", id = 14, user = { login = "bob" }, created_at = "2026-01-01T00:03:00Z", assignee = { login = "carol" } },
	{ event = "cross-referenced", id = 15, source = { issue = { number = 42, title = "上游" } } },
	{ event = "mystery", id = 16, user = { login = "eve" } },
})
check(parsed ~= nil, "timeline parses")
if parsed then
	eq(#parsed, 6, "timeline count")
	eq(parsed[1].kind, "comment", "timeline comment kind")
	eq(parsed[1].id, "c:11", "timeline comment id")
	eq(parsed[1].body, "hello", "timeline comment body")
	eq(parsed[1].association, "OWNER", "timeline comment association")
	eq(parsed[1].icon, "message", "timeline comment icon")
	eq(parsed[2].kind, "event", "timeline event kind")
	eq(parsed[2].id, "e:12", "timeline event id")
	eq(parsed[2].summary, "添加了标签 bug", "timeline labeled summary")
	eq(parsed[2].icon, "file", "timeline labeled icon")
	eq(parsed[3].summary, "关闭了这张票（不计划）", "timeline closed summary")
	eq(parsed[3].icon, "check", "timeline closed icon")
	eq(parsed[4].summary, "指派给 @carol", "timeline assigned summary")
	eq(parsed[4].icon, "pr", "timeline assigned icon")
	eq(parsed[5].summary, "关联 #42 上游", "timeline xref summary")
	eq(parsed[5].icon, "link", "timeline xref icon")
	eq(parsed[6].summary, "事件 mystery", "timeline unknown summary")
	eq(parsed[6].icon, "info", "timeline unknown icon")
	check(timeline.parse("nope") == nil, "timeline rejects non-table")
	local merged = timeline.merge(parsed, {
		parsed[1],
		{ id = "e:99", kind = "event", icon = "info", summary = "新事件" },
	})
	eq(#merged, 7, "timeline merge dedupes")
	eq(timeline.commentsOf(parsed), 1, "timeline comments count")
	eq(timeline.footerText(3, 1, nil), "已显示 3 条", "timeline footer no total")
	eq(timeline.footerText(3, 1, 5), "已显示 3 条 · 评论 1 / 5", "timeline footer with total")
end

-- autorefresh: 间隔选项与计时判定
eq(autorefresh.DEFAULT_SEC, 300, "autorefresh default 300")
eq(autorefresh.normalize(nil), 300, "autorefresh normalize nil")
eq(autorefresh.normalize("bad"), 300, "autorefresh normalize bad")
eq(autorefresh.normalize(999), 300, "autorefresh normalize unknown")
eq(autorefresh.normalize(0), 0, "autorefresh normalize off")
eq(autorefresh.parse("600"), 600, "autorefresh parse string")
eq(autorefresh.parse(60), 60, "autorefresh parse number")
eq(autorefresh.parse("bad"), nil, "autorefresh parse bad")
eq(autorefresh.parse("61"), nil, "autorefresh parse unknown string")
eq(autorefresh.label(60), "1 分钟", "autorefresh label 60")
eq(autorefresh.label(999), "5 分钟", "autorefresh label fallback")
local function wait(args)
	return autorefresh.waitSec(args)
end
local baseWait = {
	focused = true,
	onBoard = true,
	intervalSec = 300,
	now = 10000,
	lastLoadAt = 9900,
	loading = false,
}
eq(wait({ focused = false, onBoard = true, intervalSec = 300, now = 10000, lastLoadAt = 9900, loading = false }), nil, "wait unfocused")
eq(wait({ focused = true, onBoard = false, intervalSec = 300, now = 10000, lastLoadAt = 9900, loading = false }), nil, "wait not on board")
eq(wait({ focused = true, onBoard = true, intervalSec = 0, now = 10000, lastLoadAt = 9900, loading = false }), nil, "wait off")
eq(wait({ focused = true, onBoard = true, intervalSec = 300, now = nil, lastLoadAt = 9900, loading = false }), nil, "wait no clock")
eq(wait({ focused = true, onBoard = true, intervalSec = 300, now = 10000, lastLoadAt = 9900, loading = true }), 1, "wait loading")
eq(wait({ focused = true, onBoard = true, intervalSec = 300, now = 10000, lastLoadAt = 9900, loading = false, cooldownUntil = 10030, cooldownRepo = "a/b", repo = "a/b" }), 31, "wait cooldown same repo")
eq(wait({ focused = true, onBoard = true, intervalSec = 300, now = 10000, lastLoadAt = 9900, loading = false, cooldownUntil = 10030, cooldownRepo = "a/b", repo = "c/d" }), 200, "wait cooldown other repo")
eq(wait({ focused = true, onBoard = true, intervalSec = 300, now = 10000, lastLoadAt = 9900, loading = false, cooldownUntil = 10030, cooldownRepo = nil, repo = "c/d" }), 31, "wait cooldown no repo")
eq(wait({ focused = true, onBoard = true, intervalSec = 60, now = 10000, lastLoadAt = 9900, loading = false, cooldownUntil = 20000, cooldownRepo = "a/b", repo = "a/b" }), 60, "wait cooldown clamps interval")
eq(wait({ focused = true, onBoard = true, intervalSec = 300, now = 10000, lastLoadAt = nil, loading = false }), 0, "wait no last load")
eq(wait({ focused = true, onBoard = true, intervalSec = 300, now = 10000, lastLoadAt = 9000, loading = false }), 0, "wait elapsed due")
eq(wait(baseWait), 200, "wait remaining before due")

-- askresult: try_ask 状态归类
local accepted = askresult.classify(true, { status = "accepted" })
check(accepted.ok and not accepted.queued, "ask accepted")
local queued = askresult.classify(true, { status = "queued" })
check(queued.ok and queued.queued, "ask queued")
local busy = askresult.classify(true, { status = "busy" })
check(not busy.ok and not busy.queued and busy.detail ~= nil, "ask busy")
local exited = askresult.classify(true, { status = "exited" })
eq(exited.detail, "agent 已退出。", "ask exited detail")
local callErr = askresult.classify(false, "boom")
check(not callErr.ok and callErr.detail == "boom", "ask call error")
local unknown = askresult.classify(true, { status = "other" })
check(not unknown.ok and unknown.detail == "agent 拒绝接收", "ask unknown status")
local malformed = askresult.classify(true, nil)
check(not malformed.ok, "ask malformed result")

-- skills: 外部技能组、泳道与技能包清单一致
local function checkSameNames(label: string, expected: { string }, actual: { string })
	eq(#actual, #expected, label .. " count")
	local seen: { [string]: boolean } = {}
	for _, name in ipairs(actual) do
		seen[name] = true
	end
	for _, name in ipairs(expected) do
		check(seen[name] == true, label .. " covers " .. name)
	end
end

local function checkSkillCatalog()
	local groups: { [string]: typeof(extra.GROUPS[1]) } = {}
	for _, group in ipairs(extra.GROUPS) do
		groups[group.id] = group
	end
	local cursorGroup = groups["cursor"]
	local oilGroup = groups["oil"]
	check(cursorGroup ~= nil, "skills cursor group exists")
	check(oilGroup ~= nil, "skills oil group exists")
	if cursorGroup == nil or oilGroup == nil then
		return
	end
	eq(#cursorGroup.names, 18, "skills cursor names count")
	local cursorNames: { [string]: boolean } = {}
	for _, name in ipairs(cursorGroup.names) do
		check(not cursorNames[name], "skills cursor name unique " .. name)
		cursorNames[name] = true
		check(extra.summaryFor(name) ~= nil, "skills cursor summary " .. name)
	end
	eq(#oilGroup.names, 4, "skills oil names count")
	for _, name in ipairs(oilGroup.names) do
		check(extra.summaryFor(name) ~= nil, "skills oil summary " .. name)
	end

	local cursorPack = packs.byId("cursor-plugins")
	check(cursorPack ~= nil and cursorPack.skillNames ~= nil, "skills cursor pack exists")
	if cursorPack ~= nil and cursorPack.skillNames ~= nil then
		checkSameNames("skills cursor pack", cursorGroup.names, cursorPack.skillNames)
	end

	local oilPack = packs.byId("oil-dev-skills")
	check(oilPack ~= nil and oilPack.skillNames ~= nil, "skills oil pack exists")
	local creatorPack = packs.byId("oil-skill-creator")
	check(creatorPack ~= nil and creatorPack.skillName == "oil-skill-creator", "skills oil-skill-creator pack exists")
	if oilPack ~= nil and oilPack.skillNames ~= nil and creatorPack ~= nil and creatorPack.skillName then
		local expected: { string } = {}
		for _, name in ipairs(oilPack.skillNames) do
			table.insert(expected, name)
		end
		table.insert(expected, creatorPack.skillName)
		checkSameNames("skills oil group", expected, oilGroup.names)
	end

	local function laneIdsOf(list: { any }): { [string]: { string } }
		local out: { [string]: { string } } = {}
		for _, lane in ipairs(list) do
			local seen: { [string]: boolean } = {}
			for _, name in ipairs(lane.skills) do
				check(not seen[name], "skills lane unique " .. lane.id .. " " .. name)
				seen[name] = true
				if not out[name] then
					out[name] = {}
				end
				table.insert(out[name], lane.id)
			end
		end
		return out
	end
	local function hasLane(ids: { string }?, laneId: string): boolean
		if not ids then
			return false
		end
		for _, id in ipairs(ids) do
			if id == laneId then
				return true
			end
		end
		return false
	end

	local allNames: { string } = {}
	for _, name in ipairs(cursorGroup.names) do
		table.insert(allNames, name)
	end
	for _, name in ipairs(oilGroup.names) do
		table.insert(allNames, name)
	end
	for _, name in ipairs({ "answer-me-with-html", "find-skills", "design-taste-frontend", "vibehub", "unknown-skill", "teach" }) do
		table.insert(allNames, name)
	end
	local input: { any } = {}
	for _, name in ipairs(allNames) do
		table.insert(input, { name = name })
	end

	local flow = lanes.groupSkills("flow", input)
	local scenario = lanes.groupSkills("scenario", input)
	local flowIds = { "entry", "planning", "implementation", "verification", "delivery", "retrospective", "side" }
	eq(#flow, #flowIds, "skills flow lane count")
	for i, id in ipairs(flowIds) do
		eq(flow[i].id, id, "skills flow lane id " .. tostring(i))
		check(flow[i].hint ~= nil and flow[i].hint ~= "", "skills flow lane hint " .. id)
	end
	local scenarioIds = { "planning-research", "frontend-ui", "backend-data", "testing-debug", "review-delivery", "docs-office", "governance", "other" }
	eq(#scenario, #scenarioIds, "skills scenario lane count")
	for i, id in ipairs(scenarioIds) do
		eq(scenario[i].id, id, "skills scenario lane id " .. tostring(i))
		check(scenario[i].hint ~= nil and scenario[i].hint ~= "", "skills scenario lane hint " .. id)
	end

	local flowByName = laneIdsOf(flow)
	local scenarioByName = laneIdsOf(scenario)
	for _, name in ipairs(cursorGroup.names) do
		check(flowByName[name] ~= nil, "skills flow covers " .. name)
		check(scenarioByName[name] ~= nil, "skills scenario covers " .. name)
	end
	for _, name in ipairs(oilGroup.names) do
		check(flowByName[name] ~= nil, "skills flow covers " .. name)
		check(scenarioByName[name] ~= nil, "skills scenario covers " .. name)
	end
	for _, name in ipairs({ "answer-me-with-html", "find-skills", "design-taste-frontend", "vibehub" }) do
		check(flowByName[name] ~= nil, "skills flow covers " .. name)
		check(scenarioByName[name] ~= nil, "skills scenario covers " .. name)
	end

	check(hasLane(scenarioByName["control-ui"], "frontend-ui"), "skills scenario control-ui frontend-ui")
	check(hasLane(scenarioByName["control-ui"], "testing-debug"), "skills scenario control-ui testing-debug")
	check(hasLane(scenarioByName["oil-refactor"], "backend-data"), "skills scenario oil-refactor backend-data")
	check(hasLane(flowByName["verify-this"], "verification"), "skills flow verify-this verification")
	check(hasLane(scenarioByName["verify-this"], "testing-debug"), "skills scenario verify-this testing-debug")
	check(hasLane(scenarioByName["verify-this"], "review-delivery"), "skills scenario verify-this review-delivery")
	check(hasLane(flowByName["oil-govern"], "retrospective"), "skills flow oil-govern retrospective")
	check(hasLane(scenarioByName["oil-govern"], "governance"), "skills scenario oil-govern governance")

	-- 未映射只进兜底泳道一次
	eq(#(flowByName["unknown-skill"] or {}), 1, "skills flow unknown count")
	check(hasLane(flowByName["unknown-skill"], "side"), "skills flow unknown side")
	eq(#(scenarioByName["unknown-skill"] or {}), 1, "skills scenario unknown count")
	check(hasLane(scenarioByName["unknown-skill"], "other"), "skills scenario unknown other")

	-- teach 在流程轴故意不映射：只落兜底；场景轴归文档
	eq(#(flowByName["teach"] or {}), 1, "skills flow teach count")
	check(hasLane(flowByName["teach"], "side"), "skills flow teach side")
	check(hasLane(scenarioByName["teach"], "docs-office"), "skills scenario teach docs-office")
end
checkSkillCatalog()

-- builtin: manifest 解析校验
local bManifest = {
	schema = 1,
	skills = {
		{ name = "blast-radius", group = "cursor", repo = "cursor/plugins", path = "pstack/skills/blast-radius", baseCommit = "1111111111111111111111111111111111111111", license = "MIT" },
		{ name = "oil-explore", group = "oil", repo = "oil-oil/oil-dev-skills", path = "skills/oil-explore", baseCommit = "2222222222222222222222222222222222222222", license = "MIT" },
	},
}
local bParsed, bErr = builtin.parse(bManifest)
check(bParsed ~= nil and bErr == nil, "builtin manifest parses")
if bParsed then
	eq(#bParsed.entries, 2, "builtin entries order")
	eq(bParsed.entries[1].name, "blast-radius", "builtin entry first")
	eq(bParsed.entries[2].group, "oil", "builtin entry group")
	eq(bParsed.byName["oil-explore"].path, "skills/oil-explore", "builtin index by name")
end
local bMissing, bMissingErr = builtin.parse({ schema = 1, skills = { { name = "x", group = "oil", repo = "r", path = "p", license = "MIT" } } })
check(bMissing == nil and bMissingErr ~= nil, "builtin rejects missing field")
local bGroup, bGroupErr = builtin.parse({ schema = 1, skills = { { name = "x", group = "unknown", repo = "r", path = "p", baseCommit = "1", license = "MIT" } } })
check(bGroup == nil and bGroupErr ~= nil, "builtin rejects unknown group")
local bDup, bDupErr = builtin.parse({ schema = 1, skills = {
	{ name = "x", group = "oil", repo = "r", path = "p", baseCommit = "1", license = "MIT" },
	{ name = "x", group = "cursor", repo = "r", path = "p", baseCommit = "1", license = "MIT" },
} })
check(bDup == nil and bDupErr ~= nil, "builtin rejects duplicate name")
local bSchema, bSchemaErr = builtin.parse({ schema = 2, skills = {} })
check(bSchema == nil and bSchemaErr ~= nil, "builtin rejects wrong schema")

-- packs: 内置包标记与状态聚合
for _, id in ipairs({ "cursor-plugins", "oil-dev-skills", "oil-skill-creator" }) do
	local pack = packs.byId(id)
	check(pack ~= nil and pack.builtin == true, "packs builtin flag " .. id)
	if pack then
		eq(#pack.install, 0, "packs builtin install empty " .. id)
	end
end
local cursorPackForState = packs.byId("cursor-plugins")
check(cursorPackForState ~= nil, "packs cursor pack for state")
if cursorPackForState then
	local allUnknown = packs.builtinState(cursorPackForState, {
		{ name = "a", baseCommit = "1111111111111111111111111111111111111111", status = "unknown" },
		{ name = "b", baseCommit = "2222222222222222222222222222222222222222", status = "unknown" },
	})
	eq(allUnknown.status, "随插件内置 · 启用状态检查中", "builtinState all unknown")
	check(allUnknown.builtin == true, "builtinState marks builtin")
	check(allUnknown.skills ~= nil and #allUnknown.skills == 2, "builtinState keeps skills")
	local withConflict = packs.builtinState(cursorPackForState, {
		{ name = "a", baseCommit = "1", status = "enabled" },
		{ name = "b", baseCommit = "2", status = "conflict" },
	})
	eq(withConflict.status, "随插件内置 · 已启用 1/2 · 1 个冲突", "builtinState conflict count")
	local normal = packs.builtinState(cursorPackForState, {
		{ name = "a", baseCommit = "1", status = "enabled" },
		{ name = "b", baseCommit = "2", status = "absent" },
		{ name = "c", baseCommit = "3", status = "stale" },
	})
	eq(normal.status, "随插件内置 · 已启用 1/3", "builtinState enabled count")
	local checked = packs.withCheck(withConflict, "v9", false, "2026-01-01 00:00")
	check(checked.builtin == true and checked.skills ~= nil and #checked.skills == 2, "withCheck keeps builtin skills")
	local failedCheck = packs.withCheck(withConflict, nil, true, "2026-01-01 00:00")
	check(failedCheck.builtin == true and failedCheck.skills ~= nil and #failedCheck.skills == 2, "withCheck failed keeps builtin skills")
end
local mattPack = packs.byId("mattpocock")
check(mattPack ~= nil and mattPack.update ~= nil and #mattPack.update == 2, "mattpocock has update commands")
if mattPack then
	local st = packs.stateOf(mattPack, true, "1.3.7", "2026-11-11T07:39:47.069Z")
	eq(st.installedAt, "2026-11-11T07:39:47.069Z", "stateOf keeps installedAt")
	eq(packs.commitNewer(st.installedAt, "2026-12-28T16:13:12Z"), true, "commitNewer detects newer commit")
	eq(packs.commitNewer(st.installedAt, "2026-11-11T07:39:47Z"), false, "commitNewer same second")
	eq(packs.commitNewer(nil, "2026-12-28T16:13:12Z"), nil, "commitNewer missing install time")
	local updated = packs.withCheck(st, "1.3.2", false, "2026-12-30 10:00", "2026-12-28T16:13:12Z")
	eq(updated.status, "待更新", "withCheck newer commit marks pending even if local version higher")
	eq(updated.latestCommit, "2026-12-28T16:13:12Z", "withCheck stores latest commit")
	local fresh = packs.withCheck(st, "1.3.7", false, "2026-12-30 10:00", "2026-11-10T00:00:00Z")
	eq(fresh.status, "已是最新", "withCheck older commit keeps version result")
end
local regParsed = paths.parseRegistryEntry('{"plugins":{"mattpocock-skills@mattpocock":[{"installPath":"C:/p","version":"1.3.7","installedAt":"2026-11-11T07:39:47.069Z","lastUpdated":"2026-11-11T07:39:47.069Z"}]}}', "mattpocock-skills@mattpocock")
check(regParsed ~= nil, "paths registry entry parses")
if regParsed then
	eq(regParsed.installedAt, "2026-11-11T07:39:47.069Z", "paths registry keeps lastUpdated")
end

-- enable: 路径规范化、状态判定、计划与探测解析
local WIN = true
eq(enable.normalizePath("C:\\Plug\\vendor\\skills\\x", WIN), "c:/plug/vendor/skills/x", "enable normalize windows")
eq(enable.normalizePath("\\\\?\\C:\\Plug\\x\\", WIN), "c:/plug/x", "enable normalize strips prefix")
eq(enable.normalizePath("/Plug/X", false), "/Plug/X", "enable normalize posix case kept")
check(enable.isAbsolutePath("/a/b"), "enable absolute unix")
check(enable.isAbsolutePath("C:\\a\\b"), "enable absolute windows")
check(enable.isAbsolutePath("\\\\?\\C:\\a"), "enable absolute stripped prefix")
check(not enable.isAbsolutePath("vendor/skills/x"), "enable relative rejected")
check(enable.isManagedSource("x", "/old/vendor/skills/x", false), "enable managed source suffix")
check(not enable.isManagedSource("x", "vendor/skills/x", false), "enable managed source relative rejected")
check(not enable.isManagedSource("x", "/old/vendor/skills/y", false), "enable managed source name mismatch")
check(not enable.isManagedSource("x", "/old/other/x", false), "enable managed source suffix missing")

local src = "/new/plugin/vendor/skills/foo"
eq(enable.classify({ name = "foo", source = src, exists = false, linkTarget = nil, registered = nil, probeOk = false }, false), "unknown", "enable classify probe failed unknown")
eq(enable.classify({ name = "foo", source = src, exists = false, linkTarget = nil, registered = nil, probeOk = true }, false), "absent", "enable classify absent")
eq(enable.classify({ name = "foo", source = src, exists = true, linkTarget = src, registered = nil, probeOk = true }, false), "enabled", "enable classify enabled")
eq(enable.classify({ name = "foo", source = "C:\\New\\vendor\\skills\\foo", exists = true, linkTarget = "c:/new/vendor/skills/foo", registered = nil, probeOk = true }, true), "enabled", "enable classify windows insensitive")
local oldSrc = "/old/plugin/vendor/skills/foo"
eq(enable.classify({ name = "foo", source = src, exists = true, linkTarget = oldSrc, registered = oldSrc, probeOk = true }, false), "stale", "enable classify stale")
eq(enable.classify({ name = "foo", source = src, exists = false, linkTarget = oldSrc, registered = oldSrc, probeOk = true }, false), "stale", "enable classify stale dangling old managed link")
eq(enable.classify({ name = "foo", source = src, exists = true, linkTarget = "/other/x", registered = nil, probeOk = true }, false), "conflict", "enable classify link elsewhere")
eq(enable.classify({ name = "foo", source = src, exists = false, linkTarget = "/missing/x", registered = nil, probeOk = true }, false), "conflict", "enable classify broken link")
eq(enable.classify({ name = "foo", source = src, exists = true, linkTarget = nil, registered = nil, probeOk = true }, false), "conflict", "enable classify real dir")
eq(enable.classify({ name = "foo", source = src, exists = true, linkTarget = "vendor/skills/foo", registered = "vendor/skills/foo", probeOk = true }, false), "conflict", "enable classify relative registered rejected")
eq(enable.classify({ name = "foo", source = src, exists = true, linkTarget = "/old/vendor/skills/bar", registered = "/old/vendor/skills/bar", probeOk = true }, false), "conflict", "enable classify wrong name registered")

local statusesAll = {
	absent = "absent",
	enabled = "enabled",
	stale = "stale",
	conflict = "conflict",
	unknown = "unknown",
}
local namesAll = { "absent", "enabled", "stale", "conflict", "unknown" }
local planEnable = enable.plan(namesAll, statusesAll, true)
eq(planEnable[1].action, "create", "enable plan absent create")
eq(planEnable[2].action, "noop", "enable plan enabled noop")
eq(planEnable[3].action, "replace", "enable plan stale replace")
eq(planEnable[4].action, "blocked", "enable plan conflict blocked")
eq(planEnable[5].action, "blocked", "enable plan unknown blocked")
local planDisable = enable.plan(namesAll, statusesAll, false)
eq(planDisable[1].action, "noop", "disable plan absent noop")
eq(planDisable[2].action, "remove", "disable plan enabled remove")
eq(planDisable[3].action, "remove", "disable plan stale remove")
eq(planDisable[4].action, "blocked", "disable plan conflict blocked")
eq(planDisable[5].action, "blocked", "disable plan unknown blocked")
local planMissing = enable.plan({ "missing" }, {}, true)
eq(planMissing[1].action, "blocked", "enable plan missing status blocked")

eq(enable.combineStatus("absent", false), "absent", "enable combine absent clean")
eq(enable.combineStatus("absent", true), "conflict", "enable combine absent alt conflict")
eq(enable.combineStatus("enabled", false), "enabled", "enable combine enabled clean")
eq(enable.combineStatus("enabled", true), "conflict", "enable combine enabled alt conflict")
eq(enable.combineStatus("stale", true), "conflict", "enable combine stale alt conflict")
eq(enable.combineStatus("unknown", true), "unknown", "enable combine unknown stays unknown")

local planTakeoverEnable = enable.plan(namesAll, statusesAll, true, true)
eq(planTakeoverEnable[1].action, "create", "enable takeover plan absent create")
eq(planTakeoverEnable[2].action, "noop", "enable takeover plan enabled noop")
eq(planTakeoverEnable[3].action, "replace", "enable takeover plan stale replace")
eq(planTakeoverEnable[4].action, "takeover", "enable takeover plan conflict takeover")
eq(planTakeoverEnable[5].action, "blocked", "enable takeover plan unknown blocked")
local planTakeoverUninstall = enable.plan(namesAll, statusesAll, false, true)
eq(planTakeoverUninstall[1].action, "noop", "uninstall plan absent noop")
eq(planTakeoverUninstall[2].action, "remove", "uninstall plan enabled remove")
eq(planTakeoverUninstall[3].action, "remove", "uninstall plan stale remove")
eq(planTakeoverUninstall[4].action, "uninstall", "uninstall plan conflict uninstall")
eq(planTakeoverUninstall[5].action, "blocked", "uninstall plan unknown blocked")

local probed = enable.parseProbeOutput("foo\tjunction\tC:\\old\\vendor\\skills\\foo\r\nbar\tsymlink\t/target with space/path\nnonlink ignored\nbaz\tbogus\tx\n")
check(probed["foo"] ~= nil and probed["foo"].kind == "junction", "enable probe parse junction")
eq(probed["foo"].target, "C:\\old\\vendor\\skills\\foo", "enable probe parse target")
check(probed["bar"] ~= nil and probed["bar"].target == "/target with space/path", "enable probe parse symlink")
check(probed["baz"] == nil and probed["nonlink ignored"] == nil, "enable probe parse ignores invalid")

local kvParsed = enable.parseKV({ enabled = { a = true, b = false, c = "yes" }, links = { a = "/x", b = "", c = 3 } })
check(kvParsed.enabled.a == true and kvParsed.enabled.b == nil and kvParsed.enabled.c == nil, "enable kv enabled filter")
eq(kvParsed.links.a, "/x", "enable kv links kept")
check(kvParsed.links.b == nil and kvParsed.links.c == nil, "enable kv links filter")
local kvEmpty = enable.parseKV(nil)
eq(kvEmpty.links.a, nil, "enable kv nil empty")
eq(enable.statusLabel("absent"), "未启用", "enable label absent")
eq(enable.statusLabel("enabled"), "已启用", "enable label enabled")
eq(enable.statusLabel("stale"), "待重新启用（指向旧版本）", "enable label stale")
eq(enable.statusLabel("conflict"), "同名路径已被占用，未覆盖", "enable label conflict")
eq(enable.statusLabel("unknown"), "状态检查失败", "enable label unknown")

-- extra: 分组标签
eq(extra.labelFor("cursor"), "土豆姐", "extra label cursor")
eq(extra.labelFor("oil"), "oil", "extra label oil")
eq(extra.labelFor("missing"), "missing", "extra label fallback")

-- enable: 状态色调
eq(enable.statusTone("enabled"), "success", "enable tone enabled")
eq(enable.statusTone("stale"), "warning", "enable tone stale")
eq(enable.statusTone("conflict"), "warning", "enable tone conflict")
eq(enable.statusTone("unknown"), "warning", "enable tone unknown")
eq(enable.statusTone("absent"), "muted", "enable tone absent")

-- load: vendor 是唯一权威，不读取、不回退用户本机副本
local manifestFixture = '{ schema = 1, skills = {'
	.. '{ name = "verify-this", group = "cursor", repo = "cursor/plugins", path = "pstack/skills/verify-this", baseCommit = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", license = "MIT" },'
	.. '{ name = "oil-explore", group = "oil", repo = "oil-oil/oil-dev-skills", path = "skills/oil-explore", baseCommit = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", license = "MIT" }'
	.. '} }'
fsFiles["C:/plugin/vendor/upstreams.json"] = manifestFixture
fsFiles["C:/plugin/vendor/skills/verify-this/SKILL.md"] = "---\nname: verify-this\ndescription: vendor copy\n---\n"
fsFiles["C:/plugin/vendor/skills/oil-explore/SKILL.md"] = "---\nname: oil-explore\ndescription: vendor oil\n---\n"
fsFiles["C:/home/.omp/agent/skills/verify-this/SKILL.md"] = "---\nname: verify-this\ndescription: user copy\n---\n"
fsFiles["C:/home/.agents/skills/oil-explore/SKILL.md"] = "---\nname: oil-explore\ndescription: user oil\n---\n"
local function newLoadState(): load.State
	return { skillVersion = nil, hasSkills = false, showHidden = false, skills = {}, flowLanes = {}, scenarioLanes = {}, root = nil, builtin = {}, builtinOrder = {} }
end
local loadState = newLoadState()
load.load(loadState)
eq(#loadState.builtinOrder, 2, "load builtin order count")
eq(loadState.builtinOrder[1], "verify-this", "load builtin order first")
check(loadState.builtin["verify-this"] ~= nil and loadState.builtin["oil-explore"] ~= nil, "load builtin index")
eq(#loadState.skills, 2, "load only vendor builtin skills")
local loadedByName: { [string]: any } = {}
for _, s in ipairs(loadState.skills) do
	loadedByName[s.name] = s
end
check(loadedByName["verify-this"] ~= nil and loadedByName["verify-this"].builtin == true, "load builtin flag")
eq(loadedByName["verify-this"].description, "vendor copy", "load reads vendor content not user copy")
eq(loadedByName["verify-this"].origin, "土豆姐", "load cursor origin label")
eq(loadedByName["oil-explore"].origin, "oil", "load oil origin label")
eq(loadedByName["oil-explore"].baseCommit, "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", "load baseCommit")
eq(loadedByName["oil-explore"].path, "C:/plugin/vendor/skills/oil-explore/SKILL.md", "load skill path is vendor")

logWarnings = {}
fsFiles["C:/plugin/vendor/upstreams.json"] = '{ schema = 1, skills = { { name = "verify-this" } } }'
local invalidState = newLoadState()
load.load(invalidState)
eq(#invalidState.skills, 0, "load invalid manifest no fallback to user copy")
check(#logWarnings > 0, "load invalid manifest warns")

logWarnings = {}
fsFiles["C:/plugin/vendor/upstreams.json"] = manifestFixture
fsFiles["C:/plugin/vendor/skills/oil-explore/SKILL.md"] = nil
local missingState = newLoadState()
load.load(missingState)
eq(#missingState.skills, 1, "load skips missing builtin SKILL.md")
check(#logWarnings > 0, "load missing builtin SKILL.md warns")

fsDirs["C:/home/.omp/agent/skills/find-skills"] = true
fsFiles["C:/home/.omp/agent/skills/find-skills/SKILL.md"] = "---\nname: find-skills\ndescription: find\n---\n"
local optState = newLoadState()
load.load(optState)
local optByName: { [string]: any } = {}
for _, s in ipairs(optState.skills) do
	optByName[s.name] = s
end
check(optByName["find-skills"] ~= nil, "load optional finds installed skill")
if optByName["find-skills"] then
	eq(optByName["find-skills"].origin, "find-skills", "load optional origin")
	eq(optByName["find-skills"].builtin, nil, "load optional not builtin")
end
local function laneContains(list: { any }, laneId: string, name: string): boolean
	for _, lane in ipairs(list) do
		if lane.id == laneId then
			for _, n in ipairs(lane.skills) do
				if n == name then
					return true
				end
			end
		end
	end
	return false
end
check(laneContains(optState.flowLanes, "entry", "find-skills"), "load optional flow entry")
check(laneContains(optState.scenarioLanes, "governance", "find-skills"), "load optional scenario governance")

-- 登记路径指向 taste-skill 包根，SKILL.md 在 skills/taste-skill/ 下（目录名与技能名不同）
fsDirs["C:/plugins/taste"] = true
fsFiles["C:/plugins/taste/skills/taste-skill/SKILL.md"] = "---\nname: design-taste-frontend\ndescription: taste\n---\n"
fsFiles["C:/home/.omp/plugins/installed_plugins.json"] = '{"plugins":{"taste-skill@taste-skill":[{"installPath":"C:/plugins/taste","version":"2.5.1"}]}}'
local tasteState = newLoadState()
load.load(tasteState)
local tasteByName: { [string]: any } = {}
for _, s in ipairs(tasteState.skills) do
	tasteByName[s.name] = s
end
check(tasteByName["design-taste-frontend"] ~= nil, "load optional taste-skill layout")
if tasteByName["design-taste-frontend"] then
	eq(tasteByName["design-taste-frontend"].origin, "taste-skill", "load optional taste origin")
end

print(string.format("%d passed, %d failed", passed, failed))
assert(failed == 0)
