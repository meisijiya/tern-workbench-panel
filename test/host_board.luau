local tern_kv = {}
local tern_fs_files = {}
local tern_fs_dirs = {}
local decode_map = {}
local pending = {}
local handlers = {}
local timers = {}
local token_n = 0
local ROOT = "C:/repo"

local tern = {
	ui = setmetatable({}, { __index = function()
		return function()
			return { p = {}, c = {} }
		end
	end }),
	kv = {
		get = function(k) return tern_kv[k] end,
		set = function(k, v) tern_kv[k] = v end,
	},
	fs = {
		list = function(_dir) return {} end,
		read = function(path, _max)
			if tern_fs_files[path] ~= nil then return tern_fs_files[path] end
			error("missing " .. path)
		end,
		exists = function(path) return tern_fs_files[path] ~= nil or tern_fs_dirs[path] == true end,
		write = function(path, text) tern_fs_files[path] = text end,
		mkdir = function(path) tern_fs_dirs[path] = true end,
		remove = function(path) tern_fs_files[path] = nil; return true end,
	},
	json = {
		decode = function(text)
			if decode_map[text] == nil then error("no decode for " .. tostring(text)) end
			return decode_map[text]
		end,
	},
	log = { warn = function() end },
	getenv = function(_name) return "C:/home" end,
	plugin = { data = "C:/data/tern-workbench-panel" },
	process = {
		run = function(argv)
			local self = {}
			self.next = function(_s, cb)
				table.insert(pending, { argv = argv, cb = cb })
				return self
			end
			return self
		end,
	},
	timer = function(ms, fn)
		local handle = {
			ms = ms,
			fn = fn,
			cancelled = false,
		}
		handle.cancel = function(self)
			self.cancelled = true
		end
		table.insert(timers, handle)
		return handle
	end,
	block = { define = function(_id, def) BLOCK = def end },
}

local function page_token(payload)
	token_n += 1
	local token = "T" .. tostring(token_n)
	decode_map[token] = payload
	return token
end

local function page_payload(nodes, has_next, cursor)
	local info = if has_next
		then { hasNextPage = true, endCursor = cursor or "CUR" }
		else { hasNextPage = false }
	return { data = { repository = { issues = {
		nodes = nodes,
		pageInfo = info,
	} } } }
end

function handlers.make(argv)
	local joined = table.concat(argv, " ")
	if argv[1] == "git" then
		if string.find(joined, "rev-parse", 1, true) then
			return { status = 0, stdout = ROOT .. "\n", stderr = "" }
		end
		if string.find(joined, "remote", 1, true) then
			return { status = 0, stdout = "https://github.com/owner/repo.git\n", stderr = "" }
		end
	end
	if argv[1] == "gh" then
		if string.find(joined, "direction=DESC", 1, true) then
			handlers.last_direction = "DESC"
		elseif string.find(joined, "direction=ASC", 1, true) then
			handlers.last_direction = "ASC"
		end
		if string.find(joined, "states:OPEN", 1, true) then
			if handlers.fail_open then return { status = 1, stdout = "", stderr = "rate limited" } end
			return { status = 0, stdout = page_token(page_payload(handlers.open_nodes or {})), stderr = "" }
		end
		if string.find(joined, "states:CLOSED", 1, true) then
			if handlers.fail_closed then return { status = 1, stdout = "", stderr = "rate limited" } end
			return { status = 0, stdout = page_token(page_payload(handlers.closed_nodes or {}, handlers.closed_has_next == true, "CUR1")), stderr = "" }
		end
		if string.find(joined, "timeline", 1, true) then
			if handlers.timeline_payload then
				local p = handlers.timeline_payload
				if p.fail then return { status = 1, stdout = "", stderr = "boom" } end
				token_n += 1
				local tok = "T" .. tostring(token_n)
				decode_map[tok] = p.value
				return { status = 0, stdout = tok, stderr = "" }
			end
			return { status = 1, stdout = "", stderr = "boom" }
		end
		if string.find(joined, "issues/", 1, true) then
			if handlers.issue_payload then
				local p = handlers.issue_payload
				if p.fail then return { status = 1, stdout = "", stderr = "boom" } end
				token_n += 1
				local tok = "T" .. tostring(token_n)
				decode_map[tok] = p.value
				return { status = 0, stdout = tok, stderr = "" }
			end
			return { status = 1, stdout = "", stderr = "boom" }
		end
		return { status = 1, stdout = "", stderr = "unsupported" }
	end
	return { status = 1, stdout = "", stderr = "unsupported" }
end

local function pump()
	local guard = 0
	while #pending > 0 do
		guard += 1
		assert(guard < 500, "pump loop")
		local item = table.remove(pending, 1)
		item.cb(handlers.make(item.argv))
	end
end

-- ==== MODULES ====
local renders = 0
local function clear_timers()
	timers = {}
end

local function latest_timer()
	for i = #timers, 1, -1 do
		if not timers[i].cancelled then
			return timers[i]
		end
	end
	return nil
end

local function step()
	assert(#pending > 0, "no pending process")
	local item = table.remove(pending, 1)
	item.cb(handlers.make(item.argv))
end

local function new_cx()
	return {
		cwd = ROOT,
		pane = 7,
		cols = 100,
		rows = 40,
		render = function() renders += 1 end,
		frame = function() end,
		copy = function() end,
		open = function() end,
	}
end

local function issue(num, title, state, extra)
	local base = {
		number = num,
		title = title,
		state = state,
		url = "https://github.com/owner/repo/issues/" .. tostring(num),
		labels = { nodes = {} },
		assignees = { nodes = {} },
		blockedBy = { nodes = {} },
	}
	for k, v in pairs(extra or {}) do base[k] = v end
	return base
end

local function setup(open_nodes, closed_nodes)
	local cx = new_cx()
	handlers.open_nodes = open_nodes
	handlers.closed_nodes = closed_nodes
	local state = __host.init(cx, {}, nil)
	pump()
	return state, cx
end

local passed, failed = 0, 0
local function check(ok, name)
	if ok then
		passed += 1
	else
		failed += 1
		print("FAIL " .. name)
	end
end

tern_fs_files[ROOT .. "/docs/agents/issue-tracker.md"] = "# Issue tracker: GitHub\n"
local map_issue = issue(10, "地图", "OPEN", {
	labels = { nodes = { { name = "wayfinder:map", color = "123456" } } },
})
local t7 = issue(7, "子票七", "OPEN", {
	parent = { number = 10 },
	labels = { nodes = { { name = "wayfinder:task", color = "123456" } } },
})
local t8 = issue(8, "子票八", "OPEN", {
	parent = { number = 10 },
	labels = { nodes = { { name = "wayfinder:task", color = "123456" } } },
})
local c3 = issue(3, "已关三", "CLOSED", {})
local overlap_open = issue(9, "重叠票", "OPEN", {
	labels = { nodes = { { name = "wayfinder:task", color = "123456" } } },
})
local overlap_closed = issue(9, "重叠票", "CLOSED", {
	labels = { nodes = { { name = "wayfinder:task", color = "123456" } } },
})

local state, cx = setup({ map_issue, t7, t8, overlap_open }, { c3, overlap_closed })
check(state.backend == "github", "backend github")
local t9
for _, t in ipairs(state.tickets) do
	if t.number == 9 then t9 = t end
end
check(t9 ~= nil and t9.state == "CLOSED", "overlap prefers closed snapshot")
local cache = tern_kv.issues_cache
check(cache ~= nil and cache.repo == "owner/repo", "cache written")
check(cache ~= nil and cache.startedAtSec ~= nil and cache.fetchedAtSec ~= nil, "cache timestamps written")
check(state.fetchedAtSec ~= nil, "fetchedAtSec set")
check(renders > 0, "render called after load")

local old_ticket_count = #state.tickets
local old_fetched = state.fetchedAtSec
local old_ticket_ref = state.tickets[1]
handlers.fail_open = true
__host.event(state, { ev = "action", act = "reload" }, cx)
pump()
check(not state.loading, "loading cleared after failed refresh")
check(#state.tickets == old_ticket_count, "failed refresh keeps current tickets")
check(state.fetchedAtSec == old_fetched, "failed refresh keeps fetched time")
check(state.tickets[1] == old_ticket_ref, "failed refresh keeps object identity")
check(string.find(state.message, "显示上次拉到的数据", 1, true) ~= nil, "failed refresh message mentions cache")
check(state.closedLoading == false, "closedLoading false after failed refresh")
check(state.cooldownRepo == "owner/repo", "cooldown scoped to repo")
handlers.fail_open = false

-- 冷却按仓库隔离：换到另一个手动仓库不应被旧仓库冷却拦住
tern_kv.wb_repo = { repo = "other/repo", pane = 7 }
handlers.fail_open = false
__host.event(state, { ev = "action", act = "reload" }, cx)
pump()
check(state.repo == "other/repo", "cooldown does not block another repo")
tern_kv.wb_repo = nil

-- 回到原仓库成功刷新，并在打开票详情的情况下验证重绑与重拉
local state_back, cx_back = setup({ map_issue, t7, t8, overlap_open }, { c3, overlap_closed })
state = state_back
cx = cx_back
state.overlay = { kind = "board-ticket", id = "7" }
state.ticket = nil
for _, t in ipairs(state.tickets) do
	if t.id == "7" then state.ticket = t end
end
state.ticketSel = "7"
state.boardSel = "7"
state.ticketBody = "旧的正文"
state.timeline = { { id = "old" } }
local ticket_before_reload = state.ticket
handlers.open_nodes = { map_issue, t7, t8, overlap_open }
handlers.closed_nodes = { c3, overlap_closed }
handlers.issue_payload = { value = {
	number = 7, title = "子票七（新）", state = "CLOSED",
	html_url = "https://github.com/owner/repo/issues/7", body = "新正文", comments = 1,
	user = { login = "alice" },
	created_at = "2026-01-01T00:00:00Z", updated_at = "2026-01-02T00:00:00Z",
	state_reason = "completed",
	labels = { { name = "wayfinder:task", color = "123456" } },
	assignees = {}, milestone = nil,
} }
handlers.timeline_payload = { value = {
	{ event = "commented", id = 1, user = { login = "bob" }, created_at = "2026-01-02T00:00:00Z", body = "hi" },
} }
__host.event(state, { ev = "action", act = "reload" }, cx)
pump()
check(state.overlay ~= nil and state.overlay.kind == "board-ticket", "overlay stays open after refresh")
check(state.ticket ~= nil and state.ticket.id == "7", "ticket rebind")
check(state.ticket ~= ticket_before_reload, "ticket object replaced")
check(state.ticketBody == "新正文", "ticket body reloaded")
check(state.ticket.state == "CLOSED", "ticket state refreshed")
local map_t7
for _, m in ipairs(state.maps) do
	if m.id == "10" then
		for _, t in ipairs(m.tickets) do
			if t.id == "7" then map_t7 = t end
		end
	end
end
check(map_t7 ~= nil and map_t7.state == "CLOSED" and map_t7.title == "子票七（新）", "map child synced from REST")
check(state.ticket.type == "task", "ticket type synced")
handlers.issue_payload = nil
handlers.timeline_payload = nil

-- 已关页失败：保留上一份完整快照，不把新 open 与旧 closed 混在一起
local old_fetched2 = state.fetchedAtSec
state.cooldownUntil = nil
handlers.open_nodes = { issue(7, "只有七", "OPEN", {}) }
handlers.fail_closed = true
__host.event(state, { ev = "action", act = "reload" }, cx)
pump()
handlers.fail_closed = false
local has7, has8 = false, false
for _, t in ipairs(state.tickets) do
	if t.id == "7" then has7 = true end
	if t.id == "8" then has8 = true end
end
check(has7 and has8, "closed failure keeps old snapshot")
check(state.closedLoading == false, "closedLoading false after closed failure")
check(state.fetchedAtSec == old_fetched2, "closed failure keeps fetched time")

-- 旧缓存不能覆盖当前状态
state.cooldownUntil = nil
local before_tickets = #state.tickets
tern_kv.issues_cache = {
	repo = "owner/repo",
	issues = { issue(999, "缓存票", "OPEN", {}) },
	fetchedAtSec = (state.fetchedAtSec or 100) - 50,
	startedAtSec = 1,
}
handlers.fail_open = true
__host.event(state, { ev = "action", act = "reload" }, cx)
pump()
check(#state.tickets == before_tickets, "older cache does not overwrite state")
handlers.fail_open = false

-- 缓存起步更晚的快照不能被正在进行的旧抓取写回覆盖
local keep_cache = {
	repo = "owner/repo",
	issues = { issue(555, "保留缓存", "OPEN", {}) },
	fetchedAtSec = 9000,
	startedAtSec = 9999999999,
}
tern_kv.issues_cache = keep_cache
state.cooldownUntil = nil
__host.event(state, { ev = "action", act = "reload" }, cx)
pump()
check(tern_kv.issues_cache.issues[1].number == 555, "newer-started cache not overwritten")
check(tern_kv.issues_cache.startedAtSec == 9999999999, "cache start timestamp kept")

-- 初始化失败退到缓存
tern_kv.issues_cache = {
	repo = "owner/repo",
	issues = { issue(999, "缓存票", "OPEN", {}), issue(998, "缓存关票", "CLOSED", {}) },
	fetchedAtSec = 5000,
	startedAtSec = 4000,
}
handlers.fail_open = true
local state2, cx2 = setup({}, {})
check(state2.tickets ~= nil and #state2.tickets == 2, "init failure falls back to cache")
check(state2.maps ~= nil, "cache maps built")
check(state2.fetchedAtSec == 5000, "cache timestamp restored")
handlers.fail_open = false

-- 缓存回退时打开的票详情随新快照重绑并重拉
state2.overlay = { kind = "board-ticket", id = "999" }
state2.ticketSel = "999"
state2.boardSel = "999"
local cached_t999
for _, t in ipairs(state2.tickets) do
	if t.id == "999" then cached_t999 = t end
end
state2.ticket = cached_t999
state2.ticketBody = "旧缓存正文"
state2.cooldownUntil = nil
tern_kv.issues_cache = {
	repo = "owner/repo",
	issues = { issue(999, "缓存票", "OPEN", {}), issue(998, "缓存关票", "CLOSED", {}) },
	fetchedAtSec = 6000,
	startedAtSec = 5000,
}
handlers.issue_payload = { value = {
	number = 999, title = "缓存票", state = "OPEN", html_url = "",
	body = "缓存票正文", comments = 0, user = { login = "a" },
	created_at = "2026-01-01T00:00:00Z", updated_at = "2026-01-02T00:00:00Z",
	state_reason = nil, labels = {}, assignees = {}, milestone = nil,
} }
handlers.timeline_payload = { value = {} }
handlers.fail_open = true
__host.event(state2, { ev = "action", act = "reload" }, cx2)
pump()
check(state2.ticketBody == "缓存票正文", "ticket detail reloaded on cache fallback")
check(state2.ticket ~= cached_t999, "ticket rebound on cache fallback")
handlers.fail_open = false
handlers.issue_payload = nil
handlers.timeline_payload = nil

-- 过期后的自动刷新会重拉并重写缓存时刻
local stale_cx = new_cx()
handlers.open_nodes = { map_issue, t7 }
handlers.closed_nodes = { c3 }
local stale = __host.init(stale_cx, {}, nil)
pump()
stale.workspace = "board"
stale.view = "board"
local now0 = os.time()
local old_at = now0 - 8000
stale.fetchedAtSec = old_at
stale.lastLoadAt = old_at
tern_kv.issues_cache.fetchedAtSec = old_at
tern_kv.issues_cache.startedAtSec = old_at
clear_timers()
__host.event(stale, { ev = "action", id = "dock.actions.refresh", act = "auto-focus:1" }, stale_cx)
local focus_timer = latest_timer()
check(focus_timer ~= nil and focus_timer.ms == 0, "auto-focus schedules due timer")
if focus_timer then
	focus_timer.fn()
end
pump()
check(stale.fetchedAtSec > old_at, "auto-refresh after stale advances fetched time")
check(tern_kv.issues_cache.fetchedAtSec == stale.fetchedAtSec, "auto-refresh after stale rewrites cache time")

-- 非任务板工作区收到聚焦通知不安排计时器
local off_cx = new_cx()
local off_state = __host.init(off_cx, {}, nil)
pump()
off_state.workspace = "skills"
off_state.view = "skills"
clear_timers()
__host.event(off_state, { ev = "action", id = "dock.actions.refresh", act = "auto-focus:1" }, off_cx)
check(latest_timer() == nil, "auto-focus outside board schedules no timer")

-- 聚焦延迟读取全局 kv 设置，失焦取消已安排计时器
tern_kv.wb_auto_refresh_sec = 60
local cadence_cx = new_cx()
local cadence = __host.init(cadence_cx, {}, nil)
pump()
cadence.workspace = "board"
cadence.view = "board"
cadence.lastLoadAt = os.time()
clear_timers()
__host.event(cadence, { ev = "action", id = "dock.actions.refresh", act = "auto-focus:1" }, cadence_cx)
local cadence_timer = latest_timer()
check(cadence_timer ~= nil and cadence_timer.ms >= 59000 and cadence_timer.ms <= 60000, "auto-focus uses kv interval")
check(cadence.autoRefreshSec == 60, "auto-focus loads kv interval")
__host.event(cadence, { ev = "action", id = "dock.actions.refresh", act = "auto-focus:0" }, cadence_cx)
check(cadence_timer ~= nil and cadence_timer.cancelled == true, "auto-focus off cancels timer")
check(latest_timer() == nil, "auto-focus off leaves no active timer")

-- 切到任务板的工作区事件在未聚焦时仍置聚焦并安排计时器
clear_timers()
__host.event(cadence, { ev = "select", id = "workspace", item = "board" }, cadence_cx)
local select_timer = latest_timer()
check(cadence.autoFocused == true, "workspace select board sets auto focused")
check(select_timer ~= nil, "workspace select board schedules timer")

-- 设置变更写入 kv 并重排计时器
tern_kv.wb_auto_refresh_sec = 300
clear_timers()
__host.event(cadence, { ev = "change", id = "main.auto-refresh", value = "60" }, cadence_cx)
local changed_timer = latest_timer()
check(tern_kv.wb_auto_refresh_sec == 60, "change event writes kv")
check(cadence.autoRefreshSec == 60, "change event updates state interval")
check(cadence.message == "自动刷新已设为 1 分钟", "change event message")
check(select_timer ~= nil and select_timer.cancelled == true, "change event cancels prior timer")
check(changed_timer ~= nil and changed_timer.ms >= 59000 and changed_timer.ms <= 60000, "change event reschedules timer")
clear_timers()
__host.event(cadence, { ev = "change", id = "main.auto-refresh", value = "0" }, cadence_cx)
check(tern_kv.wb_auto_refresh_sec == 0, "change event writes off")
check(cadence.autoRefreshSec == 0, "change event updates state off")
check(cadence.message == "自动刷新已关闭", "change off message")
check(latest_timer() == nil, "change off leaves no timer")
tern_kv.wb_auto_refresh_sec = 600
cadence.autoRefreshSec = 600
cadence.message = "原消息"
clear_timers()
__host.event(cadence, { ev = "change", id = "main.auto-refresh", value = "bad" }, cadence_cx)
check(tern_kv.wb_auto_refresh_sec == 600, "invalid change keeps kv")
check(cadence.autoRefreshSec == 600, "invalid change keeps state interval")
check(cadence.message == "原消息", "invalid change keeps message")
tern_kv.wb_auto_refresh_sec = nil

-- 卸载取消已安排的计时器
local unmount_cx = new_cx()
local unmount_state = __host.init(unmount_cx, {}, nil)
pump()
unmount_state.workspace = "board"
unmount_state.view = "board"
unmount_state.lastLoadAt = os.time()
clear_timers()
__host.event(unmount_state, { ev = "action", id = "dock.actions.refresh", act = "auto-focus:1" }, unmount_cx)
local unmount_timer = latest_timer()
check(unmount_timer ~= nil, "timer scheduled before unmount")
__host.unmount(unmount_state, unmount_cx)
check(unmount_timer ~= nil and unmount_timer.cancelled == true, "unmount cancels timer")

-- 过期的数据上点加载更多只追加已关页，不能把数据时刻与缓存时刻推到现在
handlers.open_nodes = { map_issue, t7 }
handlers.closed_nodes = { c3 }
handlers.closed_has_next = true
local paged_cx = new_cx()
local paged = __host.init(paged_cx, {}, nil)
pump()
handlers.closed_has_next = false
check(paged.closedHasNext == true, "initial closed page has next")
paged.fetchedAtSec = old_at
paged.lastLoadAt = old_at
tern_kv.issues_cache.fetchedAtSec = old_at
tern_kv.issues_cache.startedAtSec = old_at
local cache_issues_before = #(tern_kv.issues_cache.issues or {})
local old_closed_count = #paged.closedIssues
handlers.closed_nodes = { issue(2, "更早关闭", "CLOSED", {}) }
__host.event(paged, { ev = "action", act = "load-more-closed" }, paged_cx)
pump()
check(#paged.closedIssues == old_closed_count + 1, "load more appends closed page")
check(paged.fetchedAtSec == old_at, "load more keeps fetched time")
check(tern_kv.issues_cache.fetchedAtSec == old_at, "load more keeps cache time")
check(tern_kv.issues_cache.startedAtSec == old_at, "load more keeps cache start time")
check(#(tern_kv.issues_cache.issues or {}) == cache_issues_before, "load more leaves shared cache untouched")
local cache_has_extra = false
for _, raw in ipairs(tern_kv.issues_cache.issues or {}) do
	if raw.number == 2 then cache_has_extra = true end
end
check(not cache_has_extra, "load more does not write older open snapshot into cache")
check(paged.closedHasNext == false, "load more finishes closed pages")

-- 冷却中的普通刷新被拦；强制全量刷新绕过冷却、重拉首屏并重写缓存
paged.cooldownUntil = os.time() + 30
paged.cooldownRepo = "owner/repo"
local before_force_at = paged.fetchedAtSec
__host.event(paged, { ev = "action", act = "reload" }, paged_cx)
pump()
check(paged.fetchedAtSec == before_force_at, "normal reload respects cooldown")
check(string.find(paged.message, "秒后再试", 1, true) ~= nil, "normal reload cooldown message")

handlers.open_nodes = { map_issue, t7, t8 }
handlers.closed_nodes = { c3 }
handlers.closed_has_next = false
__host.event(paged, { ev = "action", act = "force-reload" }, paged_cx)
pump()
check(paged.fetchedAtSec > before_force_at, "force reload advances fetched time")
check(paged.cooldownUntil == nil, "force reload clears cooldown")
check(paged.message == "已全量刷新", "force reload completes with message")
check(#paged.closedIssues == 1, "force reload resets closed pages to first page")
check(tern_kv.issues_cache.fetchedAtSec == paged.fetchedAtSec, "force reload rewrites cache time")
check(tern_kv.issues_cache.startedAtSec == paged.lastLoadAt, "force reload rewrites cache start time")
local cache_has_new = false
for _, raw in ipairs(tern_kv.issues_cache.issues or {}) do
	if raw.number == 8 then cache_has_new = true end
end
check(cache_has_new, "force reload rewrites cache content from GitHub")

-- 排序切换只重排本地数据：不发请求、不改冻结的已关页方向/游标/缓存，加载更多再按新方向重置
handlers.open_nodes = { map_issue, t7 }
handlers.closed_nodes = { c3 }
handlers.closed_has_next = true
local sort_cx = new_cx()
local sort_state = __host.init(sort_cx, {}, nil)
pump()
handlers.closed_has_next = false
local cache_before_sort = tern_kv.issues_cache
local fetched_before_sort = sort_state.fetchedAtSec
local closed_count_before = #sort_state.closedIssues
local closed_cursor_before = sort_state.closedCursor
local ticket_ref_before = sort_state.tickets[1]
__host.event(sort_state, { ev = "action", act = "toggle-sort" }, sort_cx)
check(#pending == 0, "sort toggle issues no network request")
check(sort_state.sortNewest == false, "sort toggle switches to ascending")
check(sort_state.message == "已切换为升序", "sort toggle message ascending")
check(sort_state.fetchedAtSec == fetched_before_sort, "sort toggle keeps fetched time")
check(sort_state.tickets[1] == ticket_ref_before, "sort toggle keeps loaded objects")
check(#sort_state.closedIssues == closed_count_before, "sort toggle keeps closed rows")
check(sort_state.closedSortNewest == true, "sort toggle keeps loaded closed direction")
check(sort_state.closedCursor == closed_cursor_before, "sort toggle keeps closed cursor")
check(tern_kv.issues_cache == cache_before_sort, "sort toggle keeps shared cache")

-- 切到升序后点加载更多：已关页查询方向固定为新到旧，沿原游标继续追加
handlers.closed_nodes = { issue(42, "更早关闭", "CLOSED", {}) }
handlers.last_direction = nil
__host.event(sort_state, { ev = "action", act = "load-more-closed" }, sort_cx)
pump()
check(handlers.last_direction == "DESC", "closed query keeps fixed DESC direction after view sort change")
check(#sort_state.closedIssues == closed_count_before + 1, "load more appends closed page under fixed query direction")
local found42, found3 = false, false
for _, raw in ipairs(sort_state.closedIssues) do
	if raw.number == 42 then found42 = true end
	if raw.number == 3 then found3 = true end
end
check(found42 and found3, "closed pages keep earlier rows and append new page")
check(sort_state.closedSortNewest == true, "closed loaded direction remains fixed DESC")
check(tern_kv.issues_cache == cache_before_sort, "load more under view sort does not rewrite cache")
__host.event(sort_state, { ev = "action", act = "toggle-sort" }, sort_cx)
check(sort_state.sortNewest == true, "sort toggle back to descending")
check(sort_state.message == "已切换为降序", "sort toggle message descending")

-- 排序切换发生在刷新探测途中：拉取继续完成，不被静默丢弃
handlers.open_nodes = { map_issue, t7 }
handlers.closed_nodes = { c3 }
handlers.closed_has_next = false
local flight_cx = new_cx()
local flight = __host.init(flight_cx, {}, nil)
pump()
handlers.open_nodes = { map_issue, t7, t8 }
__host.event(flight, { ev = "action", act = "reload" }, flight_cx)
check(#pending > 0, "reload queued before toggle")
__host.event(flight, { ev = "action", act = "toggle-sort" }, flight_cx)
check(flight.sortNewest == false, "toggle during refresh switches sort")
pump()
local has_t8 = false
for _, t in ipairs(flight.tickets) do
	if t.id == "8" then has_t8 = true end
end
check(has_t8, "in-flight refresh still lands data")
check(not flight.loading, "in-flight refresh finishes after toggle")
check(flight.closedSortNewest == true, "closed query direction stays fixed DESC during toggle")
check(handlers.last_direction == "DESC", "in-flight refresh queries DESC despite ascending view")

-- 排序切换发生在已关页请求已发出后：closedSortNewest 记录实际请求方向
handlers.open_nodes = { map_issue, t7, t8 }
handlers.closed_nodes = { c3 }
handlers.closed_has_next = true
local dir_cx = new_cx()
local dir_state = __host.init(dir_cx, {}, nil)
pump()
handlers.closed_has_next = false
handlers.open_nodes = { map_issue, t7, t8 }
handlers.closed_nodes = { c3 }
__host.event(dir_state, { ev = "action", act = "reload" }, dir_cx)
step() -- git rev-parse
step() -- git remote
step() -- OPEN 页，回调里发出 CLOSED 请求
check(dir_state.sortNewest == true, "sort still descending before toggle")
__host.event(dir_state, { ev = "action", act = "toggle-sort" }, dir_cx)
pump()
check(dir_state.sortNewest == false, "toggle applies while closed request in flight")
check(dir_state.closedSortNewest == true, "closed query direction stays fixed DESC")
check(handlers.last_direction == "DESC", "closed request in flight queried DESC")
check(not dir_state.loading, "refresh with closed request finishes after toggle")

print(string.format("%d passed, %d failed", passed, failed))
assert(failed == 0)
