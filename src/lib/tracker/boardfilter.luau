--!strict
-- 任务板筛选与标签颜色分桶。

local tracker = require("./tracker")

local M = {}

export type Filter = { state: string, queue: string, labels: { string } }

local STATES: { [string]: boolean } = { all = true, open = true, closed = true }
local QUEUES: { [string]: boolean } = { all = true, claimable = true, assigned = true, blocked = true }

function M.defaultFilter(): Filter
	return { state = "all", queue = "all", labels = {} }
end

function M.normalize(v: any): Filter
	local f = M.defaultFilter()
	if type(v) ~= "table" then
		return f
	end
	if type(v.state) == "string" and STATES[v.state] then
		f.state = v.state
	end
	if type(v.queue) == "string" and QUEUES[v.queue] then
		f.queue = v.queue
	end
	if type(v.labels) == "table" then
		local seen: { [string]: boolean } = {}
		for _, name in ipairs(v.labels) do
			if type(name) == "string" and name ~= "" and not seen[name] then
				seen[name] = true
				table.insert(f.labels, name)
			end
		end
	end
	return f
end

function M.effectiveQueue(f: Filter): string
	if f.state == "closed" then
		return "all"
	end
	return f.queue
end

function M.stateMatches(rowState: string, filterState: string): boolean
	if filterState == "all" then
		return true
	end
	if filterState == "open" then
		return rowState == "OPEN"
	end
	if filterState == "closed" then
		return rowState ~= "OPEN"
	end
	return true
end

function M.matchesLabels(labels: { string }, selected: { string }): boolean
	if #selected == 0 then
		return true
	end
	local have: { [string]: boolean } = {}
	for _, l in ipairs(labels) do
		have[l] = true
	end
	for _, want in ipairs(selected) do
		if not have[want] then
			return false
		end
	end
	return true
end

function M.matchesQueue(t: tracker.Ticket, queue: string, byId: { [string]: tracker.Ticket }): boolean
	if queue == "all" then
		return true
	end
	if t.state ~= "OPEN" then
		return false
	end
	local claimed = tracker.isClaimed(t)
	local blocked = tracker.isBlocked(t, byId)
	if queue == "claimable" then
		return not claimed and not blocked
	end
	if queue == "assigned" then
		return claimed
	end
	if queue == "blocked" then
		return not claimed and blocked
	end
	return false
end

function M.toggleLabel(selected: { string }, name: string): { string }
	local out: { string } = {}
	local found = false
	for _, l in ipairs(selected) do
		if l == name then
			found = true
		else
			table.insert(out, l)
		end
	end
	if not found then
		table.insert(out, name)
	end
	return out
end

function M.labelTone(color: string?): string
	if type(color) ~= "string" then
		return "muted"
	end
	local c = color
	if c:sub(1, 1) == "#" then
		c = c:sub(2)
	end
	c = c:lower()
	local r: number
	local g: number
	local b: number
	if #c == 3 and c:match("^%x%x%x$") then
		r = tonumber(c:sub(1, 1), 16) :: number / 255
		g = tonumber(c:sub(2, 2), 16) :: number / 255
		b = tonumber(c:sub(3, 3), 16) :: number / 255
	elseif #c == 6 and c:match("^%x%x%x%x%x%x$") then
		r = tonumber(c:sub(1, 2), 16) :: number / 255
		g = tonumber(c:sub(3, 4), 16) :: number / 255
		b = tonumber(c:sub(5, 6), 16) :: number / 255
	else
		return "muted"
	end
	local max = math.max(r, g, b)
	local min = math.min(r, g, b)
	local d = max - min
	if max <= 0 or d / max < 0.2 then
		return "muted"
	end
	local h: number
	if max == r then
		h = ((g - b) / d) % 6
	elseif max == g then
		h = (b - r) / d + 2
	else
		h = (r - g) / d + 4
	end
	h = h * 60
	if h < 20 or h >= 330 then
		return "error"
	elseif h < 50 then
		return "warning"
	elseif h < 170 then
		return "success"
	elseif h < 260 then
		return "info"
	end
	return "accent"
end

return M
