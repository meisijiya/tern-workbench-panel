--!strict
-- 知识库 v2：一个 kv key 下按 kind 分表；只有宿主半边写。

local catalog = require("./catalog")
local kinds = require("./kinds")
local templates = require("./templates")

local M = {}

export type KindState = {
	custom: { [string]: any },
	hidden: { [string]: boolean },
	hideAllPresets: boolean,
	order: { [string]: { string } },
}

export type Library = {
	version: number,
	seq: number,
	nextId: number,
	kinds: { [string]: KindState },
	files: { [string]: string },
}

local KEY = "library"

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


local function emptyKind(): KindState
	return { custom = {}, hidden = {}, hideAllPresets = false, order = {} }
end

local function empty(): Library
	return {
		version = 2,
		seq = 0,
		nextId = 1,
		kinds = { prompt = emptyKind(), term = emptyKind() },
		files = {},
	}
end

M.empty = empty

local function stringList(value: any, limit: number?): { string }
	local out: { string } = {}
	if type(value) ~= "table" then
		return out
	end
	for _, item in ipairs(value) do
		if type(item) == "string" and item ~= "" and (not limit or #out < limit) then
			table.insert(out, item)
		end
	end
	return out
end

local function sanitizePrompt(t: any, id: string): templates.CustomTemplate?
	if type(t) ~= "table" or type(t.name) ~= "string" or t.name == "" then
		return nil
	end
	return {
		id = id,
		name = t.name,
		nameEn = t.name,
		labels = stringList(t.labels, kinds.labelLimit.prompt),
		body = type(t.body) == "string" and t.body or "",
		command = type(t.command) == "string" and t.command or "",
		category = templates.categoryOf(if type(t.category) == "string" then t.category else nil),
	}
end

local function sanitizeTerm(t: any, id: string): any?
	if type(t) ~= "table" or type(t.name) ~= "string" or t.name == "" then
		return nil
	end
	if type(t.summary) ~= "string" or t.summary == "" then
		return nil
	end
	return {
		id = id,
		name = t.name,
		nameEn = type(t.nameEn) == "string" and t.nameEn or "",
		aliases = stringList(t.aliases),
		labels = stringList(t.labels, kinds.labelLimit.term),
		category = kinds.isCategory(kinds.TERM, tostring(t.category)) and t.category or kinds.fallback.term,
		summary = t.summary,
		body = type(t.body) == "string" and t.body or "",
		related = stringList(t.related),
		source = type(t.source) == "string" and t.source or "",
	}
end

local function readKind(value: any, kind: string, lib: Library)
	local ks = lib.kinds[kind]
	if type(value) ~= "table" then
		return
	end
	local custom = value.custom
	if type(custom) == "table" then
		for id, entry in pairs(custom) do
			if type(id) == "string" then
				local clean = if kind == kinds.PROMPT
					then sanitizePrompt(entry, id)
					else sanitizeTerm(entry, id)
				if clean then
					ks.custom[id] = clean
				end
			end
		end
	end
	if type(value.hidden) == "table" then
		for id, flag in pairs(value.hidden) do
			if type(id) == "string" and flag == true then
				ks.hidden[id] = true
			end
		end
	end
	ks.hideAllPresets = value.hideAllPresets == true
	if type(value.order) == "table" then
		for category, ids in pairs(value.order) do
			if kinds.isCategory(kind, category) and type(ids) == "table" then
				ks.order[category] = stringList(ids)
			end
		end
	end
end

--- 读取；v1 顶层形状在内存里归一化为 v2。读失败退回空库。
function M.read(): Library
	local ok, value = pcall(tern.kv.get, KEY)
	if not ok or type(value) ~= "table" then
		return empty()
	end
	local lib = empty()
	lib.version = 2
	lib.seq = type(value.seq) == "number" and value.seq or 0
	lib.nextId = type(value.nextId) == "number" and value.nextId or 1
	if type(value.files) == "table" then
		for id, name in pairs(value.files) do
			if type(id) == "string" and type(name) == "string" then
				lib.files[id] = name
			end
		end
	end
	if type(value.kinds) == "table" then
		readKind(value.kinds.prompt, kinds.PROMPT, lib)
		readKind(value.kinds.term, kinds.TERM, lib)
	else
		-- v1：所有字段都在顶层，只属于 prompt。
		readKind(value, kinds.PROMPT, lib)
	end
	return lib
end

--- 把旧 v1 顶层形状并入 prompt；供迁移旧插件 kv 使用。
function M.applyV1(lib: Library, value: any)
	readKind(value, kinds.PROMPT, lib)
end

function M.write(lib: Library)
	local out = {
		version = 2,
		seq = lib.seq,
		nextId = lib.nextId,
		kinds = {
			prompt = lib.kinds.prompt,
			term = lib.kinds.term,
		},
		files = lib.files,
	}
	tern.kv.set(KEY, out)
end

function M.kindState(lib: Library, kind: string): KindState
	local ks = lib.kinds[kind]
	if not ks then
		ks = emptyKind()
		lib.kinds[kind] = ks
	end
	return ks
end

function M.entry(lib: Library, kind: string, id: string): any?
	return M.kindState(lib, kind).custom[id]
end

function M.isHidden(lib: Library, kind: string, id: string, builtin: boolean): boolean
	local ks = M.kindState(lib, kind)
	return ks.hidden[id] == true or (builtin and ks.hideAllPresets)
end

function M.orderOf(lib: Library, kind: string, category: string): { string }
	return M.kindState(lib, kind).order[category] or {}
end

function M.setOrder(lib: Library, kind: string, category: string, ids: { string })
	M.kindState(lib, kind).order[category] = ids
end

function M.nextCustomId(lib: Library, kind: string): string
	local prefix = kinds.idPrefix[kind] or "c"
	local ks = M.kindState(lib, kind)
	local n = lib.nextId
	while ks.custom[prefix .. tostring(n)] do
		n += 1
	end
	lib.nextId = n + 1
	return prefix .. tostring(n)
end

--- 知识库里的全部条目（预置 + 自定义），带屏蔽状态。
function M.entries(lib: Library, kind: string): { any }
	local presets = catalog.load(kind).entries
	local ks = M.kindState(lib, kind)
	local out: { any } = {}
	for _, p in ipairs(presets) do
		local t = copy(p)
		t.hidden = M.isHidden(lib, kind, t.id, true)
		table.insert(out, t)
	end
	for id, c in pairs(ks.custom) do
		local t = copy(c)
		t.id = id
		t.builtin = false
		t.hidden = M.isHidden(lib, kind, id, false)
		table.insert(out, t)
	end
	return out
end

return M
