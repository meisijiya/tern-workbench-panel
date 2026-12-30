--!strict
-- 技能页双轴泳道：开发流程（flow）× 场景（scenario）。插件自带静态归属表，
-- 一个技能可在同一轴的多条泳道出现；未映射的技能落入该轴最后的兜底泳道，绝不丢弃。

local skills = require("./skills")

local M = {}

export type Skill = skills.Skill
export type Axis = "flow" | "scenario"

export type Lane = {
	id: string,
	title: string,
	-- 什么时候走这条道：面板里光有技能名，用户不知道此刻该点哪个
	hint: string,
	skills: { string },
}

local FLOW_DEFS: { { id: string, title: string, hint: string } } = {
	{ id = "entry", title = "入口与诊断", hint = "需求没成形、有 bug 要定位、不知道用哪个技能 → 从这里进" },
	{ id = "planning", title = "规划与对齐", hint = "把方向问清、写成 spec 与可做的票" },
	{ id = "implementation", title = "实施", hint = "手里已有明确的票或需求，开始改代码" },
	{ id = "verification", title = "验证与审查", hint = "改完先自证：编译、真机、新鲜证据，再审 diff" },
	{ id = "delivery", title = "交付与集成", hint = "整理改动、建 PR、盯 CI、解冲突、处理评审意见" },
	{ id = "retrospective", title = "复盘与治理", hint = "收尾复盘、固化成检查、仓级治理与交接报告" },
	{ id = "side", title = "旁路与专项", hint = "不在主流程上的技能：未归类与一次性专项" },
}

local SCENARIO_DEFS: { { id: string, title: string, hint: string } } = {
	{ id = "planning-research", title = "规划与调研", hint = "需求分诊、调研、盘问、原型、规格与领域建模" },
	{ id = "frontend-ui", title = "前端与界面", hint = "页面/组件设计、UI 真机验证与术语对齐" },
	{ id = "backend-data", title = "后端与数据", hint = "实现、结构重构、编译类型与模块设计" },
	{ id = "testing-debug", title = "测试与排错", hint = "TDD、编译检查、基准测量、bug 诊断与验证工具" },
	{ id = "review-delivery", title = "审查与交付", hint = "PR 整理、评审、CI、冲突与评审意见处理" },
	{ id = "docs-office", title = "文档与办公", hint = "文档/PR 文案、术语表、报告、问卷、教学与交接" },
	{ id = "governance", title = "工程治理", hint = "仓库 setup、hooks、技能创建/评审、规范清理与体检" },
	{ id = "other", title = "其他", hint = "未归类的技能" },
}

local FLOW_OF: { [string]: { string } } = {
	["ask-matt"] = { "entry" },
	["triage"] = { "entry" },
	["wayfinder"] = { "entry" },
	["diagnosing-bugs"] = { "entry", "verification" },
	["oil-explore"] = { "entry", "planning" },
	["why"] = { "entry", "verification" },
	["find-skills"] = { "entry" },
	["wait-what"] = { "entry" },
	["vibehub"] = { "entry", "planning", "implementation" },
	["grill-with-docs"] = { "planning" },
	["grill-me"] = { "planning" },
	["grilling"] = { "planning" },
	["to-spec"] = { "planning" },
	["to-tickets"] = { "planning" },
	["research"] = { "entry", "planning" },
	["prototype"] = { "planning" },
	["domain-modeling"] = { "planning" },
	["codebase-design"] = { "planning", "implementation" },
	["improve-codebase-architecture"] = { "planning", "retrospective" },
	["blast-radius"] = { "planning", "verification" },
	["technical-writing"] = { "planning", "delivery" },
	["to-questionnaire"] = { "planning" },
	["implement"] = { "implementation" },
	["implement-spec"] = { "implementation" },
	["tdd"] = { "implementation" },
	["oil-refactor"] = { "implementation" },
	["check-compiler-errors"] = { "implementation", "verification" },
	["design-taste-frontend"] = { "implementation", "verification" },
	["migrate-to-shoehorn"] = { "implementation" },
	["control-ui"] = { "verification" },
	["control-cli"] = { "verification" },
	["verify-this"] = { "verification" },
	["benchmark-checklist"] = { "verification" },
	["deslop"] = { "verification", "delivery" },
	["code-review"] = { "verification" },
	["thermo-nuclear-code-quality-review"] = { "verification" },
	["pr-review-canvas"] = { "verification", "delivery" },
	["make-pr-easy-to-review"] = { "delivery" },
	["pr"] = { "delivery" },
	["fix-ci"] = { "delivery" },
	["loop-on-ci"] = { "delivery" },
	["fix-merge-conflicts"] = { "delivery" },
	["get-pr-comments"] = { "delivery" },
	["unslop"] = { "delivery" },
	["retro"] = { "retrospective" },
	["correct"] = { "retrospective" },
	["oil-govern"] = { "retrospective" },
	["oil-skill-creator"] = { "retrospective" },
	["answer-me-with-html"] = { "retrospective" },
	["handoff"] = { "retrospective" },
	["writing-for-agents"] = { "retrospective" },
	["setup-matt-pocock-skills"] = { "retrospective" },
	["wizard"] = { "retrospective" },
	["git-guardrails-claude-code"] = { "retrospective" },
	["setup-pre-commit"] = { "retrospective" },
}

local SCENARIO_OF: { [string]: { string } } = {
	["ask-matt"] = { "planning-research" },
	["triage"] = { "planning-research" },
	["wayfinder"] = { "planning-research" },
	["diagnosing-bugs"] = { "planning-research", "testing-debug" },
	["oil-explore"] = { "planning-research", "backend-data" },
	["why"] = { "planning-research" },
	["research"] = { "planning-research" },
	["prototype"] = { "planning-research", "frontend-ui" },
	["grill-with-docs"] = { "planning-research" },
	["grill-me"] = { "planning-research" },
	["grilling"] = { "planning-research" },
	["to-spec"] = { "planning-research" },
	["to-tickets"] = { "planning-research" },
	["domain-modeling"] = { "planning-research", "docs-office" },
	["codebase-design"] = { "planning-research", "backend-data" },
	["improve-codebase-architecture"] = { "planning-research", "governance" },
	["blast-radius"] = { "planning-research", "backend-data", "review-delivery" },
	["to-questionnaire"] = { "planning-research", "docs-office" },
	["vibehub"] = { "planning-research", "frontend-ui", "docs-office" },
	["find-skills"] = { "governance" },
	["design-taste-frontend"] = { "frontend-ui" },
	["control-ui"] = { "frontend-ui", "testing-debug" },
	["implement"] = { "frontend-ui", "backend-data" },
	["implement-spec"] = { "frontend-ui", "backend-data" },
	["oil-refactor"] = { "backend-data" },
	["check-compiler-errors"] = { "backend-data", "testing-debug" },
	["thermo-nuclear-code-quality-review"] = { "backend-data", "review-delivery" },
	["tdd"] = { "testing-debug" },
	["control-cli"] = { "testing-debug" },
	["benchmark-checklist"] = { "testing-debug" },
	["verify-this"] = { "testing-debug", "review-delivery" },
	["migrate-to-shoehorn"] = { "testing-debug" },
	["setup-pre-commit"] = { "testing-debug", "governance" },
	["code-review"] = { "review-delivery" },
	["pr-review-canvas"] = { "review-delivery" },
	["deslop"] = { "review-delivery" },
	["make-pr-easy-to-review"] = { "review-delivery" },
	["pr"] = { "review-delivery" },
	["fix-ci"] = { "review-delivery" },
	["loop-on-ci"] = { "review-delivery" },
	["fix-merge-conflicts"] = { "review-delivery" },
	["get-pr-comments"] = { "review-delivery" },
	["unslop"] = { "docs-office", "review-delivery" },
	["technical-writing"] = { "docs-office" },
	["answer-me-with-html"] = { "docs-office" },
	["handoff"] = { "docs-office" },
	["teach"] = { "docs-office" },
	["wait-what"] = { "docs-office" },
	["writing-for-agents"] = { "docs-office", "governance" },
	["scaffold-exercises"] = { "docs-office" },
	["setup-matt-pocock-skills"] = { "governance" },
	["wizard"] = { "governance" },
	["retro"] = { "governance" },
	["correct"] = { "governance" },
	["oil-govern"] = { "governance" },
	["oil-skill-creator"] = { "governance" },
	["git-guardrails-claude-code"] = { "governance" },
}

--- 按轴归组技能：泳道顺序取自定义，同一技能可进多条泳道；未映射落入该轴最后的兜底泳道。
function M.groupSkills(axis: Axis, skillsIn: { Skill }): { Lane }
	local defs = if axis == "scenario" then SCENARIO_DEFS else FLOW_DEFS
	local mapping = if axis == "scenario" then SCENARIO_OF else FLOW_OF
	local out: { Lane } = {}
	local byId: { [string]: Lane } = {}
	for _, def in ipairs(defs) do
		local lane: Lane = { id = def.id, title = def.title, hint = def.hint, skills = {} }
		table.insert(out, lane)
		byId[def.id] = lane
	end
	local seen: { [string]: { [string]: boolean } } = {}
	local function add(laneId: string, name: string)
		local lane = byId[laneId]
		if not lane then
			return
		end
		local laneSeen = seen[laneId]
		if not laneSeen then
			laneSeen = {}
			seen[laneId] = laneSeen
		end
		if laneSeen[name] then
			return
		end
		laneSeen[name] = true
		table.insert(lane.skills, name)
	end
	local fallback = out[#out].id
	for _, sk in ipairs(skillsIn) do
		local target = mapping[sk.name]
		if target and #target > 0 then
			for _, laneId in ipairs(target) do
				add(laneId, sk.name)
			end
		else
			add(fallback, sk.name)
		end
	end
	return out
end

return M
