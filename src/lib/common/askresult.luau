--!strict
-- cx.agents:try_ask 的受理状态归类。

export type Outcome = {
	ok: boolean,
	queued: boolean,
	detail: string?,
}

local M = {}

function M.classify(ok: boolean, result: any): Outcome
	if not ok then
		return { ok = false, queued = false, detail = tostring(result) }
	end
	local status = if type(result) == "table" then result.status else nil
	if status == "accepted" then
		return { ok = true, queued = false }
	end
	if status == "queued" then
		return { ok = true, queued = true }
	end
	if status == "busy" then
		return { ok = false, queued = false, detail = "agent 正忙，未接收正文。" }
	end
	if status == "exited" then
		return { ok = false, queued = false, detail = "agent 已退出。" }
	end
	return { ok = false, queued = false, detail = "agent 拒绝接收" }
end

return M
