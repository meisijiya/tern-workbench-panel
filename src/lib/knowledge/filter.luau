--!strict
-- 统一筛选：kind 无关的范围、分类、屏蔽与查询；排序读取每分类的手动顺序。

local kinds = require("./kinds")
local library = require("./library")
local util = require("../common/text")

local M = {}

export type Options = {
	category: string?,
	scope: string?,
	query: string?,
	showHidden: boolean?,
}

local function haystack(entry: any): string
	local parts = {
		entry.name or "",
		entry.nameEn or "",
		entry.summary or "",
		entry.body or "",
		entry.command or "",
	}
	for _, list in ipairs({ entry.aliases or {}, entry.labels or {} }) do
		for _, value in ipairs(list) do
			table.insert(parts, value)
		end
	end
	return table.concat(parts, " "):lower()
end

local function matches(entry: any, category: string?, scope: string, query: string, showHidden: boolean): boolean
	if entry.hidden and not showHidden then
		return false
	end
	if scope == "preset" and not entry.builtin then
		return false
	end
	if scope == "custom" and entry.builtin then
		return false
	end
	if category and entry.category ~= category then
		return false
	end
	if query ~= "" and not string.find(haystack(entry), query, 1, true) then
		return false
	end
	return true
end

local function arrange(entries: { any }, order: { string }): { any }
	local byId: { [string]: any } = {}
	for _, entry in ipairs(entries) do
		byId[entry.id] = entry
	end
	local out: { any } = {}
	local seen: { [string]: boolean } = {}
	for _, id in ipairs(order or {}) do
		local entry = byId[id]
		if entry and not seen[id] then
			seen[id] = true
			table.insert(out, entry)
		end
	end
	local missing: { any } = {}
	for _, entry in ipairs(entries) do
		if not seen[entry.id] then
			table.insert(missing, entry)
		end
	end
	table.sort(missing, function(a: any, b: any): boolean
		local an = string.lower(a.nameEn or a.name or a.id)
		local bn = string.lower(b.nameEn or b.name or b.id)
		if an == bn then
			return a.id < b.id
		end
		return an < bn
	end)
	for _, entry in ipairs(missing) do
		table.insert(out, entry)
	end
	return out
end

function M.visible(kind: string, presets: any, lib: library.Library, opts: Options?): { any }
	local options = opts or {}
	local category = options.category
	local scope = options.scope or "all"
	local query = options.query and util.trim(options.query):lower() or ""
	local showHidden = options.showHidden == true
	local all = library.entries(lib, kind)

	if kind == kinds.TERM and category and category ~= kinds.fallback.term then
		local has = false
		for _, entry in ipairs(all) do
			if entry.category == category then
				has = true
				break
			end
		end
		if not has then
			category = kinds.fallback.term
		end
	end

	local out: { any } = {}
	for _, entry in ipairs(all) do
		if matches(entry, category, scope, query, showHidden) then
			table.insert(out, entry)
		end
	end
	return arrange(out, library.orderOf(lib, kind, category or kinds.fallback[kind] or "其他"))
end

return M
