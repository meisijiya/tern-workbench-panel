--!strict
-- 技能发现与归组：Matt 包 + cursor/plugins 的独立技能，按泳道排序。
-- 只读探测，不安装、不升级。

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

--- 装填技能面板：Matt 包 + cursor/plugins 的独立技能，按泳道分组。
function M.load(state: State, cwd: string?)
	local resolved, err = paths.resolvePackage()
	if not resolved and err then
		return
	end
	local visible: { skills.Skill } = {}
	local version: string? = nil
	if resolved then
		local pkg = skills.readPackage(resolved.root, resolved.version)
		if pkg then
			version = pkg.version
			for _, s in ipairs(pkg.skills) do
				if state.showHidden or not skills.isHidden(s) then
					table.insert(visible, s)
				end
			end
		elseif state.hasSkills then
			return
		end
	end
	local have: { [string]: boolean } = {}
	for _, s in ipairs(visible) do
		have[s.name] = true
	end
	local home = paths.home()
	if home then
		local regText: string? = nil
		local okReg, textReg = pcall(tern.fs.read, home .. "/.omp/plugins/installed_plugins.json")
		if okReg and type(textReg) == "string" then
			regText = textReg
		end
		for _, group in ipairs(extra.GROUPS) do
			for _, name in ipairs(group.names) do
				if not have[name] then
					local hit = paths.findSkillDir({
						home = home,
						name = name,
						registryText = regText,
						projectRoot = state.root or cwd,
						cachePrefix = group.cachePrefix,
					})
					if hit then
						local skPath = hit.root .. "/SKILL.md"
						local ok, text = pcall(tern.fs.read, skPath)
						if ok and type(text) == "string" then
							local sk = skills.parseSkill(hit.root, skPath, text)
							if sk then
								sk.origin = group.label
								sk.category = group.label
								have[name] = true
								table.insert(visible, sk)
							end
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
