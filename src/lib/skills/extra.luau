--!strict
-- 外部技能分组：不在 Matt 合同内，按来源成组并打来源标签。
-- 这里只声明身份；正文仍从用户已安装的 skill 目录只读加载。

local M = {}

export type Group = {
	id: string,
	label: string,
	hint: string,
	names: { string },
	summaries: { [string]: string }?,
	cachePrefix: string?,
}

M.GROUPS = {
	{
		id = "cursor",
		label = "土豆姐",
		hint = "从 cursor/plugins 吸收的独立能力：影响面、证据验证、纠错、基准与去 AI 味",
		names = { "blast-radius", "verify-this", "correct", "benchmark-checklist", "unslop" },
		summaries = {
			["blast-radius"] = "找出 diff 之外会被影响的调用方、状态与运行路径。",
			["verify-this"] = "用对照证据证明或否定一个主张，给出 VERIFIED / NOT VERIFIED / INCONCLUSIVE。",
			["correct"] = "把反复出现的代理错误固化成类型、lint 或测试。",
			["benchmark-checklist"] = "审查基准测量是否有效，确认测到的是真实工作。",
			["unslop"] = "清除 AI 套话、空泛措辞与格式痕迹。",
		},
		cachePrefix = "cursor-plugins___",
	},
	{
		id = "oil",
		label = "oil-dev",
		hint = "工程化开发与目录治理：仓内探索、风险审查、零行为变化重构与全仓体检",
		names = { "oil-explore", "oil-code-review", "oil-refactor", "oil-govern" },
	},
} :: { Group }

function M.summaryFor(name: string): string?
	for _, group in ipairs(M.GROUPS) do
		if group.summaries then
			local summary = group.summaries[name]
			if summary and summary ~= "" then
				return summary
			end
		end
	end
	return nil
end

return M
