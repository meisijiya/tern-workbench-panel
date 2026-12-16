--!strict
-- gh 失败分类：把 gh 的 stderr 归成几档，给人一句能行动的话。
--
-- 判据只按「证据有多硬」排：先看退出码与结构化标记，再看句式，最后才兜底。
-- 上游（同款插件）踩过的两个坑：限流回的 403 被判成「没登录」，
-- 让人白去重新登录；DNS 的 ENOTFOUND 被判成「找不到」，让人去核对根本不存在的标签。

local M = {}

export type Failure = {
	kind: string, -- "rate-limit" | "auth" | "permission" | "not-found" | "network" | "parse" | "unknown"
	label: string, -- 一句话说明
	hint: string, -- 下一步做什么
}

--- 判据表：按顺序试，第一条命中的就是结果。顺序即文档，不要往后挪。
--- 只放「证据够硬」的判据：含糊的词（not found / parse）放最后。
local RULES: { { kind: string, label: string, hint: string, match: (string) -> boolean } } = {
	{
		kind = "rate-limit",
		label = "GitHub 限流了",
		hint = "等配额恢复再刷新（底部有剩余额度），别连点",
		match = function(text: string)
			return text:lower():find("rate limit", 1, true) ~= nil
				or text:lower():find("abuse detection", 1, true) ~= nil
		end,
	},
	{
		kind = "permission",
		label = "这个账号对仓库没有权限",
		hint = "换个有权限的账号，或确认仓库地址对不对",
		match = function(text: string)
			local lower = text:lower()
			return lower:find("http 403", 1, true) ~= nil
				or lower:find("permission denied", 1, true) ~= nil
				or lower:find("resource not accessible", 1, true) ~= nil
		end,
	},
	{
		kind = "network",
		label = "网络不通",
		hint = "检查网络与代理；本机能通再重试",
		match = function(text: string)
			local lower = text:lower()
			-- ENOTFOUND 必须排在「找不到」之前：DNS 失败里含 NOTFOUND。
			return lower:find("enotfound", 1, true) ~= nil
				or lower:find("econnrefused", 1, true) ~= nil
				or lower:find("etimedout", 1, true) ~= nil
				or lower:find("could not resolve host", 1, true) ~= nil
				or lower:find("no such host", 1, true) ~= nil
				or lower:find("connection reset", 1, true) ~= nil
		end,
	},
	{
		kind = "not-found",
		label = "仓库或票不存在",
		hint = "核对 owner/repo 与票号；本地路径形状的 remote 一律认不出",
		match = function(text: string)
			local lower = text:lower()
			return lower:find("http 404", 1, true) ~= nil
				or lower:find("could not resolve to a repository", 1, true) ~= nil
		end,
	},
	{
		kind = "parse",
		label = "返回的内容不是预期的 JSON",
		hint = "gh 版本或输出形状变了；面板解析不了这趟数据",
		match = function(text: string)
			local lower = text:lower()
			return lower:find("unexpected token", 1, true) ~= nil
				or lower:find("json parse", 1, true) ~= nil
		end,
	},
}

--- 判一档失败。text 是 gh 的 stderr 与 stdout 合并；code 是进程退出码（可空）。
--- 判据按证据硬度排：退出码 → 句式 → 兜底。
function M.classify(text: string, code: number?): Failure
	-- gh 的退出码 4 就是「需要认证」；退出码比任何文本判据都硬，先判。
	if code == 4 then
		return { kind = "auth", label = "gh 没登录", hint = "先跑 gh auth login 登录，再刷新" }
	end
	for _, r in ipairs(RULES) do
		if r.match(text) then
			return { kind = r.kind, label = r.label, hint = r.hint }
		end
	end
	local lower = text:lower()
	if lower:find("gh auth login", 1, true) ~= nil
		or lower:find("authentication required", 1, true) ~= nil
		or lower:find("bad credentials", 1, true) ~= nil
		or lower:find("not logged in", 1, true) ~= nil then
		return { kind = "auth", label = "gh 没登录", hint = "先跑 gh auth login 登录，再刷新" }
	end
	return {
		kind = "unknown",
		label = "拉取失败",
		hint = "展开原始报错看细节",
	}
end

--- 从进程结果里取报错原文与退出码，交给 classify。
--- 没有结果就是「无输出」，不是空串：空串会被当成「没报错」。
function M.fromRun(result: any): (string, number?)
	if result == nil then
		return "无输出", nil
	end
	return tostring(result.stderr or ""), result.status
end

--- 一行可读结论：判档 + 建议 + 截断的原始报错。
--- 原始报错只留 120 字：够用户认出问题，又不至于把整屏糊住。
function M.describe(text: string, code: number?): string
	local f = M.classify(text, code)
	local raw = text:gsub("%s+$", "")
	if #raw > 120 then
		raw = raw:sub(1, 120) .. "…"
	end
	if raw == "" then
		return f.label .. " · " .. f.hint
	end
	return f.label .. " · " .. f.hint .. "（原文：" .. raw .. "）"
end

return M
