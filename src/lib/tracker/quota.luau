--!strict
-- GitHub 配额读数：`gh api rate_limit` 的回包解析与档位折算。
--
-- 只读一次，不花配额（rate_limit 端点本身不计入）。
-- 读数取服务端给的 remaining 原值；读不到就是「未知」，不编 0 —— 0 会被当成「真的一滴都没有」。

local M = {}

export type Bucket = {
	remaining: number,
	limit: number,
}

export type Quota = {
	core: Bucket?,
	graphql: Bucket?,
}

--- 解析 `gh api rate_limit` 的回包。字段形状不对就返回 nil（不知道）。
function M.parse(json: any): Quota?
	if type(json) ~= "table" then
		return nil
	end
	local resources = json.resources
	if type(resources) ~= "table" then
		return nil
	end
	local function bucket(name: string): Bucket?
		local b = resources[name]
		if type(b) ~= "table" then
			return nil
		end
		local remaining = b.remaining
		local limit = b.limit
		if type(remaining) ~= "number" or type(limit) ~= "number" then
			return nil
		end
		return { remaining = remaining, limit = limit }
	end
	return { core = bucket("core"), graphql = bucket("graphql") }
end

--- 档位：充足 / 紧张 / 快没了 / 未知。
--- 阈值按剩余占比分：≤5% 快没了，<20% 紧张，其余充足。
--- 上游用的是另一套档位名（按已用占比），这里按「还剩多少」讲，两边不通用。
local function tier(b: Bucket?): string
	if not b or b.limit <= 0 then
		return "未知"
	end
	local ratio = b.remaining / b.limit
	if ratio <= 0.05 then
		return "快没了"
	end
	if ratio < 0.2 then
		return "紧张"
	end
	return "充足"
end

--- 一行可读结论：core 与 graphql 各自的余量与档位。
--- 读不到返回「未知」（不写「配额未知」：调用方已经带「配额」前缀）。
function M.describe(q: Quota?): string
	if not q then
		return "未知"
	end
	local parts: { string } = {}
	if q.core then
		table.insert(parts, string.format("REST %d/%d（%s）", q.core.remaining, q.core.limit, tier(q.core)))
	end
	if q.graphql then
		table.insert(parts, string.format("GraphQL %d/%d（%s）", q.graphql.remaining, q.graphql.limit, tier(q.graphql)))
	end
	if #parts == 0 then
		return "未知"
	end
	return table.concat(parts, " · ")
end

return M
