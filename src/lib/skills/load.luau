--!strict
-- 技能发现与归组：Matt 包 + cursor/plugins 的独立技能，按泳道排序。
-- 只读探测，不安装、不升级。

local builtin = require("./builtin")
local extra = require("./extra")
local lanes = require("./lanes")
local paths = require("./paths")
local skills = require("./skills")

local M = {}

export type State = {
	skillVersion: string?,
	hasSkills: boolean,
	showHidden: boolean,
	skills: { skills.Skill },
	lanes: { lanes.Lane },
	root: string?,
	-- manifest 条目索引（name -> Entry）与顺序，宿主启停与包状态复用。
	builtin: { [string]: builtin.Entry },
	builtinOrder: { string },
}

--- 按泳道顺序排平的技能表。
function M.flat(state: State): { skills.Skill }
	local byName: { [string]: skills.Skill } = {}
	for _, s in ipairs(state.skills) do
		byName[s.name] = s
	end
	local out: { skills.Skill } = {}
	for _, lane in ipairs(state.lanes) do
		for _, name in ipairs(lane.skills) do
			local s = byName[name]
			if s then
				table.insert(out, s)
			end
		end
	end
	return out
end

--- 装填技能面板：Matt 包 + 随插件内置的 22 个技能（按 manifest 顺序），按泳道分组。
--- 内置技能缺失或 manifest 无效时只记录 warning，不回退本机副本。
function M.load(state: State, cwd: string?)
	local rows: { skills.Skill } = {}
	local version: string? = nil
	local mattLoaded = false
	local resolved = paths.resolvePackage()
	if resolved then
		local pkg = skills.readPackage(resolved.root, resolved.version)
		if pkg then
			mattLoaded = true
			version = pkg.version
			for _, s in ipairs(pkg.skills) do
				if state.showHidden or not skills.isHidden(s) then
					table.insert(rows, s)
				end
			end
		end
	end
	if not mattLoaded then
		-- Matt 包临时不可读时保留上一轮的 Matt 技能，但内置技能仍照常加载。
		version = state.skillVersion
		for _, s in ipairs(state.skills) do
			if not s.builtin and (state.showHidden or not skills.isHidden(s)) then
				table.insert(rows, s)
			end
		end
	end
	local visible = rows
	local have: { [string]: boolean } = {}
	for _, s in ipairs(visible) do
		have[s.name] = true
	end

	state.builtin = {}
	state.builtinOrder = {}
	local okDir, dirValue = pcall(function()
		return tern.plugin.dir
	end)
	local pluginDir = if okDir and type(dirValue) == "string" and dirValue ~= "" then dirValue else nil
	local manifestPath = if pluginDir then pluginDir .. "/vendor/upstreams.json" else nil
	local manifestText: any = nil
	local okManifest = false
	if manifestPath then
		okManifest, manifestText = pcall(tern.fs.read, manifestPath)
	end
	if not pluginDir then
		tern.log.warn("skills", "builtin manifest unavailable: plugin.dir missing")
	elseif not okManifest or type(manifestText) ~= "string" then
		tern.log.warn("skills", "builtin manifest missing: " .. manifestPath)
	else
		local okDecode, decoded = pcall(tern.json.decode, manifestText)
		if not okDecode then
			tern.log.warn("skills", "builtin manifest decode failed: " .. tostring(decoded))
		else
			local parsed, parseErr = builtin.parse(decoded)
			if not parsed then
				tern.log.warn("skills", "builtin manifest invalid: " .. tostring(parseErr))
			else
				state.builtin = parsed.byName
				for _, entry in ipairs(parsed.entries) do
					table.insert(state.builtinOrder, entry.name)
				end
				local labelByGroup: { [string]: string } = {}
				for _, group in ipairs(extra.GROUPS) do
					labelByGroup[group.id] = group.label
				end
				for _, entry in ipairs(parsed.entries) do
					if not have[entry.name] then
						local dir = pluginDir .. "/vendor/skills/" .. entry.name
						local skPath = dir .. "/SKILL.md"
						local ok, text = pcall(tern.fs.read, skPath)
						if ok and type(text) == "string" then
							local sk = skills.parseSkill(dir, skPath, text)
							if sk then
								local label = labelByGroup[entry.group] or entry.group
								sk.origin = label
								sk.category = label
								sk.builtin = true
								sk.group = entry.group
								sk.baseCommit = entry.baseCommit
								have[entry.name] = true
								table.insert(visible, sk)
							else
								tern.log.warn("skills", "builtin skill invalid: " .. skPath)
							end
						else
							tern.log.warn("skills", "builtin skill missing: " .. skPath)
						end
					end
				end
			end
		end
	end

	state.hasSkills = #visible > 0
	state.skillVersion = version
	state.skills = visible
	state.lanes = lanes.groupSkills(visible)
end

return M
