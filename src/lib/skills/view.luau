--!strict
-- 技能页：每个泳道一张可折叠卡片。

local enable = require("./enable")
local lanes = require("./lanes")
local load = require("./load")
local skills = require("./skills")

local ui = tern.ui
type Node = any
local M = {}

export type State = {
	skillVersion: string?,
	hasSkills: boolean,
	showHidden: boolean,
	skillSel: string?,
	skills: { skills.Skill },
	flowLanes: { lanes.Lane },
	scenarioLanes: { lanes.Lane },
	skillAxis: lanes.Axis,
	root: string?,
	skillStatus: { [string]: string },
}

local SKILL_LIST = "skills"

function M.view(state: State): Node
	local main: { Node } = {}

	if not state.hasSkills then
		table.insert(main, ui.text(ui.span("没找到中文技能包", "warning")))
		table.insert(main, ui.text(ui.link(
			"安装：https://github.com/devcxl/mattpocock-skills-zh",
			"https://github.com/devcxl/mattpocock-skills-zh"
		)))
		table.insert(main, ui.code("git clone https://github.com/devcxl/mattpocock-skills-zh", "bash"))
		table.insert(main, ui.text(ui.span(
			"装到 omp 插件缓存的 marketplaces 目录下（或用 omp marketplace 安装）。面板不自带技能，也不代装。装好后点「刷新」。",
			"muted"
		)))
		return ui.col(main)
	end

	table.insert(main, ui.text({
		ui.span("技能", "strong"),
		ui.span(string.format("  %s · %d 个", state.skillVersion or "未知版本", #load.flat(state)), "muted"),
	}))

	local axis = if state.skillAxis == "scenario" then "scenario" else "flow"
	local axisTabs = ui.node("tabs", {
		key = "skillaxis",
		variant = "segmented",
		active = axis,
		items = { { id = "flow", label = "开发流程" }, { id = "scenario", label = "场景" } },
	})
	table.insert(main, ui.node("row", { key = "skill-axis-row", gap = "sm" }, { axisTabs }))

	local laneList = if axis == "scenario" then state.scenarioLanes else state.flowLanes
	local byName: { [string]: skills.Skill } = {}
	for _, s in ipairs(state.skills) do
		byName[s.name] = s
	end
	for i, lane in ipairs(laneList) do
		if #lane.skills == 0 then
			continue
		end
		local items: { any } = {}
		for _, name in ipairs(lane.skills) do
			local s = byName[name]
			if s then
				local tone: string? = if s.name == state.skillSel then "accent" else nil
				local detail: any = nil
				if s.builtin then
					local status = state.skillStatus[s.name] or "unknown"
					local statusTone = enable.statusTone(status)
					detail = ui.span("随插件内置 · " .. enable.statusLabel(status), statusTone)
					if statusTone == "warning" then
						tone = "warning"
					end
				end
				table.insert(items, {
					label = { ui.span(s.name, "strong") },
					detail = detail,
					value = "/skill:" .. s.name,
					icon = "sparkle",
					tone = tone,
				})
			end
		end
		local list = ui.list(items)
		local kids = list.c or {}
		local n = 0
		for _, name in ipairs(lane.skills) do
			if byName[name] then
				n += 1
				local p: { [string]: any } = kids[n].p or {}
				p.key = name
				kids[n].p = p
			end
		end
		local lp: { [string]: any } = list.p or {}
		lp.key = SKILL_LIST .. "_" .. axis .. "_" .. tostring(i)
		lp.selected = state.skillSel
		lp.empty = { ui.span("空", "muted") }
		list.p = lp
		local title = if lane.id == "side" or lane.id == "other" then lane.title else string.format("%d · %s", i, lane.title)
		table.insert(main, ui.card(ui.span(title, "strong"), {
			ui.text(ui.span(lane.hint, "muted")),
			list,
		}, {
			icon = "sparkle",
			meta = ui.span(string.format("%d 个", n), "muted"),
		}))
	end

	return ui.col(main)
end

return M
