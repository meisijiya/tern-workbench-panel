--!strict
-- 知识类型的唯一分类表：加分类只改这里。

local M = {}

M.PROMPT = "prompt"
M.TERM = "term"

M.categories = {
	prompt = { "编程", "文书", "思考", "学习", "执行", "其他" },
	term = { "前端", "后端", "测试", "文书", "其他" },
}

M.fallback = { prompt = "其他", term = "其他" }
M.presetDir = { prompt = "presets/prompts", term = "presets/terms" }
M.labelLimit = { prompt = 3, term = 3 }
M.idPrefix = { prompt = "c", term = "t" }

function M.isKind(kind: string): boolean
	return kind == M.PROMPT or kind == M.TERM
end

function M.categoriesOf(kind: string): { string }
	return M.categories[kind] or M.categories.prompt
end

function M.isCategory(kind: string, category: string): boolean
	for _, c in ipairs(M.categoriesOf(kind)) do
		if c == category then
			return true
		end
	end
	return false
end

return M
