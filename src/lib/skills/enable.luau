--!strict
-- 内置技能启停的纯逻辑：状态判定、路径规范化、KV 形状、动作计划、探测输出解析。
-- 不做任何 I/O；宿主半边只按这里的判定结果执行链接操作。

local M = {}

export type Status = "absent" | "enabled" | "stale" | "conflict" | "unknown"
export type PlanAction = "create" | "replace" | "remove" | "blocked" | "noop" | "takeover" | "uninstall"

export type KV = {
	enabled: { [string]: boolean },
	links: { [string]: string },
}

export type ProbeEntry = {
	kind: string,
	target: string,
}

export type StatusInput = {
	name: string,
	source: string,
	exists: boolean,
	linkTarget: string?,
	registered: string?,
	probeOk: boolean?,
}

export type PlanItem = {
	name: string,
	action: PlanAction,
}

M.KV_KEY = "wb_skills"

local LABELS: { [string]: string } = {
	absent = "未启用",
	enabled = "已启用",
	stale = "待重新启用（指向旧版本）",
	conflict = "同名路径已被占用，未覆盖",
	unknown = "状态检查失败",
}

--- 状态文案（界面统一用这一份）。
function M.statusLabel(status: string): string
	return LABELS[status] or LABELS.unknown
end

--- 状态色调（界面统一用这一份）。
function M.statusTone(status: string): string
	if status == "enabled" then
		return "success"
	elseif status == "conflict" or status == "unknown" or status == "stale" then
		return "warning"
	end
	return "muted"
end

--- 路径规范化：统一正斜杠；Windows 去掉 \\?\ 前缀并忽略大小写；去掉末尾斜杠。
function M.normalizePath(path: string, windows: boolean?): string
	local s = path or ""
	if windows then
		if s:sub(1, 8) == "\\\\?\\UNC\\" then
			s = "//" .. s:sub(9)
		elseif s:sub(1, 4) == "\\\\?\\" or s:sub(1, 4) == "//?/" then
			s = s:sub(5)
		end
	end
	s = s:gsub("\\", "/")
	if s ~= "/" then
		s = s:gsub("/+$", "")
	end
	if windows then
		s = s:lower()
	end
	return s
end

--- 绝对路径判定：POSIX 以 / 开头，Windows 盘符路径或 UNC。
function M.isAbsolutePath(path: string): boolean
	if type(path) ~= "string" or path == "" then
		return false
	end
	local s = path
	if s:sub(1, 8) == "\\\\?\\UNC\\" then
		return true
	end
	if s:sub(1, 4) == "\\\\?\\" or s:sub(1, 4) == "//?/" then
		s = s:sub(5)
	end
	s = s:gsub("\\", "/")
	return s:sub(1, 1) == "/" or string.match(s, "^[A-Za-z]:/") ~= nil
end

--- 旧托管源：必须是绝对路径，且以 /vendor/skills/<name> 结尾。
function M.isManagedSource(name: string, path: string?, windows: boolean?): boolean
	if type(name) ~= "string" or name == "" then
		return false
	end
	if type(path) ~= "string" or path == "" then
		return false
	end
	if not M.isAbsolutePath(path) then
		return false
	end
	local norm = M.normalizePath(path, windows)
	local suffix = M.normalizePath("/vendor/skills/" .. name, windows)
	return #norm >= #suffix and norm:sub(-#suffix) == suffix
end

--- 判定单个内置技能目标的状态。
--- probeOk=false → unknown；否则按链接目标与登记托管源区分 enabled/stale/conflict/absent。
function M.classify(input: StatusInput, windows: boolean?): Status
	local win = windows == true
	if input.probeOk == false then
		return "unknown"
	end
	local link = input.linkTarget
	if link ~= nil then
		local nlink = M.normalizePath(link, win)
		local nsource = M.normalizePath(input.source, win)
		if nlink == nsource then
			return "enabled"
		end
		local registered = input.registered
		if registered ~= nil and registered ~= "" and M.isManagedSource(input.name, registered, win) then
			if nlink == M.normalizePath(registered, win) then
				return "stale"
			end
		end
		return "conflict"
	end
	if not input.exists then
		return "absent"
	end
	return "conflict"
end

--- 解析批量探测输出：每行 name\tkind\ttarget，kind 只认 junction / symlink。
function M.parseProbeOutput(text: string?): { [string]: ProbeEntry }
	local out: { [string]: ProbeEntry } = {}
	if type(text) ~= "string" then
		return out
	end
	for line in string.gmatch(text, "[^\r\n]+") do
		local name, kind, target = string.match(line, "^([^\t]+)\t([^\t]+)\t(.*)$")
		if name and (kind == "junction" or kind == "symlink") then
			out[name] = { kind = kind, target = target or "" }
		end
	end
	return out
end

--- 读 KV 形状：只保留 enabled[name]=true 与字符串 links[name]；缺省/非法当作空。
function M.parseKV(raw: any): KV
	local out: KV = { enabled = {}, links = {} }
	if type(raw) ~= "table" then
		return out
	end
	if type(raw.enabled) == "table" then
		for key, value in pairs(raw.enabled) do
			if type(key) == "string" and value == true then
				out.enabled[key] = true
			end
		end
	end
	if type(raw.links) == "table" then
		for key, value in pairs(raw.links) do
			if type(key) == "string" and type(value) == "string" and value ~= "" then
				out.links[key] = value
			end
		end
	end
	return out
end

--- 合并主目录状态与其它 omp 用户技能目录占用：其它目录有副本时视为 conflict，unknown 保持。
function M.combineStatus(primary: string, altOccupied: boolean): string
	if primary == "unknown" then
		return "unknown"
	end
	if altOccupied then
		return "conflict"
	end
	return primary
end

--- 计划函数：enable 返回 create/replace/noop/blocked；disable 返回 remove/noop/blocked。
--- 默认 conflict 与 unknown 永远 blocked；allowConflict=true 时 conflict 变为 takeover/uninstall。
function M.plan(names: { string }, statuses: { [string]: string }, wantEnable: boolean, allowConflict: boolean?): { PlanItem }
	local out: { PlanItem } = {}
	local takeover = allowConflict == true
	for _, name in ipairs(names) do
		local status = statuses[name] or "unknown"
		local action: PlanAction
		if status == "unknown" then
			action = "blocked"
		elseif status == "conflict" then
			if takeover then
				action = if wantEnable then "takeover" else "uninstall"
			else
				action = "blocked"
			end
		elseif wantEnable then
			if status == "absent" then
				action = "create"
			elseif status == "stale" then
				action = "replace"
			elseif status == "enabled" then
				action = "noop"
			else
				action = "blocked"
			end
		else
			if status == "enabled" or status == "stale" then
				action = "remove"
			elseif status == "absent" then
				action = "noop"
			else
				action = "blocked"
			end
		end
		table.insert(out, { name = name, action = action })
	end
	return out
end

return M
