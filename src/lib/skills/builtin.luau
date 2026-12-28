--!strict
-- 插件内置技能的 manifest 解析（纯逻辑，无 tern.*）。
-- 运行时只读 name/group/repo/path/baseCommit/license；其余字段留给维护者同步脚本。

local M = {}

export type Entry = {
	name: string,
	group: string,
	repo: string,
	path: string,
	baseCommit: string,
	license: string,
}

export type Parsed = {
	entries: { Entry },
	byName: { [string]: Entry },
}

local GROUPS = { cursor = true, oil = true }

local REQUIRED = { "name", "group", "repo", "path", "baseCommit", "license" }

--- 解析已解码的 manifest：返回按 manifest 顺序的条目与按 name 的索引。
--- schema 不对、字段缺失/非字符串、未知 group、重复 name 时返回 nil 与错误说明。
function M.parse(decoded: any): (Parsed?, string?)
	if type(decoded) ~= "table" then
		return nil, "manifest is not an object"
	end
	if decoded.schema ~= 1 then
		return nil, "manifest schema must be 1"
	end
	local rawSkills = decoded.skills
	if type(rawSkills) ~= "table" then
		return nil, "manifest skills is not an array"
	end
	local keyCount = 0
	for key in pairs(rawSkills) do
		if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then
			return nil, "manifest skills is not an array"
		end
		keyCount += 1
	end
	if keyCount == 0 or keyCount ~= #rawSkills then
		return nil, "manifest skills is not an array"
	end
	local entries: { Entry } = {}
	local byName: { [string]: Entry } = {}
	for i, raw in ipairs(rawSkills) do
		if type(raw) ~= "table" then
			return nil, string.format("skills[%d] is not an object", i)
		end
		for _, field in ipairs(REQUIRED) do
			local value = raw[field]
			if type(value) ~= "string" or value == "" then
				return nil, string.format("skills[%d]: missing or invalid %s", i, field)
			end
		end
		local group = raw.group :: string
		if not GROUPS[group] then
			return nil, string.format("skills[%d]: unknown group %s", i, group)
		end
		local name = raw.name :: string
		if byName[name] then
			return nil, string.format("skills[%d]: duplicate name %s", i, name)
		end
		local entry: Entry = {
			name = name,
			group = group,
			repo = raw.repo :: string,
			path = raw.path :: string,
			baseCommit = raw.baseCommit :: string,
			license = raw.license :: string,
		}
		table.insert(entries, entry)
		byName[name] = entry
	end
	return { entries = entries, byName = byName }, nil
end

return M
