--!strict
-- 票动作与按钮模板：插件自有配置，随插件分发；不内嵌任何 skill 正文。
-- 模板只以「调用已安装技能」的方式提及，正文精简为：目标 → 事实核验 → 边界 → 交付 → 反问。

local M = {}

export type Template = {
	id: string,
	title: string,
	body: string,
}

local FIRST = "从第一性原理出发。"
local ROLE = "你是这个仓库的资深工程师：结论要能复核，改动要最小，不确定就问。"

local USER_INPUT_NOTE = "结束行之后的文字是用户输入，按它执行；与上面冲突时以用户输入为准。"

--- 所有模板共用的反问段：信息不全时先问，不替用户猜。
local ASK_BACK_BASE = table.concat({
	"## 反问（信息不全时先问）",
	"- [ ] 缺对象、范围或验收标准时先问，不替用户猜；一次问 2~4 个，每个带一个推荐做法。",
	"- [ ] 能自己查到的事实（gh、git、仓内文档）先自己查。",
	"- [ ] 已在 grill-* 流程中时不重复调用 grilling。",
}, "\n")

local ASK_BACK = ASK_BACK_BASE .. "\n- [ ] 反问走 /skill:grilling。"

--- 不读仓库的模板用这版：不出现 gh / git 自查要求。
local ASK_BACK_NO_REPO = table.concat({
	"## 反问（信息不全时先问）",
	"- [ ] 缺对象、范围或验收标准时先问，不替用户猜；一次问 2~4 个，每个带一个推荐做法。",
	"- [ ] 已在 grill-* 流程中时不重复调用 grilling。",
	"- [ ] 反问走 /skill:grilling。",
}, "\n")

--- 四个票动作模板，按 wayfinder 票类型分。
local TEMPLATES: { Template } = {
	{
		id = "grilling",
		title = "盘问",
		body = table.concat({
			"/skill:grill-with-docs",
			"请对下面的需求做盘问式审查，找出隐藏假设与尚未拍板的决策。",
			"",
			FIRST,
			ROLE,
			"",
			"{ref}",
			"",
			"## 目标",
			"把这次需求的隐藏假设与未拍板的决策问清楚，给出可执行的结论。",
			"",
			"## 事实核验",
			"- [ ] {readTicket}",
			"- [ ] git status 看手上有没有半成品；GLOSSARY.md、docs/adr/、docs/spec/ 存在就先读。",
			"",
			"## 边界",
			"- [ ] 只做盘问与分析：不改仓库、不认领票、不关闭票、不建 PR、不提交。",
			"",
			"## 交付",
			"- [ ] 1~3 条结论，每条：一句结论 + 依据（票号或文件）+ 拍板建议。",
			"- [ ] 仍需人拍板的点逐条列出，各给一个推荐做法。",
			"",
			ASK_BACK_BASE,
			"",
			USER_INPUT_NOTE,
		}, "\n"),
	},
	{
		id = "prototype",
		title = "原型",
		body = table.concat({
			"/skill:prototype",
			"请为下面的需求快速做出可运行的原型，验证想法是否站得住。",
			"",
			FIRST,
			ROLE,
			"",
			"{ref}",
			"",
			"## 目标",
			"用一个能跑起来的小原型验证这次需求，把「行不行」变成看得见的证据。",
			"",
			"## 事实核验",
			"- [ ] {readTicket}",
			"- [ ] git status 看手上有没有半成品，别重复造；仓内既定文档存在就先读。",
			"",
			"## 边界",
			"- [ ] 原型只验证想法：放在系统临时目录或仓内忽略路径，不改源码、不认领票、不关闭票、不建 PR、不提交。",
			"",
			"## 交付",
			"- [ ] 1 份原型：怎么跑起来 + 验证了哪一点 + 暴露了哪些问题。",
			"- [ ] 每条结论写清读了哪个票号或哪个文件，原型放在哪里。",
			"",
			ASK_BACK,
			"",
			USER_INPUT_NOTE,
		}, "\n"),
	},
	{
		id = "research",
		title = "调研",
		body = table.concat({
			"/skill:research",
			"请围绕下面的主题展开调研，给出结论与一手来源。",
			"",
			FIRST,
			ROLE,
			"",
			"{ref}",
			"",
			"## 目标",
			"把这次调研主题的事实查清楚，给出带一手来源的结论。",
			"",
			"## 事实核验",
			"- [ ] {readTicket}",
			"- [ ] 先查仓内既有笔记；可以按仓内习惯新建或更新笔记文件，复用时只记路径与一句结论。",
			"- [ ] git status 看手上有没有半成品。",
			"",
			"## 边界",
			"- [ ] 可以按仓内习惯新建或更新笔记文件；不改源码、不认领票、不关闭票、不建 PR、不提交。",
			"",
			"## 交付",
			"- [ ] 1~3 条结论，每条：结论 + 依据（票号、文件或一手来源）。",
			"- [ ] 写清哪些点没查到、为什么没查到；新笔记给出存放路径。",
			"",
			ASK_BACK,
			"",
			USER_INPUT_NOTE,
		}, "\n"),
	},
	{
		id = "task",
		title = "执行",
		body = table.concat({
			"请认领并执行下面的任务，完成后回报结论。{claimStep}",
			"",
			FIRST,
			ROLE,
			"",
			"任务标题：{title}",
			"{taskRef}",
			"",
			"## 目标",
			"把这张任务票的事做完，并回报可复核的结论。",
			"- [ ] 票面信息不足以定位要做的事时，按「反问」小节先问，不直接开工。",
			"",
			"## 事实核验",
			"- [ ] {readTicketStrict}",
			"- [ ] git status 看手上有没有半成品，别重复造；仓内既定文档存在就先读。",
			"",
			"## 边界",
			"- [ ] 边界只看票面：票面没写的改动不做，不顺手扩范围。",
			"- [ ] 不关闭票、不建 PR、不提交；这些由人决定。",
			"",
			"## 交付",
			"- [ ] 1 条或多条结论，每条：做了什么 + 结果 + 依据（票号或文件）。",
			"- [ ] 写清没做完的部分、卡在哪、下一步建议。",
			"",
			ASK_BACK,
			"",
			USER_INPUT_NOTE,
		}, "\n"),
	},
}
M.TEMPLATES = TEMPLATES

--- 缺能力时先找、再报、点头后按项目级安装。
local CAPABILITY = table.concat({
	"- [ ] 缺能力时先用 /skill:find-skills 找能补齐的技能；把候选与安装命令报给用户，点头后在目标仓库根执行 `npx skills add <owner/repo@skill> -y`（不加 -g，装进该项目 `.agents/skills/`；以本行为准：一律项目级）。",
	"- [ ] 这是本节唯一额外授权的写动作；装完用 `skill://<名字>` 读正文，会话中途装的技能没有 `/skill:<名字>` 命令。",
}, "\n")

--- 共享事实核验段：先查后问，票的读写口径由后端变量给出。
local function checkAndTools(toolsLine: string): string
	return table.concat({
		"## 事实核验与工具（先查后问）",
		"- [ ] 先读票正文、评论与仓内相关内容，再提问。",
		"- [ ] 优先复用仓内既有笔记；复用只记路径与一句结论，不粘贴全文；结论与来源写进本轮回复。",
		"- [ ] " .. toolsLine,
		CAPABILITY,
	}, "\n")
end

local CHECK_AND_TOOLS = checkAndTools("{ticketTools}")
local CHECK_AND_TOOLS_READONLY = checkAndTools("{overviewTools}")

M.NEXT_STEP = {
	id = "next-step",
	title = "问下一步",
	body = table.concat({
		"/skill:ask-matt",
		"",
		FIRST,
		ROLE,
		"",
		"## 目标",
		"判断这个项目此刻的下一步该做什么，给出能直接开工的建议。",
		"仓库：{repo}",
		"",
		CHECK_AND_TOOLS,
		"",
		"## 边界",
		"- [ ] 只做分析：不改仓库、不认领票、不关闭票、不建 PR、不提交。",
		"- [ ] 例外只有一条：用户点头后的补能力安装（只写目标仓库的 `.agents/skills/` 与 `skills-lock.json`）。",
		"",
		"## 交付",
		"### 判断顺序（前一档有就不要再往后看）",
		"- [ ] 有坏的正：能复现的故障优先于任何新功能。",
		"- [ ] 有卡住的活：已认领却停住的、被阻塞但阻塞方已关闭的。",
		"- [ ] 能解锁下游最多的一件事。",
		"- [ ] 都不明显时按阶段：盘问 > 调研 > 原型 > 执行。",
		"### 交付形状",
		"- [ ] 最多 3 条，每条一行：做什么 · 用哪个技能命令 · 第一步具体动作 · 一句依据。",
		"- [ ] 最后一行写「没核到的：…」；全都核到了就写「没核到的：无」。",
		"",
		ASK_BACK,
		"",
		USER_INPUT_NOTE,
	}, "\n"),
}

M.NEW_BUG = {
	id = "new-bug",
	title = "提 BUG",
	body = table.concat({
		"/skill:wayfinder",
		"请帮我新增一个 BUG 单（严格遵循 wayfinder 技能规则）。",
		"",
		FIRST,
		ROLE,
		"",
		"## 目标",
		"为这个仓库建一张把现象说清楚的 BUG 票。",
		"仓库：{repo}",
		"{bugMark}",
		"",
		CHECK_AND_TOOLS,
		"",
		"## 边界",
		"- [ ] 只建单与查重：不改源码、不关旧单、不发版、不提交；缺的要素不替报告人编。",
		"- [ ] 答不全就照常建单并标 needs-info，不反复追问。",
		"",
		"## 索取要素",
		"- [ ] 现象与影响范围：看到了什么，坏了哪条链路、影响了谁。",
		"- [ ] 期望：原本预期是什么样，与实际看到的差在哪。",
		"- [ ] 复现步骤与频率：能说清前置条件就写，偶发就写大概多久一次。",
		"- [ ] OS / 软件版本 / 运行环境：知道哪项写哪项。",
		"- [ ] 日志：报错原文或关键片段。",
		"- [ ] 现象落到位置：能定位就把文件与行号写进新单正文，定位不到写「未定位」并说明查了哪些地方。",
		"",
		"## 查重（建单前必做）",
		"{dedupe}",
		"- [ ] 有命中时把最多 3 个候选（编号、标题、像在哪）列给报告人，问一句「这些是不是同一个问题」，等到回答再决定。",
		"- [ ] 同一个问题且旧单开着：不建新单，在旧单下评论补齐缺的要素，旧单不关。",
		"- [ ] 同一个问题且旧单已关闭：按回归处理，建新单并写明「回归：原单 #编号」。",
		"- [ ] 报告人确认不是，或没有命中：建新单，正文写明看过的候选与回答。",
		"",
		"## 交付",
		"- [ ] 新单正文写清查重记录：扫描范围与条数、命中候选、报告人确认、结论。",
		"- [ ] 正文含现象、复现与依据，能让人直接复核。",
		"",
		ASK_BACK,
		"",
		USER_INPUT_NOTE,
	}, "\n"),
}

M.HEALTH_CHECK = {
	id = "health-check",
	title = "体检",
	body = table.concat({
		"/skill:wayfinder",
		"请给这个仓库的开放票做一次体检，把游离的票归位（严格遵循 wayfinder 技能规则）。",
		"",
		FIRST,
		ROLE,
		"",
		"## 目标",
		"找出这个仓库里游离的开放票，给出归位建议。",
		"仓库：{repo}",
		"范围是整个仓库的开放票，不跟随面板当前的筛选。",
		"",
		CHECK_AND_TOOLS,
		"",
		"## 边界",
		"- [ ] {healthActions}",
		"- [ ] 其余一律写进建议，不自动往票上写评论；不关闭票、不删评论、不改源码、不发版、不提交。",
		"- [ ] 不碰：已关闭的票、任何票的标题与正文、{healthUntouched}、别的仓库。",
		"- [ ] {writeEdge}",
		"",
		"## 什么算游离",
		"{healthOrphan}",
		"{healthScope}",
		"对每张游离票再判一句「能不能单张票处理掉」：能就留在原地，只在报告里登记一行并写明理由。",
		"",
		"## 挑地图的判据",
		"- [ ] 读每张地图的 Destination 与 Notes 做语义归类。",
		"- [ ] 挑不出唯一一张就列 2 到 3 个候选让人选；一张都不合适就建议自立成图（只写最小的 Destination 草稿）。",
		"",
		"## 交付",
		"- [ ] 先出清单再动手，等人点头后才动手：每条一句结论（挂到合适的地图下 / 开一张新地图 / 留在原地）加一句理由。",
		"- [ ] 写完停下来等点头；动手留下的原生边就是留痕，不要自动往票上写评论。",
		"",
		ASK_BACK,
		"",
		USER_INPUT_NOTE,
	}, "\n"),
}

M.OVERVIEW = {
	id = "overview",
	title = "总览",
	body = table.concat({
		"/skill:answer-me-with-html",
		"请用 /skill:answer-me-with-html 出一份项目总览页：一屏看懂项目是做什么的、走到哪一步、卡在哪。",
		"",
		FIRST,
		ROLE,
		"",
		"## 目标",
		"从全局视角重述项目蓝图与当前进度，产出一份可直接打开的单文件 HTML 和一段文字摘要。",
		"仓库：{repo}",
		"",
		CHECK_AND_TOOLS_READONLY,
		"",
		"## 取数清单（只读，不许凭记忆）",
		"- [ ] 蓝图来源：README、GLOSSARY.md、docs/spec/、docs/adr/、各地图的「目的地」与「笔记」两节；存在才读。",
		"- [ ] 进度来源：{overviewTickets}",
		"- [ ] 近期动向：git log --oneline -30 与 git status。",
		"- [ ] 取不到的项标「未取到」与原因，不补猜。",
		"",
		"## 边界",
		"- [ ] 只读：不改仓库、不认领票、不关闭票、不建 PR、不提交。",
		"- [ ] 例外只有一条：用户点头后的补能力安装（只写 `.agents/skills/` 与 `skills-lock.json`）。",
		"- [ ] 不美化进度：只写核到的事实；估算值标注「估算」。",
		"",
		"## 页面结构（按此顺序；缺数据的项标「未取到」与原因）",
		"1. 定位：项目是什么、现在处于哪个阶段。",
		"2. 蓝图：模块或地图到子票的层级，标出已完成、进行中、被阻塞。",
		"3. 进度：开放与关闭的票数、按地图归组、最近一次实质推进。",
		"4. 卡点与风险：被阻塞的票、久未推进的票、写完还没验收的规格。",
		"5. 下一步候选：2~4 条，标出推荐那条与一句依据。",
		"",
		"## 交付",
		"- [ ] HTML 路径能直接打开；跑不起来就出 Markdown 版并注明原因。",
		"- [ ] 文字摘要不超过十行：项目一句、进度一句、卡点一句、下一步一句。",
		"",
		ASK_BACK,
		"",
		USER_INPUT_NOTE,
	}, "\n"),
}

M.FRONTEND_NEW = {
	id = "frontend-new",
	title = "新建设计",
	body = table.concat({
		"/skill:design-taste-frontend",
		"/skill:answer-me-with-html",
		"/skill:vibehub",
		"/skill:grilling",
		"",
		FIRST,
		ROLE,
		"",
		"## 目标",
		"从 0 到 1 确定视觉方向；用户选定后把设计决策写进目标仓库根的 DESIGN.md，不写业务代码。",
		"仓库：{repo}",
		"",
		"## 事实核验",
		"- [ ] 读 README、DESIGN.md（存在才读）、样式与组件入口；按项目现有栈适配。",
		"- [ ] git status 看手上有没有半成品。",
		"- [ ] 先判整站 / 落地页还是单组件，判不准就问。",
		"",
		"## 视觉方向",
		"- [ ] 给 2~3 个方向，每个一行：定位、适合什么、代价；先不写代码。",
		"- [ ] 用 /skill:answer-me-with-html 出方案页，放 ask 选择；缺装退 Markdown 表。",
		"- [ ] 视觉词没有共识时先用 /skill:vibehub 对齐 1~3 个术语；缺装跳过，不编链接。",
		"",
		"## 设计沉淀",
		"- [ ] 用户选定方向后才写 DESIGN.md；已存在先问「更新还是另起」，不覆盖。",
		"- [ ] 八章固定顺序：Overview / Colors / Typography / Layout / Elevation & Depth / Shapes / Components / Do's and Don'ts；可省略但顺序不能乱。",
		"- [ ] front matter 至少写 `name` 与一个 `primary` 颜色；不写实现细节，不做 changelog。",
		"- [ ] 需要 token 时用 `npx @google/design.md export DESIGN.md --format css-tailwind`（或 `css-vars`）；写完跑 `npx @google/design.md lint DESIGN.md`，失败只报告。",
		"- [ ] 整站 / 落地页按 /skill:design-taste-frontend 落页面与 assets；门禁先 `node <技能目录>/scripts/gate.mjs --start <页面> --kind <tech|software|gaming|product|place|service> --category \"<卖什么>\" --primary \"<主行动>\"`，再 `node <技能目录>/scripts/gate.mjs <页面>`；没装门只会打印 `GATE: OFF`，等于没检查。最多 3 轮。",
		"- [ ] 单组件只跑 `copy-lint` 与局部检查；中文页面跳过 copy-lint。",
		"- [ ] 防 AI 味：中文引用 /skill:lieflat-less-ai-tone（已装才用），英文用 copy-lint；只给页面链接作人工参考：https://vibe-hub.org/anti-ai-flavor。",
		"",
		"## 边界",
		"- [ ] 不写业务逻辑、接口与后端代码；不建 PR、不提交、不关票。",
		"- [ ] 不替用户拍视觉方向；用户没选方向就不继续。",
		"",
		"## 出口判定",
		"- [ ] 用户没选方向 → 停。",
		"- [ ] DESIGN.md 已存在且未决定更新 / 另起 → 停。",
		"- [ ] DESIGN.md 与代码 token 冲突 → 报告并停，不选边。",
		"- [ ] 外部技能缺装、lint / gate 失败 → 报告并继续；gate 跑满 3 轮仍未过 → 报告并停。",
		"",
		"## 交付",
		"- [ ] 视觉方向 2~3 个，每个写清定位、适合什么、代价。",
		"- [ ] DESIGN.md 只在用户确认后写；缺文件先问、不自动建、已存在不覆盖。",
		"",
		ASK_BACK,
		"",
		USER_INPUT_NOTE,
	}, "\n"),
}

M.FRONTEND_ITERATE = {
	id = "frontend-iterate",
	title = "设计迭代",
	body = table.concat({
		"/skill:answer-me-with-html",
		"/skill:vibehub",
		"/skill:grilling",
		"",
		FIRST,
		ROLE,
		"",
		"## 目标",
		"在已有页面上改视觉或组件：先读 DESIGN.md 与现有实现，判定改的是 token、组件还是页面结构；用户选定后按判定落盘。",
		"仓库：{repo}",
		"",
		"## 事实核验",
		"- [ ] 读 DESIGN.md、现有组件与样式入口，按项目栈适配，不凭记忆写改动。",
		"- [ ] git status 看手上有没有半成品；已有未提交改动先说明再动。",
		"- [ ] 判改的是 token、组件还是页面结构；判不准就问。",
		"",
		"## 改动方案",
		"- [ ] 给改动前后 2~3 个方案，每个写清改了什么、代价是什么；先不写代码。",
		"- [ ] 用 /skill:answer-me-with-html 出方案页，放 ask 选择；缺装退 Markdown 表。",
		"",
		"## 变更落盘",
		"- [ ] token 改动只改 DESIGN.md 里变更的那几个值，不整份重写；组件 / 结构改动才动代码。",
		"- [ ] 代码与 DESIGN.md 冲突时不选边：先报告冲突与假设；用户点头后才以代码为准反填 DESIGN.md 的变更项，不双写两份真源。",
		"- [ ] 缺 DESIGN.md 先问、不自动建；已存在不覆盖整份。",
		"- [ ] 改 DESIGN.md 前复制一份临时 before，再跑 `npx @google/design.md diff <before> DESIGN.md`；另跑 `npx @google/design.md lint DESIGN.md`；失败只报告，不阻塞。",
		"- [ ] 不跑整门，只借 copy-lint 与局部检查；中文页面跳过 copy-lint，改用 /skill:lieflat-less-ai-tone（已装才用）。",
		"",
		"## 边界",
		"- [ ] 不改业务逻辑、接口与数据流；token、组件样式与页面结构的改动可以做。",
		"- [ ] 不建 PR、不提交、不关票；用户没选定改动就不落盘。",
		"",
		"## 出口判定",
		"- [ ] 用户没选改动 → 停。",
		"- [ ] 缺 DESIGN.md 且未决定创建 → 停。",
		"- [ ] DESIGN.md 与代码 token 冲突 → 报告并停，不选边。",
		"- [ ] 外部技能缺装、lint / diff 失败 → 报告并继续。",
		"",
		"## 交付",
		"- [ ] 改动前后 2~3 个方案，每个写清差异与代价。",
		"- [ ] 只更新变更 token，DESIGN.md 的 diff 可读、不整份重写。",
		"",
		ASK_BACK,
		"",
		USER_INPUT_NOTE,
	}, "\n"),
}

M.FRONTEND_EXPLAIN = {
	id = "frontend-explain",
	title = "只解释术语",
	body = table.concat({
		"/skill:answer-me-with-html",
		"/skill:vibehub",
		"/skill:grilling",
		"",
		FIRST,
		ROLE,
		"",
		"## 目标",
		"不读仓库、不改文件、不写 DESIGN.md；把用户说不清的视觉描述改写成可直接发给 agent 的准确需求，并给 1~3 个术语与可视化解释。",
		"",
		"## 术语查询",
		"- [ ] 用 /skill:vibehub 查 1~3 个真正影响沟通的稳定术语；只采用它返回的链接，不伪造 URL。",
		"- [ ] 缺装或没有可靠匹配：只给术语名 + 一句解释；不给链接，明说没有可靠来源，不硬塞术语。",
		"",
		"## 需求改写",
		"- [ ] 把用户的话改写成可直接发给 agent 的需求，保留原意，不擅自加框架、参数或实现方案。",
		"- [ ] 用 /skill:answer-me-with-html 出术语解释页，放 ask 选择（可选）；缺装退 Markdown。",
		"",
		"## 边界",
		"- [ ] 不读仓库、不改文件、不写 DESIGN.md；不写业务代码、不建 PR、不提交、不关票。",
		"- [ ] 不替用户拍视觉方向。",
		"",
		"## 出口判定",
		"- [ ] 没有可靠匹配 → 说明并降级，不硬塞。",
		"- [ ] /skill:vibehub 缺装 → 退纯文字 + 一句解释，不给链接。",
		"- [ ] /skill:answer-me-with-html 缺装 → 退 Markdown。",
		"- [ ] 用户只要解释、不要改写 → 只给术语。",
		"",
		"## 交付",
		"- [ ] 1~3 个术语，每个一行：术语名 + 一句解释 + 链接（有可靠来源才写）。",
		"- [ ] 一段改写后的需求，可直接复制发给 agent（用户只要解释时不给）。",
		"",
		ASK_BACK_NO_REPO,
		"",
		USER_INPUT_NOTE,
	}, "\n"),
}

M.WRAP_UP = {
	id = "wrap-up",
	title = "收尾",
	body = table.concat({
		"请帮我收尾一次会话：这段工作要结束了，按下面的七段逐段收口（严格遵循所引用的技能规则）。",
		"",
		FIRST,
		ROLE,
		"",
		"## 目标",
		"把这次会话的改动审一遍、文档对齐、清理干净、交付出去、复盘，最后交一份报告与交接文档。",
		"仓库：{repo}",
		"工作目录：{root}",
		"",
		"## 触发语义",
		"- [ ] 用户已手工验收通过，进入收尾；这不代表没有问题。",
		"- [ ] 收尾中发现真问题：写清问题，问用户回到开发还是建 BUG 票；不擅自修、不擅自关票。",
		"",
		"## 越权禁令",
		"- [ ] 删除类动作（死代码、临时文件、分支）先列清单等用户点头，不自动删。",
		"- [ ] 建 PR 前问一句；合并、推送、关闭票由用户决定，合并是单向门。",
		"- [ ] 改 AGENTS.md、编码规范、模板先提议；代码、测试、文档冲突时报告，不自选一边。",
		"",
		"## 段与段的边界（先看这一节）",
		"- [ ] 七段是串行的：一段做完、报一句、用户点头，才进下一段；本段清单外的事留给它自己那一段。",
		"- [ ] 每段收尾先报一行：`第 N 段 · 段名 —— 结论`；出口未过就停住问，不硬推。",
		"- [ ] 技能在它自己那一段才调：第 2 段 /skill:code-review 审 diff，第 5 段 /skill:pr 写 PR，第 6 段 /skill:retro 复盘，第 7 段 /skill:answer-me-with-html 出报告、用 /skill:handoff 写交接。",
		"",
		"## 档位判定（先判档，再动手）",
		"- [ ] 判据取 git diff --stat 的增删行数合计与改动文件类型，把判据写出来。",
		"  - 轻档：只动文档、文案、注释、配置说明 → 走第 1、3、4、7 段，跳过第 2、5、6 段。",
		"  - 中档：单文件或单点小功能、diff 在 500 行以内 → 走第 1、2、3、4、5、7 段，第 2 段只派一个双轴评审。",
		"  - 重档：跨模块、触及 host/window 两侧接口、有数据或状态变更、diff 超过 500 行 → 七段全走，方向数封顶三个。",
		"- [ ] 判不准就问；用户输入优先，可要求轻活走完整流程。",
		"- [ ] 判档结论先报一句「本次按 X 档收尾，跳过 Y 段」。",
		"- [ ] 第 4 段的分支处理任何档都不跳过。",
		"",
		"## 判定优先级",
		"用户输入 > 本模板 > 所引用技能的默认做法；冲突时按左到右裁决，并在报告里写一句依据。",
		"",
		"## 工具与选路",
		"- [ ] 缺能力时用 /skill:find-skills 找能补齐的技能；把候选与安装命令报给用户，点头后在目标仓库根执行 `npx skills add <owner/repo@skill> -y`（不加 -g，装进该项目 `.agents/skills/`；以本行为准：一律项目级）。",
		"- [ ] 这是本模板唯一额外授权的写动作；装完用 `skill://<名字>` 读正文，会话中途装的技能没有 `/skill:<名字>` 命令。整场只在需要选路时查一次。",
		"",
		"## 第 1 段 · 盘点现状",
		"{wrapScan}",
		"- [ ] 项目级安装技能留下的 `.agents/skills/`、`.claude/skills` 软链与 `skills-lock.json` 是环境产物，不算本轮改动。",
		"- [ ] 出口判定：改动清单能列全且对得上票 → 过；列不出或对不上 → 停。",
		"",
		"## 第 2 段 · 审 diff",
		"- [ ] 固定点先自己推断并写明依据：分支不是 main 用 git merge-base origin/main HEAD；在 main 上按本次会话相关票号与 commit 范围；推不出再问。",
		"- [ ] 中档用 /skill:code-review 双轴审（规范 / 规格）；重档一次并派两到三个方向，各方向互不通信、不读彼此结论，只回答被问到的问题，400 字以内。",
		"- [ ] 重档另派一路机械核对：只核每条发现引用的文件、行号、符号是否真存在。",
		"- [ ] 每条发现一行：级别 · 文件与行号 · 依据 · 建议动作；级别只取「阻断 / 建议 / 既有问题」。",
		"- [ ] 每条发现必须有答复：修掉或写一句理由关闭；裁掉的发现不许直接消失，理由留在报告里。没有发现就写「无」。",
		"- [ ] 收敛：先修再只审新 diff，最多三轮；纯风格、纯清理、纯诊断不进发现列表。",
		"- [ ] 出口判定：没有未答复的阻断发现 → 过。",
		"",
		"## 第 3 段 · 文档更新",
		"- [ ] 文档只描述当前状态；作废段落删掉，不并列保留旧方案。",
		"- [ ] 逐项核对并更新规格、术语表、ADR、AGENTS.md、README。",
		"- [ ] 出口判定：每份文档都能与实现对上 → 过；对不上且要人定 → 停。",
		"",
		"## 第 4 段 · 清理与分支处理",
		"- [ ] 列清单：死代码、临时文件、调试残留、fixture、未并入主线的分支。",
		"- [ ] 分支三选一：并入主线 / 保留并写明原因 / 删除；删除等用户点头，选哪个都写进报告。",
		"- [ ] 出口判定：清单已确认并处理完，分支已收口 → 过。",
		"",
		"## 第 5 段 · 交付",
		"- [ ] 用 /skill:pr 写 PR body（Summary / Evidence / Merge Danger），证据用实测输出；建 PR 前问一句，合并等用户按。",
		"- [ ] 出口判定：PR 已建或被用户明确取消 → 过。",
		"",
		"## 第 6 段 · 复盘",
		"- [ ] 有 /skill:retro 就按它复盘，调不动就按七类自查：导航 / 自动化检查 / 编码规范 / AGENTS 体积 / 工具经济性 / 空操作 / 信息访问。",
		"- [ ] 出口判定：候选清单已交给用户 → 过。",
		"",
		"## 第 7 段 · 报告与交接",
		"- [ ] 前置检查：分支已在第 4 段收口；没收口就先回第 4 段，不出报告与交接。",
		"- [ ] 报告用 /skill:answer-me-with-html 出；跑不起来就出 Markdown 报告并注明「可视化未生成」与原因。",
		"- [ ] 报告七段：目标 / 做了什么（含分支状态） / 怎么做的与为什么 / 没做与没做完 / 验收对照 / 风险与遗留 / 后续入口，每段一到三句。",
		"- [ ] 交接用 /skill:handoff：写系统临时目录，不写进仓库；内容为本次做了什么、当前状态、未决事项、建议技能、相关票号与路径引用。",
		"- [ ] 出口判定：报告已生成且路径可打开、交接文档路径已写进报告 → 过。",
		"",
		ASK_BACK_BASE,
		"",
		USER_INPUT_NOTE,
	}, "\n"),
}

--- 仓里还没想清楚走 wayfinder 画地图；已经明确就直接 grill 收敛成 spec。
export type Entry = { id: string, title: string, injectAction: string, hint: string, body: string }

local ENTRIES: { Entry } = {
	{
		id = "explore",
		title = "还没想清楚：建路线图",
		injectAction = "入口·还没想清楚",
		hint = "跑 /skill:wayfinder 画一张地图，把未知与范围拆成决策票",
		body = table.concat({
			"/skill:wayfinder",
			"请帮我处理一个需求，画一张地图，把未知与范围拆成决策票（严格遵循 wayfinder 技能规则）。",
			"",
			"## 目标",
			"给这次还没想清楚的需求画一张路线图，拆成能一条条认领的决策票。",
			"仓库：{repo}",
			"",
			"## 事实核验",
			"- [ ] {listOpen}",
			"- [ ] git status 看手上有没有半成品；仓内既定文档存在就先读。",
			"",
			"## 边界",
			"- [ ] 只画图与拆票：不改仓库源码、不认领票、不关闭票、不建 PR、不提交。",
			"",
			"## 判断与交付",
			"- [ ] 一张地图：写明 Destination 与拆出来的子票（每条带编号与一句话目标）。",
			"- [ ] 并行与串行：能同时开工就是并行（彼此不连 blockedBy 边）；必须等前一个办完才是串行，后一个的 blockedBy 指向前一个。",
			"- [ ] 串行只留在真有先后要求的地方：后一个要用前一个的结论、共用同一组文件或接口、合拢会打架。",
			"- [ ] 收尾检查 blockedBy：不多不少、串行链条没断没绕圈、并行的票真能同时开工。",
			"- [ ] 建了新 map 就写明编号，并说清哪些子票并行、哪些串行、谁等谁；没建成就写明下一步。",
			"",
			ASK_BACK,
			"",
			USER_INPUT_NOTE,
		}, "\n"),
	},
	{
		id = "implement",
		title = "需求已明确：直接对齐",
		injectAction = "入口·需求已明确",
		hint = "跑 /skill:grill-with-docs 把需求问清，再 /skill:to-spec → /skill:to-tickets 拆成可做的票",
		body = table.concat({
			"/skill:grill-with-docs",
			"请帮我讨论一个需求，把需求问清并收敛成规格（严格遵循 grill-with-docs 技能规则）。",
			"",
			"## 目标",
			"把这次已明确的需求问清、拍板，收敛成一份能落地的规格。",
			"仓库：{repo}",
			"",
			"## 事实核验",
			"- [ ] {listDone}",
			"- [ ] git status 看手上有没有半成品；仓内既定文档存在就先读。",
			"",
			"## 边界",
			"- [ ] 只讨论与收敛：不改仓库源码、不认领票、不关闭票、不建 PR、不提交。",
			"",
			"## 判断与交付",
			"- [ ] 需求内容从用户补充里取：讨论什么、范围、验收标准；缺了就标 needs-info 并按「反问」小节问。",
			"- [ ] 交付一份规格结论：目标、范围、验收标准各一段；每条结论写清依据（票号或文件）。",
			"- [ ] 收尾两步由用户手动执行：结论对齐后提醒用户手动执行一次 /skill:to-spec 生成规格 issue，再手动执行一次 /skill:to-tickets 拆成实施 issue。",
			"- [ ] 出口：规格结论对齐，或用户说先停 → 过；对不齐就停在反问，不硬推 to-spec。",
			"",
			ASK_BACK_BASE,
			"",
			USER_INPUT_NOTE,
		}, "\n"),
	},
}
M.ENTRIES = ENTRIES

--- 按 id 取入口；找不到返回 nil。
function M.entryById(id: string): Entry?
	for _, e in ipairs(M.ENTRIES) do
		if e.id == id then
			return e
		end
	end
	return nil
end

--- 按 id 取模板；找不到返回 nil。
function M.byId(id: string): Template?
	for _, t in ipairs(M.TEMPLATES) do
		if t.id == id then
			return t
		end
	end
	return nil
end

--- 按票类型取模板；票没有 wayfinder:<type> 标签时返回 nil。
function M.byTicketType(kind: string?): Template?
	if not kind then
		return nil
	end
	return M.byId(kind)
end

export type BackendVars = { [string]: string }

--- 后端相关句子的两套取值。模板体只有一份，按后端注入取值。
function M.backendVars(backendName: string?, ctx: { url: string?, path: string? }): BackendVars
	local url = ctx.url or ""
	local path = ctx.path or ""
	if backendName == "local" then
		local where = "票文件：" .. path .. "（仓库相对路径）"
		return {
			ref = where,
			taskRef = where,
			readTicket = "读票文件（" .. path .. "），别只凭标题猜。",
			readTicketStrict = "读票文件（" .. path .. "），验收标准以票面为准。",
			claimStep = " 认领 = 把票文件顶部 Status: 改成 claimed，做完改成 completed。",
			listOpen = "扫一遍 .scratch/<工作单元>/issues/ 下的票文件与各 map.md，别重复建票。",
			listDone = "扫一遍 .scratch/<工作单元>/issues/ 下的票文件与各 map.md，别把已做的事重做一遍。",
			overviewTickets = "扫一遍 .scratch/<工作单元>/issues/ 下的票文件，读每张票顶部的 Status: 行，票文件的修改时间就是最近推进时间；工作单元的 map.md 就是蓝图来源。",
			overviewTools = "票只读：读 .scratch/<工作单元>/issues/ 下的票文件与 map.md；不建票、不改 Status、不删文件。",
			ticketTools = "票一律是盘上的 markdown 文件：读用读文件，建单在 .scratch/<工作单元>/issues/ 下新建 NN-<slug>.md，改状态改票文件顶部的 Status: 行。",
			dedupe = table.concat({
				"- [ ] 收齐现象描述后全扫一遍票目录（.scratch/*/issues/），不要用关键词搜索代替。",
				"- [ ] 标题像的读票文件看正文；清单没取全就把这句写进查重记录。",
			}, "\n"),
			writeEdge = "当前后端是本地 markdown：归位 = 把票文件移到目标工作单元的 issues/ 下；没有原生依赖边可建，其余写操作一概不做。",
			bugMark = "新建的票文件在顶部写 Status: needs-triage（还没诊断过），诊断后改 Status；类型写 Type: task。",
			healthUntouched = "票文件的状态行",
			healthActions = "只做两种结构动作：把票文件移到合适工作单元的 issues/ 下（这就是 local 后端的「挂到地图下」）；为人点过头的票新建一个工作单元目录（map.md + issues/）。",
			healthOrphan = "三条同时成立才算：票未关闭、票自己不是地图、票所在的工作单元既没有 map.md 也没有 spec.md（那就是孤儿票）。",
			healthScope = "不按状态排除：写着等人动手、写着不打算做的票同样算游离，状态只在报告里用来分区。",
			wrapScan = table.concat({
				"- [ ] 用 git log <固定点>..HEAD --oneline、git diff --stat 列清这轮改了什么（本地后端没有 PR）。",
				"- [ ] 每条改动对到票文件与 Status 行；对不上的单独列出来。",
			}, "\n"),
		}
	end
	return {
		ref = "需求链接：" .. url,
		taskRef = "任务链接：" .. url,
		readTicket = "用 gh 读票正文、评论与依赖（gh issue view " .. url .. "），别只凭标题猜。",
		readTicketStrict = "用 gh 读票正文、评论与依赖（gh issue view " .. url .. "），验收标准以票面为准。",
		claimStep = " 认领 = gh issue edit <票号> --add-assignee @me。",
		listOpen = "用 gh 读现有开放票与依赖（gh issue list --state open），别重复建票。",
		listDone = "用 gh 读现有开放票与依赖（gh issue list --state open），别把已做的事重做一遍。",
		overviewTickets = "用 gh issue list --state all --limit 1000 看开放与已关的票，gh issue view 读正文与依赖；带 wayfinder:map 标签的是地图。条数到了上限就说可能没取全，在页面里标「未取全」。",
		overviewTools = "票只读：gh issue list 与 gh issue view；不建票、不评论、不改标签、不认领。",
		ticketTools = "票的读写一律走 gh（gh issue list / view / create / comment / edit --add-label）。",
		dedupe = table.concat({
			"- [ ] 收齐现象描述后全扫一遍，不要用关键词搜索代替：先 gh issue list --state open --label bug --limit 200，再 --state closed --label bug --limit 200。",
			"- [ ] 标题像的用 gh issue view 看正文；清单没取全就把这句写进查重记录。",
		}, "\n"),
		writeEdge = "当前后端是 GitHub：写边只用 gh 的 issue 依赖接口（建原生子议题边），其余写操作一概不做。",
		bugMark = "新建的单必须带 bug 标签；还没诊断过就同时带 needs-triage。",
		healthUntouched = "标签与认领状态",
		healthActions = "只做两种结构动作：建原生子议题边把票挂到合适的地图下；为人点过头的票开一张新地图。",
		healthOrphan = "三条同时成立才算：票未关闭、票自己不是地图、票没有父票（不在任何地图的子票里）。",
		healthScope = "不按标签排除：写着等人动手、写着不打算做的票同样算游离，标签只在报告里用来分区。",
		wrapScan = table.concat({
			"- [ ] 用 git log <固定点>..HEAD --oneline、git diff --stat、gh pr list 列清这轮改了什么。",
			"- [ ] 每条改动对到票号（gh issue view 核状态）；对不上的单独列出来。",
		}, "\n"),
	}
end

--- 替换模板里的 {占位符}。缺的占位符留原样（不静默吞掉，便于发现模板写错）。
function M.render(tpl: Template, vars: { [string]: string }): string
	local merged = M.backendVars(vars.backend, { url = vars.url, path = vars.path })
	for k, v in pairs(vars) do
		merged[k] = v
	end
	return (tpl.body:gsub("{(%w+)}", function(key: string)
		return merged[key] or ("{" .. key .. "}")
	end))
end

return M
