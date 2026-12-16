-- ==== MODULES ====
local renders = 0
local cx = { render = function() renders += 1 end }
local state = {
	repo = "owner/repo",
	ticket = { number = 1 },
	ticketBodyGen = 0,
	ticketBodyLoading = nil,
	ticketBody = "old",
	ticketBodyError = "old",
	ticketCommentTotal = 4,
	timeline = nil,
	timelineError = nil,
	timelineLoading = nil,
	timelineNextPage = 2,
	timelineHasMore = false,
	timelineLoadingMore = false,
	timelineGen = 0,
	mapSel = "m1",
	mapBodyGen = 0,
	mapBodyLoading = nil,
	message = nil,
}
local m = { id = "m1", number = 2, bodyLoaded = false, body = "", bodyError = nil }
board.loadMapBody(state, cx, "owner/repo", m)
assert(m.bodyError ~= nil and m.bodyError ~= "", "map failure must surface")
assert(state.mapBodyLoading == nil, "loading flag must clear")
assert(renders >= 1, "failure must render")

board.loadTicketBody(state, cx, { number = 1 })
assert(state.ticketBodyError ~= nil and state.ticketBodyError ~= "", "ticket body failure must surface")
assert(state.timelineError ~= nil and state.timelineError ~= "", "timeline failure must surface")
assert(state.ticketBodyLoading == nil, "ticket loading flag must clear")
assert(state.timelineLoading == nil, "timeline loading flag must clear")
print("board-fail-ok")
