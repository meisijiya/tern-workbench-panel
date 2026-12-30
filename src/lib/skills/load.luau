--!strict
-- 技能发现与归组：Matt 包 + cursor/plugins 的独立技能 + 已装单技能包，产出双轴泳道。
-- 只读探测，不安装、不升级。

local builtin = require("./builtin")
local extra = require("./extra")
local lanes = require("./lanes")
local packs = require("./packs")
local paths = require("./paths")
local skills = require("./skills")

local M = {}

export type State = {
	skillVersion: string?,
	hasSkills: boolean,
	showHidden: boolean,
	skills: { skills.Skill },
	flowLanes: { lanes.Lane },
	scenarioLanes: { lanes.Lane },
	root: string?,
	-- manifest 条目索引（name -> Entry）与顺序，宿主启停与包状态复用。
	builtin: { [string]: builtin.Entry },
	builtinOrder: { string },
}

--- 按 state.skills 顺序排平的技能表。
function M.flat(state: State): { skills.Skill }
	local out: { skills.Skill } = {}
	for _, s in ipairs(state.skills) do
		table.insert(out, s)
	end
	return out
end

--- 探测已安装的独立技能包，追加到 visible；缺装、找不到文档、解析失败都静默跳过。
local function loadOptionalPacks(visible: { skills.Skill }, have: { [string]: boolean }, state: State, cwd: string?)
	local home = paths.home()
	local projectRoot = state.root or cwd
	local registryText: any = nil
	if home then
		local ok, text = pcall(tern.fs.read, home .. "/.omp/plugins/installed_plugins.json")
		if ok and type(text) == "string" then
			registryText = text
		end
	end
	for _, pack in ipairs(packs.PACKS) do
		-- 跳过内置包与 Matt 包（Matt 由 resolvePackage 加载）
		if pack.builtin == true or pack.id == "mattpocock" then
			continue
		end
		if not pack.skillName and not pack.registryKey then
			continue
		end
		local name = pack.skillName or pack.id
		local roots: { string } = {}
		if pack.skillName then
			local hit = paths.findSkillDir({
				home = home,
				name = pack.skillName,
				registryText = registryText,
				registryKey = pack.registryKey,
				projectRoot = projectRoot,
				cachePrefix = pack.id .. "___",
			})
			if hit then
				table.insert(roots, hit.root)
			end
		elseif pack.registryKey and registryText then
			local entry = paths.parseRegistryEntry(registryText, pack.registryKey)
			if entry and entry.installPath and entry.installPath ~= "" then
				table.insert(roots, entry.installPath)
			end
		end
		for _, root in ipairs(roots) do
			local candidates = {
				root .. "/SKILL.md",
				root .. "/" .. name .. "/SKILL.md",
				root .. "/skills/" .. name .. "/SKILL.md",
				-- 目录名与技能名不一致的包（如 taste-skill/skills/taste-skill）
				root .. "/skills/" .. pack.id .. "/SKILL.md",
			}
			for _, p in ipairs(candidates) do
				local exists = false
				pcall(function()
					exists = tern.fs.exists(p) == true
				end)
				if exists then
					local ok, text = pcall(tern.fs.read, p)
					if ok and type(text) == "string" then
						local dir = p:gsub("/SKILL%.md$", "")
						local sk = skills.parseSkill(dir, p, text)
						if sk and not have[sk.name] then
							sk.origin = pack.title
							have[sk.name] = true
							table.insert(visible, sk)
						end
					end
					break
				end
			end
		end
	end
end

--- 装填技能面板：Matt 包 + 随插件内置的 22 个技能（按 manifest 顺序）+ 已装单技能包，按双轴分组。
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
				for _, entry in ipairs(parsed.entries) do
					if not have[entry.name] then
						local dir = pluginDir .. "/vendor/skills/" .. entry.name
						local skPath = dir .. "/SKILL.md"
						local ok, text = pcall(tern.fs.read, skPath)
						if ok and type(text) == "string" then
							local sk = skills.parseSkill(dir, skPath, text)
							if sk then
								local label = extra.labelFor(entry.group)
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
					else
						tern.log.warn("skills", "builtin skill skipped: name already exists: " .. entry.name)
					end
				end
			end
		end
	end

	loadOptionalPacks(visible, have, state, cwd)

	state.hasSkills = #visible > 0
	state.skillVersion = version
	state.skills = visible
	state.flowLanes = lanes.groupSkills("flow", visible)
	state.scenarioLanes = lanes.groupSkills("scenario", visible)
end

return M
