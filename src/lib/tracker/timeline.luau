--!strict
-- GitHub issue 时间线：把 REST timeline 数组归一成评论与事件，合并分页结果。

local M = {}

export type Event = {
	id: string,
	kind: "comment" | "event",
	actor: string?,
	createdAt: string?,
	body: string?,
	association: string?,
	summary: string?,
	icon: string,
}

M.PAGE_SIZE = 50

local function strOf(parent: any, key: string): string
	if type(parent) ~= "table" then
		return ""
	end
	local v = parent[key]
	if type(v) == "string" then
		return v
	end
	if type(v) == "number" then
		return tostring(v)
	end
	return ""
end

local function tableOf(parent: any, key: string): any?
	if type(parent) ~= "table" then
		return nil
	end
	local v = parent[key]
	if type(v) == "table" then
		return v
	end
	return nil
end

local function idOf(v: any): string?
	if type(v) == "string" then
		return v
	end
	if type(v) == "number" then
		return tostring(v)
	end
	return nil
end

local function eventSummary(ev: string, rec: any): (string, string)
	if ev == "labeled" or ev == "unlabeled" then
		local name = strOf(tableOf(rec, "label"), "name")
		local verb = if ev == "labeled" then "添加了标签 " else "移除了标签 "
		return verb .. name, "file"
	end
	if ev == "assigned" or ev == "unassigned" then
		local login = strOf(tableOf(rec, "assignee"), "login")
		local verb = if ev == "assigned" then "指派给 @" else "取消指派 @"
		return verb .. login, "pr"
	end
	if ev == "closed" then
		local reason = strOf(rec, "state_reason")
		local suffix = if reason == "not_planned" then "（不计划）" elseif reason == "completed" then "（已完成）" else ""
		return "关闭了这张票" .. suffix, "check"
	end
	if ev == "reopened" then
		return "重新打开了这张票", "refresh"
	end
	if ev == "referenced" then
		local commit = strOf(rec, "commit_id")
		local suffix = if commit ~= "" then "（" .. commit:sub(1, 7) .. "）" else ""
		return "引用了这张票" .. suffix, "link"
	end
	if ev == "cross-referenced" then
		local issue = tableOf(tableOf(rec, "source"), "issue")
		return "关联 #" .. strOf(issue, "number") .. " " .. strOf(issue, "title"), "link"
	end
	if ev == "renamed" then
		local rename = tableOf(rec, "rename")
		return "标题从「" .. strOf(rename, "from") .. "」改为「" .. strOf(rename, "to") .. "」", "file"
	end
	if ev == "milestoned" or ev == "demilestoned" then
		local title = strOf(tableOf(rec, "milestone"), "title")
		local verb = if ev == "milestoned" then "加入了里程碑 " else "移除了里程碑 "
		return verb .. title, "map"
	end
	return "事件 " .. ev, "info"
end

function M.parse(raw: any): { Event }?
	if type(raw) ~= "table" then
		return nil
	end
	local out: { Event } = {}
	for _, item in ipairs(raw) do
		if type(item) == "table" then
			local rec: any = item
			local ev = strOf(rec, "event")
			local actor: string? = nil
			local user = tableOf(rec, "user")
			if user then
				local login = user["login"]
				if type(login) == "string" then
					actor = login
				end
			end
			local createdAt: string? = nil
			if type(rec["created_at"]) == "string" then
				createdAt = rec["created_at"]
			elseif type(rec["submitted_at"]) == "string" then
				createdAt = rec["submitted_at"]
			end
			local rawId = idOf(rec["id"])
			if ev == "commented" then
				local body = if type(rec["body"]) == "string" then rec["body"] else ""
				local association: string? = nil
				if type(rec["author_association"]) == "string" then
					association = rec["author_association"]
				end
				local id = if rawId
					then "c:" .. rawId
					else "c:" .. (createdAt or "") .. "|" .. (actor or "") .. "|" .. body:sub(1, 60)
				table.insert(out, {
					id = id,
					kind = "comment",
					actor = actor,
					createdAt = createdAt,
					body = body,
					association = association,
					icon = "message",
				})
			else
				local summary, icon = eventSummary(ev, rec)
				local id = if rawId then "e:" .. rawId else "e:" .. ev .. "|" .. (createdAt or "") .. "|" .. (actor or "") .. "|" .. summary
				table.insert(out, {
					id = id,
					kind = "event",
					actor = actor,
					createdAt = createdAt,
					summary = summary,
					icon = icon,
				})
			end
		end
	end
	return out
end

function M.merge(existing: { Event }, incoming: { Event }): { Event }
	local out: { Event } = table.clone(existing)
	local seen: { [string]: boolean } = {}
	for _, e in ipairs(existing) do
		seen[e.id] = true
	end
	for _, e in ipairs(incoming) do
		if not seen[e.id] then
			seen[e.id] = true
			table.insert(out, e)
		end
	end
	return out
end

function M.commentsOf(events: { Event }): number
	local count = 0
	for _, e in ipairs(events) do
		if e.kind == "comment" then
			count += 1
		end
	end
	return count
end

function M.footerText(loadedEvents: number, loadedComments: number, totalComments: number?): string
	if totalComments ~= nil then
		return string.format("已显示 %d 条 · 评论 %d / %d", loadedEvents, loadedComments, totalComments)
	end
	return string.format("已显示 %d 条", loadedEvents)
end

return M
