--!strict
-- 预置目录读取：按 kind 扫 presets/prompts 或 presets/terms；文件错误进入 errors，不阻塞。

local kinds = require("./kinds")
local templates = require("./templates")
local terms = require("./terms")

local M = {}

export type LoadResult = {
	entries: { any },
	errors: { { id: string, error: string } },
}

local cache: { [string]: LoadResult } = {}

local function parse(kind: string, id: string, text: string): any?
	if kind == kinds.TERM then
		return terms.parsePreset(id, text)
	end
	return templates.parsePreset(text)
end

function M.load(kind: string): LoadResult
	local hit = cache[kind]
	if hit then
		return hit
	end
	local entries: { any } = {}
	local errors: { { id: string, error: string } } = {}
	local dir = kinds.presetDir[kind] or kinds.presetDir.prompt
	local ok, names = pcall(tern.fs.list, dir)
	if ok then
		local files: { string } = {}
		for _, name in names do
			if name:sub(-3) == ".md" then
				table.insert(files, name)
			end
		end
		table.sort(files)
		for _, name in ipairs(files) do
			local id = name:sub(1, -4)
			local readOk, text = pcall(tern.fs.read, dir .. "/" .. name)
			if readOk and type(text) == "string" then
				local entry = parse(kind, id, text)
				if entry then
					if entry.id ~= id then
						table.insert(errors, { id = id, error = "frontmatter id 与文件名不一致" })
					end
					table.insert(entries, entry)
				else
					table.insert(errors, { id = id, error = "frontmatter 缺少必填字段" })
				end
			else
				table.insert(errors, { id = id, error = "文件不可读" })
			end
		end
	end
	local result = { entries = entries, errors = errors }
	cache[kind] = result
	return result
end

function M.reload(kind: string?)
	if kind then
		cache[kind] = nil
	else
		cache = {}
	end
end

return M
