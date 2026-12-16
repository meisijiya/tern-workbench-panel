--!strict
-- 任务板纯数据状态：缓存校验与回退、open/closed 快照合并、已关页分页计划与详情查找。
-- 不访问 tern 宿主接口；host 负责读写 kv 与发起请求，这里只计算状态转移。

local tracker = require("./tracker")

local M = {}

--- 查询固定按新到旧分页；视图的降序/升序只影响当前已加载数据的渲染顺序。
M.QUERY_NEWEST = true

export type BoardData = {
	tickets: { tracker.Ticket },
	maps: { tracker.Map },
}

--- 合并 open 与已关原始票。已关查询在 open 之后发出，重叠编号以已关快照为准。
function M.mergeIssues(openIssues: { any }, closedIssues: { any }): { any }
	return tracker.mergeIssues(closedIssues, openIssues)
end

--- 从原始票构建显示用的票与地图。
function M.build(openIssues: { any }, closedIssues: { any }): BoardData
	local all = M.mergeIssues(openIssues, closedIssues)
	return {
		tickets = tracker.parseIssues(all),
		maps = tracker.groupByMap(all),
	}
end

export type CacheState = {
	repo: string?,
	tickets: { tracker.Ticket },
	maps: { tracker.Map },
	openIssues: { any },
	closedIssues: { any },
	closedCursor: string?,
	closedSortNewest: boolean?,
	closedHasNext: boolean,
	closedLoading: boolean,
	loading: boolean,
	fetchedAtSec: number?,
	legacyFetchedAt: string?,
}

function M.hasData(state: CacheState, repo: string): boolean
	return state.repo == repo
		and (#state.tickets > 0 or #state.maps > 0 or #state.openIssues > 0 or #state.closedIssues > 0)
end

--- 用缓存记录填充状态。缓存不属于当前仓库、或比当前显示的数据旧时返回 false。
function M.applyCache(state: CacheState, repo: string, value: any): boolean
	if type(value) ~= "table" then
		return false
	end
	if value.repo ~= repo or type(value.issues) ~= "table" then
		return false
	end
	local cachedAt = if type(value.fetchedAtSec) == "number" then value.fetchedAtSec else nil
	if M.hasData(state, repo) and (cachedAt == nil or state.fetchedAtSec == nil or cachedAt <= state.fetchedAtSec) then
		return false
	end
	local open: { any } = {}
	local closed: { any } = {}
	for _, issue in ipairs(value.issues) do
		if type(issue) == "table" then
			if issue.state == "OPEN" then
				table.insert(open, issue)
			else
				table.insert(closed, issue)
			end
		end
	end
	state.openIssues = open
	state.closedIssues = closed
	state.closedCursor = nil
	state.closedSortNewest = nil
	state.closedHasNext = false
	state.closedLoading = false
	state.loading = false
	local built = M.build(open, closed)
	state.tickets = built.tickets
	state.maps = built.maps
	state.fetchedAtSec = if type(value.fetchedAtSec) == "number" then value.fetchedAtSec else nil
	state.legacyFetchedAt = if type(value.fetchedAt) == "string" then value.fetchedAt else nil
	return true
end

export type CacheRecord = {
	repo: string,
	issues: { any },
	fetchedAtSec: number,
	startedAtSec: number,
}

--- 构造要写入的缓存记录。同一仓库里完成时刻或起步时刻更早的快照不能覆盖更新缓存。
function M.cacheRecord(
	repo: string,
	issues: { any },
	fetchedAtSec: number,
	startedAtSec: number?,
	current: any
): CacheRecord?
	local start = startedAtSec or fetchedAtSec
	if type(current) == "table" and current.repo == repo then
		local curStart: number? = if type(current.startedAtSec) == "number" then current.startedAtSec
			elseif type(current.fetchedAtSec) == "number" then current.fetchedAtSec
			else nil
		local curAt: number? = if type(current.fetchedAtSec) == "number" then current.fetchedAtSec else nil
		if (curAt and curAt > fetchedAtSec) or (curStart and start < curStart) then
			return nil
		end
	end
	return {
		repo = repo,
		issues = issues,
		fetchedAtSec = fetchedAtSec,
		startedAtSec = start,
	}
end

--- 已关页分页计划：方向固定，不随视图排序变化。
function M.closedPlan(
	reset: boolean,
	loadedNewest: boolean?,
	cursor: string?,
	hasNext: boolean
): tracker.ClosedPagePlan?
	return tracker.planClosedPage(reset, M.QUERY_NEWEST, loadedNewest, cursor, hasNext)
end

export type ClosedMerge = {
	issues: { any },
	cursor: string?,
	hasNext: boolean,
}

--- 合并一次已关页响应：按编号去重、无新增即停止、达到上限截断。
function M.mergeClosedPage(
	pageReset: boolean,
	base: { any },
	incoming: { any },
	hasNextPage: boolean,
	endCursor: string?,
	cap: number
): ClosedMerge
	local merged = tracker.mergeIssues(if pageReset then {} else base, incoming)
	local hasNext = hasNextPage and endCursor ~= nil
	if not pageReset and #merged == #base then
		hasNext = false
	end
	if #merged >= cap then
		merged = tracker.capIssues(merged, cap)
		hasNext = false
	end
	return {
		issues = merged,
		cursor = endCursor,
		hasNext = hasNext,
	}
end

function M.findTicket(tickets: { tracker.Ticket }, maps: { tracker.Map }, id: string): tracker.Ticket?
	for _, t in ipairs(tickets) do
		if t.id == id then
			return t
		end
	end
	for _, m in ipairs(maps) do
		for _, t in ipairs(m.tickets) do
			if t.id == id then
				return t
			end
		end
	end
	return nil
end

function M.findMap(maps: { tracker.Map }, id: string): tracker.Map?
	for _, m in ipairs(maps) do
		if m.id == id then
			return m
		end
	end
	return nil
end

return M
