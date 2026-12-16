--!strict
-- 术语：预置 frontmatter + 自定义草稿；不绑定命令、不写命令文件。

local kinds = require("./kinds")
local templates = require("./templates")
local util = require("../common/text")

local M = {}

local function copy<T>(v: T): T
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, val in pairs(v) do
		out[k] = copy(val)
	end
	return out
end

export type Term = {
	id: string,
	name: string,
	nameEn: string,
	aliases: { string },
	labels: { string },
	category: string,
	summary: string,
	body: string,
	related: { string },
	source: string,
	builtin: boolean,
	hidden: boolean,
}

export type CustomTerm = {
	id: string,
	name: string,
	nameEn: string,
	aliases: { string },
	labels: { string },
	category: string,
	summary: string,
	body: string,
	related: { string },
	source: string,
}

export type Flags = {
	hideAllPresets: boolean,
	hidden: { [string]: boolean },
}

local function splitList(value: string?): { string }
	local out: { string } = {}
	if not value or value == "" then
		return out
	end
	for part in string.gmatch(value, "[^,，]+") do
		local item = util.trim(part)
		if item ~= "" then
			table.insert(out, item)
		end
	end
	return out
end

M.splitList = splitList

function M.parsePreset(id: string, text: string): Term?
	local head, body = templates.splitFrontmatter(text)
	if not head then
		return nil
	end
	local meta = templates.parseFrontmatter(head)
	local name = meta.name
	local summary = meta.summary
	if not name or name == "" or not summary or summary == "" then
		return nil
	end
	local labels = splitList(meta.labels)
	if #labels > kinds.labelLimit.term then
		local cut = {}
		for i = 1, kinds.labelLimit.term do
			cut[i] = labels[i]
		end
		labels = cut
	end
	local category = meta.category
	if not category or not kinds.isCategory(kinds.TERM, category) then
		category = kinds.fallback.term
	end
	return {
		id = if meta.id and meta.id ~= "" then meta.id else id,
		name = name,
		nameEn = meta.nameEn or "",
		aliases = splitList(meta.aliases),
		labels = labels,
		category = category,
		summary = summary,
		body = util.trim(body),
		related = splitList(meta.related),
		source = meta.source or "",
		builtin = true,
		hidden = false,
	}
end

function M.validate(draft: any): string?
	if type(draft) ~= "table" then
		return "术语数据无效"
	end
	if type(draft.name) ~= "string" or util.trim(draft.name) == "" then
		return "中文名不能为空"
	end
	if type(draft.summary) ~= "string" or util.trim(draft.summary) == "" then
		return "一句话定义不能为空"
	end
	local len = utf8.len(draft.summary) or #draft.summary
	if len > 120 then
		return "定义最多 120 个字符"
	end
	if type(draft.labels) == "table" and #draft.labels > kinds.labelLimit.term then
		return "标签最多 3 个"
	end
	if type(draft.category) ~= "string" or not kinds.isCategory(kinds.TERM, draft.category) then
		return "分类无效"
	end
	return nil
end

function M.merge(presets: { Term }, custom: { [string]: CustomTerm }, flags: Flags): { Term }
	local out: { Term } = {}
	for _, p in ipairs(presets) do
		local t = copy(p)
		t.hidden = flags.hidden[t.id] == true or flags.hideAllPresets
		table.insert(out, t)
	end
	for id, c in pairs(custom) do
		table.insert(out, {
			id = id,
			name = c.name,
			nameEn = c.nameEn or "",
			aliases = copy(c.aliases or {}),
			labels = copy(c.labels or {}),
			category = c.category,
			summary = c.summary,
			body = c.body or "",
			related = copy(c.related or {}),
			source = c.source or "",
			builtin = false,
			hidden = flags.hidden[id] == true,
		})
	end
	return out
end

return M
