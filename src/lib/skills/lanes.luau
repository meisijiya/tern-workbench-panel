--!strict
-- 泳道：直接取自技能包原生阶段链（spec §4）。插件自带映射，因为包本身不声明 lane。
-- 不在任何命名 lane 的技能落入「旁路与专项」，绝不丢弃。

local util = require("../common/util")
local skills = require("./skills")

local M = {}

export type Skill = skills.Skill

export type Lane = {
	id: string,
	title: string,
	source: string?,
	-- 什么时候走这条道：面板里光有技能名，用户不知道此刻该点哪个
	hint: string,
	skills: { string },
}

--- 七条泳道；Matt 五条取自 spec §4，「工程治理」收录 oil-dev-skills 的独立技能，「土豆姐」收录 cursor/plugins 的独立技能，未命中的落入「旁路与专项」。
local LANES: { Lane } = {
	{ id = "entry", title = "入口", hint = "想法没成形、有 bug 要定位、不知道该做哪个 → 从这里进",
		skills = { "ask-matt", "triage", "diagnosing-bugs", "wayfinder", "grill-with-docs" } },
	{ id = "planning", title = "规划", hint = "方向已定，要把结论落成 spec 与可做的票",
		skills = { "to-spec", "to-tickets" } },
	{ id = "implementation", title = "实施", hint = "手里已有明确的票或需求；小改直接在会话里 /implement",
		skills = { "implement", "implement-spec", "tdd" } },
	{ id = "review", title = "审查与交付", hint = "代码写完：审 diff、发 PR、复盘这次哪里跑偏",
		skills = { "code-review", "pr", "retro" } },
	{ id = "oil", title = "工程治理", hint = "工程化开发与目录治理：仓内探索、风险审查、零行为变化重构与全仓体检",
		skills = { "oil-explore", "oil-code-review", "oil-refactor", "oil-govern" } },
	{ id = "cursor", title = "土豆姐", source = "土豆姐", hint = "从 cursor/plugins 吸收的独立能力：影响面、证据验证、纠错、写作与代码质量、UI/CLI 实机验证、Git/PR 交付",
		skills = {
			"blast-radius",
			"verify-this",
			"correct",
			"benchmark-checklist",
			"unslop",
			"architect",
			"why",
			"technical-writing",
			"thermo-nuclear-code-quality-review",
			"deslop",
			"control-ui",
			"control-cli",
			"pr-review-canvas",
			"check-compiler-errors",
			"fix-ci",
			"loop-on-ci",
			"fix-merge-conflicts",
			"get-pr-comments",
			"new-branch-and-pr",
			"make-pr-easy-to-review",
		} },
	{ id = "side", title = "旁路与专项", hint = "不在主干流程上的一次性技能：调研、原型、人肉步骤、交接",
		skills = {} },
}
M.LANES = LANES

--- 返回包含该技能的泳道，不在任何泳道返回 nil。
function M.laneOf(name: string): Lane?
	for _, lane in ipairs(M.LANES) do
		if util.contains(lane.skills, name) then
			return lane
		end
	end
	return nil
end

--- 按 lane 顺序归组；未命中的技能落入最后一个 lane（旁路与专项）。
function M.groupSkills(skillsIn: { Skill }): { Lane }
	local out: { Lane } = {}
	local placed: { [string]: boolean } = {}
	for _, lane in ipairs(M.LANES) do
		local group: Lane = { id = lane.id, title = lane.title, source = lane.source, hint = lane.hint, skills = {} }
		for _, sk in ipairs(skillsIn) do
			if util.contains(lane.skills, sk.name) then
				table.insert(group.skills, sk.name)
				placed[sk.name] = true
			end
		end
		table.insert(out, group)
	end
	local side = out[#out]
	for _, sk in ipairs(skillsIn) do
		if not placed[sk.name] then
			table.insert(side.skills, sk.name)
		end
	end
	return out
end

return M
