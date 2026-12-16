--!strict
-- 评论读取与归一：GitHub 走 REST 数组，本地票文件走 `## Comments` 段。
--
-- 两条口径一致：拿不到就是「未知」，不是「没有评论」。
-- 上游在这上面踩过坑（#1783）：详情还没回来就写「评论 (0)」，
-- 把「没拿到」说成「没有」。所以这里返回 nil 表示未知，调用方要分开显示。
--
-- 本地段落的判据照上游 comment-format.ts：
-- - 段尾只认**已知结构段**标题，评论正文里写 `## 结论` 是内容，不是段尾；
-- - 真实评论头是 `### 名字 — ISO 时间`；出现真实头之后，后续的 `###` 一律算正文；
-- - 整段没有真实头时退回宽松切法（任意 `###` 都当一条），保住手写旧票；
-- - 段里只有自由文本、没有块头时，整段算一条评论（作者未知），不许丢掉。

local sections = require("./sections")
local util = require("../common/util")

local M = {}

export type Comment = {
	author: string,
	-- ISO8601；取不到就是 nil，不编时间。写成 `string | nil` 而不是 `string?`：
	-- 后者在 Luau 的表类型里表示「可省略的 string 字段」，显式赋 nil 会被判错。
	createdAt: string | nil,
	body: string,
}

--- 造一条评论。走函数而不是表字面量：字段类型在函数签名里定死，
--- 免得每个分支各写一遍字面量再被类型检查挑出细微差异。
local function newComment(author: string, createdAt: string?, body: string): Comment
	return { author = author, createdAt = createdAt, body = body }
end

--- 真实评论头：`### <名字> — <ISO 时间>`。
--- 分隔符认三种：em dash（U+2014）、en dash（U+2013）、连字符。
--- 不用字符集写：`[—–-]` 里的范围会被当成字符区间，em dash 匹配不上。
local DASH_EM = "\226\128\148"
local DASH_EN = "\226\128\147"

local function strongHeaderOf(line: string): { author: string, at: string }?
	local author, rest = string.match(line, "^###%s+(.-)%s+(.*)$")
	if not author or author == "" or not rest or rest == "" then
		return nil
	end
	-- 分隔符取整段空白分隔的第一段：ASCII 连字符是一个字节，破折号是三个字节，
	-- 不能按字节截断比较（截 1 字节对破折号永远不等，截 3 字节对连字符永远不等）。
	local marker = string.match(rest, "^%S+")
	if not marker or (marker ~= "-" and marker ~= DASH_EM and marker ~= DASH_EN) then
		return nil
	end
	local at = string.match(rest, "^%S+%s+(%d%d%d%d%-%d%d%-%d%d[Tt][^%s]*)%s*$")
	if not at then
		return nil
	end
	return { author = util.trim(author), at = at }
end

--- 旧手写评论头（没有 ISO 时间）：宽松切法用。
local function weakHeaderOf(line: string): string?
	local text = string.match(line, "^###%s+(.-)%s*$")
	if not text then
		return nil
	end
	return util.trim(text)
end

--- 本地票文件的 `## Comments` 段。
--- 没有这一段返回 nil（未知）；有但为空返回空表（真的没有评论）。
function M.fromMarkdown(body: string): { Comment }?
	local sec = sections.sectionUntilStructural(body, sections.COMMENTS_ALIASES)
	if sec == nil then
		return nil
	end
	local lines = util.splitLines(sec)
	-- 先看这一段里有没有真实头：有就只按真实头切，没有才退回宽松切法。
	local hasStrong = false
	for _, l in ipairs(lines) do
		if strongHeaderOf(l) then
			hasStrong = true
			break
		end
	end
	local out: { Comment } = {}
	local cur: Comment? = nil
	local sawHeader = false
	for _, l in ipairs(lines) do
		local strong = strongHeaderOf(l)
		local weak = if hasStrong then nil else weakHeaderOf(l)
		if strong then
			cur = newComment(strong.author, strong.at, "")
			table.insert(out, cur)
			sawHeader = true
		elseif weak then
			cur = newComment(weak, nil, "")
			table.insert(out, cur)
			sawHeader = true
		elseif cur then
			-- 拼正文走局部变量：直接改 cur.body 会让类型检查把它窄成非空串，
			-- 后面再赋值就与「可能为空」的声明冲突。
			-- 分隔符单独算，不对 body 做 `..=`：那会把 body 窄成非空串。
			local text = cur.body
			local sep = if text == "" then "" else "\n"
			cur.body = text .. sep .. l
		else
			-- 块头之前的自由文本：留成一条评论（作者未知），不丢掉。
			cur = newComment("未知", nil, l)
			table.insert(out, cur)
		end
	end
	-- 一条头都没有、但段里有字：整段算一条评论。
	if not sawHeader then
		local text = util.trim(sec)
		if text == "" then
			return {}
		end
		return { newComment("未知", nil, text) }
	end
	for _, c in ipairs(out) do
		c.body = util.trim(c.body)
	end
	return out
end

--- 渲染用的一行摘要：作者 · 时间 · 首行正文。
function M.summary(c: Comment): string
	local parts: { string } = { c.author }
	if c.createdAt then
		table.insert(parts, c.createdAt)
	end
	local first = util.splitLines(c.body)[1] or ""
	if first ~= "" then
		table.insert(parts, first)
	end
	return table.concat(parts, " · ")
end

return M
