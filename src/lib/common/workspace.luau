--!strict
-- 顶部五个工作区标签：技能 / 提示词 / 术语 / 任务板 / 技能包。

local ui = tern.ui
type Node = any

local M = {}

M.KEY = "workspace"
M.TABS = { "skills", "prompts", "terms", "board", "packs" }
M.LABEL = { skills = "技能", prompts = "提示词", terms = "术语", board = "任务板", packs = "技能包" }
M.SHORT = { skills = "技能", prompts = "提示", terms = "术语", board = "任务", packs = "包" }

function M.tabs(state: { workspace: string }, cols: number): Node
	local items: { any } = {}
	for _, id in ipairs(M.TABS) do
		table.insert(items, { id = id, label = if cols < 72 then M.SHORT[id] else M.LABEL[id] })
	end
	local tabs = ui.node("tabs", { key = M.KEY, variant = "underline", active = state.workspace, items = items })
	return ui.node("row", { key = "workspace-row", justify = "center" }, { tabs })
end

return M
