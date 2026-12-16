--!strict
-- 模板库模型：预置模板（插件目录，只读）+ 自定义模板（kv），以及分类、筛选与手动排序。
--
-- 预置模板的元数据放在 .md 的 frontmatter 里，解析器只认自己写出的那几个键。

local util = require("../common/text")
local kinds = require("./kinds")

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

M.CATEGORIES = kinds.categories.prompt
M.FALLBACK_CATEGORY = kinds.fallback.prompt

export type Template = {
	id: string,
	name: string,
	nameEn: string,
	labels: { string },
	body: string,
	category: string,
	builtin: boolean,
	command: string?,
	hidden: boolean,
}

export type CustomTemplate = {
	id: string,
	name: string,
	nameEn: string?,
	labels: { string },
	body: string,
	command: string,
	category: string,
}

export type Flags = {
	hideAllPresets: boolean,
	hidden: { [string]: boolean },
}

export type Scope = "all" | "preset" | "custom"

export type Filter = {
	scope: Scope,
	category: string?,
	query: string?,
	showHidden: boolean,
}

--- 这个字符串是不是一个已知分类。
function M.isCategory(value: string): boolean
	return kinds.isCategory(kinds.PROMPT, value)
end

--- 把一个可能为空或过期的分类收敛到固定集合。
function M.categoryOf(value: string?): string
	if value and M.isCategory(value) then
		return value
	end
	return M.FALLBACK_CATEGORY
end

--- 解析一个预置模板文件的内容（frontmatter + 正文）。
function M.parsePreset(text: string): Template?
	local head, body = M.splitFrontmatter(text)
	if not head then
		return nil
	end
	local meta = M.parseFrontmatter(head)
	local id = meta.id
	local name = meta.name
	if not id or not name then
		return nil
	end
	local labels = {}
	if meta.labels and meta.labels ~= "" then
		for part in string.gmatch(meta.labels, "[^,]+") do
			local label = util.trim(part)
			if label ~= "" and #labels < kinds.labelLimit.prompt then
				table.insert(labels, label)
			end
		end
	end
	return {
		id = id,
		name = name,
		nameEn = meta.nameEn or name,
		labels = labels,
		body = util.trim(body),
		category = M.categoryOf(meta.category),
		builtin = true,
		command = nil,
		hidden = false,
	}
end

--- frontmatter 与正文的切分：文件以 "---\n" 开头，其后第一个 "\n---" 行结束 frontmatter。
function M.splitFrontmatter(text: string): (string?, string)
	local head, body = string.match(text, "^%-%-%-\r?\n(.-)\r?\n%-%-%-\r?\n(.*)$")
	if not head then
		return nil, text
	end
	return head, body or ""
end

--- 只认 key: value，value 原样保留（列表用逗号分隔）。
function M.parseFrontmatter(head: string): { [string]: string }
	local meta = {}
	for line in string.gmatch(head, "[^\r\n]+") do
		local key, value = string.match(line, "^([%w_%-]+):%s*(.*)$")
		if key and value then
			meta[key] = util.trim(value)
		end
	end
	return meta
end

--- 命令名合法性：它既是文件名，也是 omp 的命令名。
function M.validCommandName(name: string): boolean
	return name:match("^[a-z0-9][a-z0-9_-]*$") ~= nil
end

--- 按名字生成一条命令名：prompt-<slug>；slug 为空时返回空串。
function M.suggestCommand(name: string): string
	local slug = util.slug(name)
	if slug == "" then
		return ""
	end
	return "prompt-" .. slug
end

--- 模板生效的命令名：自定义模板用自己的，其余按英文名、名字、id 依次生成。
function M.commandName(t: Template): string
	if t.command and M.validCommandName(t.command) then
		return t.command
	end
	local base = M.suggestCommand(t.nameEn)
	if base == "" then
		base = M.suggestCommand(t.name)
	end
	if base == "" then
		base = M.suggestCommand(t.id)
	end
	if base == "" then
		base = "prompt-t" .. t.id
	end
	return base
end

--- 预置与自定义合并成一张表；hidden 从 kv 覆盖。
function M.merge(
	presets: { Template },
	custom: { [string]: CustomTemplate },
	flags: Flags
): { Template }
	local out = {}
	for _, p in presets do
		local t = copy(p)
		t.hidden = flags.hidden[t.id] == true or flags.hideAllPresets
		table.insert(out, t)
	end
	for id, c in custom do
		table.insert(out, {
			id = id,
			name = c.name,
			nameEn = c.name,
			labels = copy(c.labels),
			body = c.body,
			category = c.category,
			builtin = false,
			command = c.command,
			hidden = flags.hidden[id] == true,
		})
	end
	return out
end

--- 筛选：范围 + 分类 + 子串（对名称、英文名、标签与正文做大小写无关匹配）。
function M.filter(list: { Template }, f: Filter): { Template }
	local out = {}
	local query = f.query and util.trim(f.query):lower() or ""
	for _, t in ipairs(list) do
		if t.hidden and not f.showHidden then
			continue
		end
		if f.scope == "preset" and not t.builtin then
			continue
		end
		if f.scope == "custom" and t.builtin then
			continue
		end
		if f.category and t.category ~= f.category then
			continue
		end
		if query ~= "" then
			local haystack = (t.name .. " " .. t.nameEn .. " " .. table.concat(t.labels, " ") .. " " .. t.body):lower()
			if not string.find(haystack, query, 1, true) then
				continue
			end
		end
		table.insert(out, t)
	end
	return out
end

--- 一个列表的完整 id 顺序：已记录的在前，缺的按名称补在后面。
function M.orderedIds(list: { Template }, order: { string }?): { string }
	local byId: { [string]: Template } = {}
	for _, t in ipairs(list) do
		byId[t.id] = t
	end

	local out: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, id in ipairs(order or {}) do
		if byId[id] and not seen[id] then
			seen[id] = true
			table.insert(out, id)
		end
	end

	local missing: { Template } = {}
	for _, t in ipairs(list) do
		if not seen[t.id] then
			table.insert(missing, t)
		end
	end
	table.sort(missing, function(a: Template, b: Template): boolean
		return a.name < b.name
	end)
	for _, t in ipairs(missing) do
		table.insert(out, t.id)
	end
	return out
end

--- 排序：先按手动顺序，未排到的按名称排在后面。
function M.arrange(list: { Template }, order: { string }?): { Template }
	local out: { Template } = copy(list)
	local pos: { [string]: number } = {}
	for i, id in ipairs(M.orderedIds(list, order)) do
		pos[id] = i
	end
	table.sort(out, function(a: Template, b: Template): boolean
		return pos[a.id] < pos[b.id]
	end)
	return out
end

return M
