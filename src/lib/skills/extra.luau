--!strict
-- 从 cursor/plugins 吸收的独立技能：不在 Matt 合同内，单独成泳道并打来源标签。
-- 这里只声明身份；正文仍从用户已安装的 skill 目录只读加载。

local M = {}

M.LABEL = "土豆姐"

M.NAMES = {
	"blast-radius",
	"verify-this",
	"correct",
	"benchmark-checklist",
	"unslop",
}

M.HINT = "从 cursor/plugins 吸收的独立能力：影响面、证据验证、纠错、基准与去 AI 味"

M.SUMMARIES = {
	["blast-radius"] = "找出 diff 之外会被影响的调用方、状态与运行路径。",
	["verify-this"] = "用对照证据证明或否定一个主张，给出 VERIFIED / NOT VERIFIED / INCONCLUSIVE。",
	["correct"] = "把反复出现的代理错误固化成类型、lint 或测试。",
	["benchmark-checklist"] = "审查基准测量是否有效，确认测到的是真实工作。",
	["unslop"] = "清除 AI 套话、空泛措辞与格式痕迹。",
}

function M.summary(name: string, fallback: string?): string
	return M.SUMMARIES[name] or fallback or ""
end

return M
