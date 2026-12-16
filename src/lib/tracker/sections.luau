--!strict
-- 正文分节解析：地图的「目的地 / 已有决策 / 尚未明确 / 范围外」与票的「验收标准 / 答案 / 评论」。
--
-- 两个后端共用这一份口径（GitHub issue 正文与本地 markdown 票文件都走它）。
--
-- 别名表是唯一真源：加一种写法只改这张表。标题比对不区分大小写（英文别名大小写混用常见）。

local util = require("../common/util")

local M = {}

--- 地图四段的标题别名。笔记（Notes）不取：面板不显示它。
M.MAP_ALIASES = {
	destination = { "目的地", "Destination" },
	decisions = { "已有决策", "Decisions-so-far", "Decisions so far" },
	fog = { "尚未明确", "Fog", "Not yet specified" },
	outOfScope = { "范围外", "Out-of-scope", "Out of scope" },
}

--- 票的验收标准段标题别名。
M.ACCEPTANCE_ALIASES = { "验收标准", "Acceptance criteria", "Acceptance Criteria" }

--- 本地票的答案段标题别名。
--- 技能包的约定：解决一张票时在 `## Answer` 标题下追加答案（issue-tracker-local.md 的「Wayfinding 操作」）。
--- 这段是「结论」，值得从票文件全文里单独拎出来：它回答的是「这张票定了什么」。
M.ANSWER_ALIASES = { "Answer", "答案" }

--- 评论段标题别名。
M.COMMENTS_ALIASES = { "Comments", "评论" }

--- 已知结构段标题：这些标题是「结构」，别的标题只是正文里的一句话。
--- 一段到下一个已知结构段为止 —— 评论正文里写 `## 结论` 是内容，不是段尾。
M.STRUCTURAL_TITLES = {
	"comments", "评论", "answer", "答案", "question", "问题",
	"acceptance criteria", "验收标准", "what to build", "blocked by", "status", "type",
	"进度", "progress", "维护者原话", "目的",
	"目的地", "destination", "笔记", "notes", "交接", "handoff", "下一步",
	"已有决策", "decisions-so-far", "decisions so far",
	"尚未明确", "fog", "not yet specified",
	"范围外", "out-of-scope", "out of scope",
}

--- 一条验收项：勾上了没有 + 原文。
export type CheckItem = {
	done: boolean,
	text: string,
}

--- 代码围栏的行：围栏里的 `## 标题` 是示例文本，不是结构标题。
local function fenceFlags(lines: { string }): { boolean }
	local flags: { boolean } = {}
	local open = false
	for i, line in ipairs(lines) do
		if string.match(line, "^%s*```") then
			open = not open
			flags[i] = true
		else
			flags[i] = open
		end
	end
	return flags
end

--- 取标题文字与层级：`## 标题`（二级）与 `### 标题`（三级）。
--- 三级标题也算标题：段落边界要看它（二级标题之外的内容不该混进本段）。
--- 返回 nil 表示不是标题。
local function headingOf(line: string): { level: number, title: string }?
	local hashes, rest = string.match(line, "^[ \t]*(#+)[ \t]*(.-)[ \t]*$")
	if not hashes or not rest then
		return nil
	end
	local level = #hashes
	if level < 2 or level > 3 then
		return nil
	end
	if rest == "" then
		return nil
	end
	return { level = level, title = rest }
end

--- 只要二级标题的文字。不是二级标题就返回 nil。
--- 已知结构段只认二级：三级标题是评论块头，不能拿它分段。
local function titleOf(line: string): string?
	local h = headingOf(line)
	if h == nil or h.level ~= 2 then
		return nil
	end
	return h.title
end

--- 这个标题是不是已知结构段。
function M.isStructuralTitle(title: string): boolean
	local tl = title:lower()
	for _, known in ipairs(M.STRUCTURAL_TITLES) do
		if tl == known then
			return true
		end
	end
	return false
end

--- 找一节的位置：标题行号与结束行号（不含结束行）。
--- endMode = "any"：到下一个标题为止（二级三级都算段尾）。
--- endMode = "structural"：到下一个已知结构段标题为止（只认二级标题）。
local function rangeOf(
	body: string,
	aliases: { string },
	endMode: string
): (number?, number?)
	local lines = util.splitLines(body)
	local fences = fenceFlags(lines)
	local startIdx: number? = nil
	for i, line in ipairs(lines) do
		if not fences[i] then
			local t = titleOf(line)
			if t then
				local tl = t:lower()
				for _, alias in ipairs(aliases) do
					if tl == alias:lower() then
						startIdx = i
						break
					end
				end
			end
		end
		if startIdx then
			break
		end
	end
	if not startIdx then
		return nil, nil
	end
	local j = (startIdx :: number) + 1
	while j <= #lines do
		local l = lines[j]
		local h = if fences[j] then nil else headingOf(l)
		if h then
			if endMode == "structural" then
				-- 结构段只认二级：评论块头（### 名字）是内容，不是段尾。
				if h.level == 2 and M.isStructuralTitle(h.title) then
					return startIdx, j
				end
			else
				return startIdx, j
			end
		end
		j += 1
	end
	return startIdx, #lines + 1
end

--- 取一节正文：从 `## 标题` 行到下一个标题为止。
--- 找不到返回 nil（缺这节就是缺，不编空串）。
function M.section(body: string, aliases: { string }): string?
	return M.sectionWith(body, aliases, "any")
end

--- 取一节正文，到下一个**已知结构段**为止。
--- 评论区用这个口径：评论正文里的 `## 结论` 是内容，不能当成段尾把后面的评论截掉。
function M.sectionUntilStructural(body: string, aliases: { string }): string?
	return M.sectionWith(body, aliases, "structural")
end

function M.sectionWith(body: string, aliases: { string }, endMode: string): string?
	local startIdx, endIdx = rangeOf(body, aliases, endMode)
	if not startIdx or not endIdx then
		return nil
	end
	local lines = util.splitLines(body)
	local collected: { string } = {}
	for j = startIdx + 1, endIdx - 1 do
		table.insert(collected, lines[j])
	end
	return util.trim(table.concat(collected, "\n"))
end

--- 地图四段。双后端共用：GitHub 地图与本地 map.md 的判据一致。
function M.mapSections(body: string): {
	destination: string?,
	decisions: string?,
	fog: string?,
	outOfScope: string?,
}
	return {
		destination = M.section(body, M.MAP_ALIASES.destination),
		decisions = M.section(body, M.MAP_ALIASES.decisions),
		fog = M.section(body, M.MAP_ALIASES.fog),
		outOfScope = M.section(body, M.MAP_ALIASES.outOfScope),
	}
end

--- 标题是不是验收段标题。
function M.isAcceptanceHeading(heading: string): boolean
	local hl = heading:lower()
	for _, alias in ipairs(M.ACCEPTANCE_ALIASES) do
		if hl == alias:lower() then
			return true
		end
	end
	return false
end

--- 票的验收清单：`- [ ] 项` / `- [x] 项` 这样的复选框行。
--- 口径取自技能包的 to-tickets 模板：本地票把验收项写在正文里（无标题），
--- GitHub issue 把它们放在 `## Acceptance criteria` 段里。
--- 所以：有验收段就只取那一段，没有验收段才退回全文的复选框行（本地票是后者）。
--- 评论段里的勾选框不算验收项：那是别人的讨论内容。
--- 返回 nil = 这张票没写验收项（不是「验收项为零」）。
function M.checklist(body: string): { CheckItem }?
	local lines = util.splitLines(body)
	local fences = fenceFlags(lines)
	local commentsStart, commentsEnd = rangeOf(body, M.COMMENTS_ALIASES, "structural")
	local inAcceptance = false
	local scoped: { CheckItem } = {}
	local any: { CheckItem } = {}
	local sawAcceptanceSection = false
	for i, line in ipairs(lines) do
		if not fences[i] then
			local t = titleOf(line)
			if t then
				inAcceptance = M.isAcceptanceHeading(t)
				if inAcceptance then
					sawAcceptanceSection = true
				end
			end
		end
		local mark, text = string.match(line, "^%s*%-%s+%[(.)%]%s*(.*)$")
		if mark and text and not fences[i] then
			-- 评论段里的勾选框是别人的讨论内容，不算验收项。
			local inComments = commentsStart ~= nil
				and commentsEnd ~= nil
				and i > commentsStart
				and i < commentsEnd
			if not inComments then
				local item: CheckItem = { done = mark == "x", text = util.trim(text) }
				table.insert(any, item)
				if inAcceptance then
					table.insert(scoped, item)
				end
			end
		end
	end
	if sawAcceptanceSection then
		if #scoped == 0 then
			return nil
		end
		return scoped
	end
	if #any == 0 then
		return nil
	end
	return any
end

--- 连续空行压成一行：拿掉整段后留下的空行没有意义。
local function collapseBlank(lines: { string }): string
	local out: { string } = {}
	local blank = false
	for _, line in ipairs(lines) do
		if line:match("^%s*$") then
			if not blank then
				table.insert(out, line)
			end
			blank = true
		else
			table.insert(out, line)
			blank = false
		end
	end
	return util.trim(table.concat(out, "\n"))
end

--- 从 fromIdx（标题行）往后看：本段是否只由清单行与空行组成。
local function sectionIsAllChecklist(lines: { string }, fromIdx: number): boolean
	local sawContent = false
	for j = fromIdx + 1, #lines do
		local l = lines[j]
		if headingOf(l) then
			break
		end
		if string.match(l, "^%s*%-%s+%[.%]%s") then
			sawContent = true
		elseif l:match("%S") then
			return false
		end
	end
	return sawContent
end

--- 从正文里剔除验收清单行，返回剩余正文。
--- 清单单独成节展示时，描述里不留同一行字。
--- 「## Acceptance criteria」这类标题，只有当它下面全是清单行时才一起去掉；
--- 段里还有别的说明时标题要留，否则正文会丢掉上下文。
function M.withoutChecklist(body: string): string
	local lines = util.splitLines(body)
	local kept: { string } = {}
	for i, line in ipairs(lines) do
		local t = titleOf(line)
		if t and M.isAcceptanceHeading(t) and sectionIsAllChecklist(lines, i) then
			-- 整段都是清单：标题与清单一起丢。
			local j = i + 1
			while j <= #lines do
				local l = lines[j]
				if headingOf(l) then
					break
				end
				j += 1
			end
			i = j - 1
			continue
		end
		if not string.match(line, "^%s*%-%s+%[.%]%s") then
			table.insert(kept, line)
		end
	end
	return collapseBlank(kept)
end

--- 从正文里剔除某节（标题 + 该节内容），返回剩余正文。
--- endMode = "any"：段尾是下一个标题（答案段用：后面写 `## 交接` 也得收尾）。
--- endMode = "structural"：段尾只认已知结构段（评论段用：正文里恰好写着一行
--- `## Answer` 不该把评论段提前截断）。
function M.withoutSection(body: string, aliases: { string }, endMode: string?): string
	local startIdx, endIdx = rangeOf(body, aliases, endMode or "any")
	if not startIdx or not endIdx then
		return body
	end
	local lines = util.splitLines(body)
	local kept: { string } = {}
	for i, line in ipairs(lines) do
		if i < startIdx or i >= endIdx then
			table.insert(kept, line)
		end
	end
	return collapseBlank(kept)
end

--- 票的答案段（`## Answer`）。没有这节返回 nil。
function M.answer(body: string): string?
	return M.section(body, M.ANSWER_ALIASES)
end

return M
