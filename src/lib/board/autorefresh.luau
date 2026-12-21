--!strict
-- 任务板自动刷新的间隔选项与计时判定，纯逻辑不访问 tern。

export type Option = {
	sec: number,
	label: string,
}

export type WaitArgs = {
	focused: boolean,
	onBoard: boolean,
	intervalSec: number,
	now: number?,
	lastLoadAt: number?,
	loading: boolean,
	cooldownUntil: number?,
	cooldownRepo: string?,
	repo: string?,
}

export type AutoRefresh = {
	DEFAULT_SEC: number,
	OPTIONS: { Option },
	normalize: (any) -> number,
	parse: (any) -> number?,
	label: (number) -> string,
	waitSec: (WaitArgs) -> number?,
}

local DEFAULT_SEC = 300
local OPTIONS: { Option } = {
	{ sec = 0, label = "关闭" },
	{ sec = 60, label = "1 分钟" },
	{ sec = 300, label = "5 分钟" },
	{ sec = 600, label = "10 分钟" },
	{ sec = 900, label = "15 分钟" },
	{ sec = 1800, label = "30 分钟" },
	{ sec = 3600, label = "60 分钟" },
}

local function parse(value: any): number?
	local sec: number? = nil
	if type(value) == "number" then
		sec = value
	elseif type(value) == "string" then
		sec = tonumber(value)
	end
	if sec == nil then
		return nil
	end
	for _, item in ipairs(OPTIONS) do
		if item.sec == sec then
			return item.sec
		end
	end
	return nil
end

local function normalize(value: any): number
	local sec = parse(value)
	if sec == nil then
		return DEFAULT_SEC
	end
	return sec
end

local function label(sec: number): string
	local normalized = normalize(sec)
	for _, item in ipairs(OPTIONS) do
		if item.sec == normalized then
			return item.label
		end
	end
	return tostring(normalized)
end

local function waitSec(args: WaitArgs): number?
	if not args.focused or not args.onBoard then
		return nil
	end
	local interval = normalize(args.intervalSec)
	if interval == 0 then
		return nil
	end
	local now = args.now
	if now == nil then
		return nil
	end
	if args.loading then
		return 1
	end
	if args.cooldownUntil ~= nil
		and now < args.cooldownUntil
		and (args.cooldownRepo == nil or args.cooldownRepo == args.repo) then
		return math.max(1, math.min(interval, args.cooldownUntil - now + 1))
	end
	if args.lastLoadAt == nil then
		return 0
	end
	local elapsed = now - args.lastLoadAt
	if elapsed >= interval then
		return 0
	end
	return interval - elapsed
end

local M: AutoRefresh = {
	DEFAULT_SEC = DEFAULT_SEC,
	OPTIONS = OPTIONS,
	normalize = normalize,
	parse = parse,
	label = label,
	waitSec = waitSec,
}

return M
