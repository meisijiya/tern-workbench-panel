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
