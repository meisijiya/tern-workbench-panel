--!strict
-- 外部技能包清单：面板引用了哪些包、怎么发现、装没装、什么版本。
-- 纯逻辑：只做表与判定；文件探测、网络检查都在宿主半边。
-- 安装指引照抄上游原文，不自造命令。

local M = {}

export type Pack = {
	id: string,
	title: string,
	-- 面板为什么引用它：一句话说清用途，用户据此判断要不要装。
	purpose: string,
	-- owner/repo，用于仓库链接与「待更新」检查。
	repo: string,
	-- 在 omp 安装登记里的键；nil 表示只按本地目录探测。
	registryKey: string?,
	-- 外部技能的技能名（面板用 /skill:名字 调用）。有它才走技能发现链。
	skillName: string?,
	-- 一个包收录多个技能时用；与 skillName 二选一。
	skillNames: { string }?,
	-- 安装指引，逐行可复制。内置包为空。
	install: { string },
	-- 面板内更新命令（argv 序列）；nil 表示无法由面板执行更新。
	update: { { string } }?,
	-- 随插件内置：不探测本机目录、不检查上游版本，启停走 vendor 链接。
	builtin: boolean?,
}

local PACKS: { Pack } = {
	{
		id = "mattpocock",
		title = "mattpocock 技能组",
		purpose = "入口到交付的技能链；面板的技能视图与泳道都来自它",
		repo = "devcxl/mattpocock-skills-zh",
		registryKey = "mattpocock-skills@mattpocock",
		install = {
			"git clone https://github.com/devcxl/mattpocock-skills-zh",
		},
		update = {
			{ "omp", "plugin", "marketplace", "update", "mattpocock" },
			{ "omp", "plugin", "install", "--force", "mattpocock-skills@mattpocock" },
		},
	},
	{
		id = "cursor-plugins",
		title = "土豆姐技能合集",
		purpose = "从 cursor/plugins 的 pstack 与 cursor-team-kit 吸收的 18 个独立技能；技能视图单独成泳道并打「土豆姐」标签",
		repo = "cursor/plugins",
		builtin = true,
		skillNames = {
			"blast-radius",
			"verify-this",
			"correct",
			"benchmark-checklist",
			"unslop",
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
			"make-pr-easy-to-review",
		},
		install = {},
	},
	{
		id = "oil-dev-skills",
		title = "oil-dev 工程治理技能组",
		purpose = "工程化开发与目录治理：仓内探索、零行为变化重构与全仓体检（只收录 3 项；开发约定由 oil-govern 生成到 AGENTS.md 的 oil-dev 小节，个人偏好由 oil-explore 的 preferences.py 读写，缺失时按默认执行）",
		repo = "oil-oil/oil-dev-skills",
		builtin = true,
		skillNames = { "oil-explore", "oil-refactor", "oil-govern" },
		install = {},
	},
	{
		id = "oil-skill-creator",
		title = "oil-skill-creator",
		purpose = "把 Skill 当产品来创建、评审、整改与发布：补足静态检查、评估基线与商业化规划；文档写法由 matt 的 writing-for-agents 负责",
		repo = "oil-oil/oil-skill-creator",
		builtin = true,
		skillName = "oil-skill-creator",
		install = {},
	},
	{
		id = "answer-me-with-html",
		title = "answer-me-with-html",
		purpose = "把结论渲染成单页可视化；收尾报告用它出图",
		repo = "QingYunA/answer-me-with-html",
		registryKey = "answer-me-with-html@answer-me-with-html",
		install = {
			"claude plugin marketplace add QingYunA/answer-me-with-html",
			"claude plugin install answer-me-with-html@answer-me-with-html",
		},
		update = {
			{ "omp", "plugin", "marketplace", "update", "answer-me-with-html" },
			{ "omp", "plugin", "upgrade", "answer-me-with-html@answer-me-with-html" },
		},
	},
	{
		id = "find-skills",
		title = "find-skills",
		purpose = "缺能力时找并装技能的门面；它找到的能力技能一律装项目级，只有它自己装全局",
		repo = "vercel-labs/skills",
		skillName = "find-skills",
		install = {
			"npx skills add vercel-labs/skills@find-skills -g -y",
		},
	},
	{
		id = "taste-skill",
		title = "taste-skill",
		purpose = "反模板味的前端设计技能；「前端·新建设计」路线用它出整站规范与门禁",
		repo = "Leonxlnx/taste-skill",
		registryKey = "taste-skill@taste-skill",
		skillName = "design-taste-frontend",
		install = {
			"npx skills add https://github.com/Leonxlnx/taste-skill --skill \"design-taste-frontend\"",
		},
		update = {
			{ "omp", "plugin", "marketplace", "update", "taste-skill" },
			{ "omp", "plugin", "upgrade", "taste-skill@taste-skill" },
		},
	},
	{
		id = "vibehub",
		title = "vibehub",
		purpose = "术语对齐：把口语需求翻成准确术语；「前端·只解释术语」路线靠它",
		repo = "oil-oil/vibe-hub-skill",
		skillName = "vibehub",
		install = {
			"npx skills add oil-oil/vibe-hub-skill",
		},
	},
}
export type BuiltinSkillState = {
	name: string,
	baseCommit: string,
	-- enable.luau 的状态键：absent / enabled / stale / conflict / unknown
	status: string,
}
M.PACKS = PACKS

export type PackState = {
	id: string,
	title: string,
	purpose: string,
	repo: string,
	url: string,
	install: { string },
	installed: boolean,
	version: string?,
	-- omp 安装登记里的 lastUpdated/installedAt，用来比较上游最新提交
	installedAt: string?,
	-- 状态文案：未装 / 已装 / 待更新 / 已是最新 / 本地较新 / 无法比较 / 检查失败
	status: string,
	-- 上游最新版本（检查成功后才有）
	latest: string?,
	-- 上游默认分支最新提交时间
	latestCommit: string?,
	-- 上次成功检查的时刻文案；检查失败时状态里引用它
	checkedAt: string?,
	-- 上次检查是否失败；失败时保留上一次的 latest
	failed: boolean,
	-- 随插件内置的包带 true
	builtin: boolean?,
	-- 内置包每个技能的名字、baseCommit 与启停状态
	skills: { BuiltinSkillState }?,
}

--- 仓库链接：统一 HTTPS 形态，点开就是仓库主页。
function M.repoUrl(repo: string): string
	return "https://github.com/" .. repo
end

--- 由宿主探到的 {已装, 版本} 造一条展示用状态。
function M.stateOf(pack: Pack, installed: boolean, version: string?, installedAt: string?): PackState
	local status = if installed then "已装" else "未装"
	return {
		id = pack.id,
		title = pack.title,
		purpose = pack.purpose,
		repo = pack.repo,
		url = M.repoUrl(pack.repo),
		install = pack.install,
		installed = installed,
		version = version,
		installedAt = installedAt,
		status = status,
		latest = nil,
		latestCommit = nil,
		checkedAt = nil,
		failed = false,
		builtin = pack.builtin,
		skills = nil,
	}
end

--- 由内置包的技能启停状态聚合一条展示用状态。
--- 全部 unknown 表示检查尚未完成；有冲突时单列冲突数。
function M.builtinState(pack: Pack, skillStates: { BuiltinSkillState }?): PackState
	local list: { BuiltinSkillState } = {}
	local enabled, conflicts = 0, 0
	local allUnknown = true
	for _, s in ipairs(skillStates or {}) do
		table.insert(list, { name = s.name, baseCommit = s.baseCommit, status = s.status })
		if s.status == "enabled" then
			enabled += 1
		end
		if s.status == "conflict" then
			conflicts += 1
		end
		if s.status ~= "unknown" then
			allUnknown = false
		end
	end
	local total = #list
	local status: string
	if allUnknown then
		status = "随插件内置 · 启用状态检查中"
	elseif conflicts > 0 then
		status = string.format("随插件内置 · 已启用 %d/%d · %d 个冲突", enabled, total, conflicts)
	else
		status = string.format("随插件内置 · 已启用 %d/%d", enabled, total)
	end
	return {
		id = pack.id,
		title = pack.title,
		purpose = pack.purpose,
		repo = pack.repo,
		url = M.repoUrl(pack.repo),
		install = pack.install,
		installed = true,
		version = nil,
		installedAt = nil,
		status = status,
		latest = nil,
		latestCommit = nil,
		checkedAt = nil,
		failed = false,
		builtin = true,
		skills = list,
	}
end

--- 版本段：先去掉 v 前缀，再取数字段。取不到数字视为不可比较。
local function versionParts(v: string): { number }?
	local s = v:gsub("^%s*[vV]", "")
	local parts: { number } = {}
	for seg in string.gmatch(s, "%d+") do
		table.insert(parts, tonumber(seg) :: number)
	end
	if #parts == 0 then
		return nil
	end
	return parts
end

--- 本地与上游比较：older / same / newer / unknown。
function M.compareVersion(localVersion: string?, remoteVersion: string?): string
	if not localVersion or localVersion == "" or not remoteVersion or remoteVersion == "" then
		return "unknown"
	end
	local a = versionParts(localVersion)
	local b = versionParts(remoteVersion)
	if not a or not b then
		return "unknown"
	end
	local n = math.max(#a, #b)
	for i = 1, n do
		local x = a[i] or 0
		local y = b[i] or 0
		if x < y then
			return "older"
		elseif x > y then
			return "newer"
		end
	end
	return "same"
end

--- 安装时间与上游最新提交都是 ISO UTC；截到秒后字典序比较。
local function isoSeconds(s: string?): string?
	if type(s) ~= "string" then
		return nil
	end
	return s:match("^(%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d:%d%d)")
end

--- 上游提交比本机安装更新时返回 true；时间缺失或格式不对返回 nil。
function M.commitNewer(installedAt: string?, remoteAt: string?): boolean?
	local a = isoSeconds(installedAt)
	local b = isoSeconds(remoteAt)
	if not a or not b then
		return nil
	end
	return b > a
end

--- gh 的输出就是一行 tag；空输出表示没查到。
function M.tagFromOutput(text: string?): string?
	if type(text) ~= "string" then
		return nil
	end
	local tag = text:match("^%s*(.-)%s*$")
	if not tag or tag == "" then
		return nil
	end
	return (tag:gsub("^[vV]", ""))
end

--- 把一次上游检查写进包状态。失败时保留上一次的成功结果，只改状态文案。
function M.withCheck(ps: PackState, remote: string?, failed: boolean, checkedAt: string?, commitDate: string?): PackState
	local out: PackState = {
		id = ps.id,
		title = ps.title,
		purpose = ps.purpose,
		repo = ps.repo,
		url = ps.url,
		install = ps.install,
		installed = ps.installed,
		version = ps.version,
		installedAt = ps.installedAt,
		status = ps.status,
		latest = ps.latest,
		latestCommit = ps.latestCommit,
		checkedAt = ps.checkedAt,
		failed = failed,
		builtin = ps.builtin,
		skills = ps.skills,
	}
	if not ps.installed then
		-- 没装就没得比：只记下上游版本，状态保持「未装」。
		out.latest = remote or ps.latest
		return out
	end
	if failed then
		-- 失败也要保住已知的上游版本与上次成功时刻：
		-- 点刷新失败后再点工具条刷新，卡片不能凭空丢掉版本号。
		out.latest = remote or ps.latest
		out.checkedAt = ps.checkedAt or checkedAt
		out.status = if out.checkedAt
			then "检查失败 · 上次 " .. out.checkedAt
			else "检查失败"
		return out
	end
	out.latest = remote
	out.latestCommit = commitDate or ps.latestCommit
	out.checkedAt = checkedAt
	local cmp = M.compareVersion(ps.version, remote)
	if cmp == "older" or M.commitNewer(ps.installedAt, commitDate) == true then
		out.status = "待更新"
	elseif cmp == "same" then
		out.status = "已是最新"
	elseif cmp == "newer" then
		out.status = "本地较新"
	else
		out.status = "无法比较"
	end
	return out
end

--- 版本展示：缺版本时写明未知，不留空。
function M.versionLabel(version: string?): string
	if not version or version == "" then
		return "未知版本"
	end
	return version
end

--- 按 id 取包；找不到返回 nil。
function M.byId(id: string): Pack?
	for _, p in ipairs(M.PACKS) do
		if p.id == id then
			return p
		end
	end
	return nil
end

return M
