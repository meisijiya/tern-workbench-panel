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
		hint = "从 cursor/plugins 吸收的独立能力：影响面、证据验证、纠错、写作与代码质量、UI/CLI 实机验证、Git/PR 交付",
		names = {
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
		},
		summaries = {
			["blast-radius"] = "找出 diff 之外会被影响的调用方、状态与运行路径。",
			["verify-this"] = "用对照证据证明或否定一个主张，给出 VERIFIED / NOT VERIFIED / INCONCLUSIVE。",
			["correct"] = "把反复出现的代理错误固化成类型、lint 或测试。",
			["benchmark-checklist"] = "审查基准测量是否有效，确认测到的是真实工作。",
			["unslop"] = "清除 AI 套话、空泛措辞与格式痕迹。",
			["architect"] = "写代码前先定类型、签名与模块边界，比较两种结构再选。",
			["why"] = "从 commit、PR 与讨论记录追溯设计原因、取舍与回归背景。",
			["technical-writing"] = "文档、PR 描述与提交信息的结构、句子与用词规范。",
			["thermo-nuclear-code-quality-review"] = "以极高严格度审查抽象、大文件与条件链，优先寻找能删掉复杂度的结构改法。",
			["deslop"] = "清理 diff 中多余的注释、防御性检查、any 转换与杂乱嵌套。",
			["control-ui"] = "用本地浏览器或 CDP 驱动界面，采集截图、可访问性与性能证据。",
			["control-cli"] = "用 tmux、PTY 或运行时检查器驱动 CLI/TUI，采集输出与性能证据。",
			["pr-review-canvas"] = "用 gh 拉取 PR 数据，生成带差异渲染与批注的交互式 HTML 审查页。",
			["check-compiler-errors"] = "运行编译与类型检查，按文件归类错误并修复高置信项。",
			["fix-ci"] = "定位失败的 PR 检查，按最小改动逐个修复并重查。",
			["loop-on-ci"] = "以 gh pr checks 为准持续监视 PR 检查，修复到通过。",
			["fix-merge-conflicts"] = "解决合并冲突，重新生成锁文件并跑编译、lint 与测试。",
			["get-pr-comments"] = "汇总当前 PR 的评审与讨论意见，按优先级给出行动清单。",
			["new-branch-and-pr"] = "从最新主分支建分支，完成改动、测试、提交并开 PR。",
			["make-pr-easy-to-review"] = "整理提交历史、PR 描述与审查指引，让改动更易审。",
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
