--!strict
-- 技能详情浮层。

local commands = require("../tracker/commands")
local enable = require("./enable")
local extra = require("./extra")
local overlay = require("../common/overlay")
local skills = require("./skills")

local ui = tern.ui
type Node = any

local M = {}

local function dirOf(path: string): string?
	local dir = string.match(path, "^(.*)[/\\][^/\\]+$")
	if dir == nil or dir == "" then
		return nil
	end
	return dir
end

export type State = {
	overlay: { kind: string, name: string? }?,
	skillSel: string?,
	skills: { skills.Skill },
	skillBody: string?,
	skillStatus: { [string]: string },
	linkBusy: boolean,
}

local function builtinReason(status: string, name: string): string?
	if status == "conflict" then
		return "同名路径已被占用：~/.omp/agent/skills、~/.agents/skills 或 ~/.claude/skills 中已存在 " .. name .. " 的副本或指向他处的链接。可「卸载并启用」接管，或「卸载已安装」删除副本。"
	elseif status == "unknown" then
		return "状态检查失败，暂时无法确认同名路径状态。"
	elseif status == "stale" then
		return "当前链接指向旧版本 vendor 目录，可重新启用或停用。"
	end
	return nil
end

function M.view(state: State): Node
	local name = if state.overlay and state.overlay.kind == "skill" then state.overlay.name else state.skillSel
	local body: { Node } = {}
	local foot: { Node } = {}
	if name then
		local s = nil
		for _, cur in ipairs(state.skills) do
			if cur.name == name then
				s = cur
				break
			end
		end
		if s then
			local head: { Node } = { ui.badge("技能", "accent") }
			local title: { any } = { ui.span(s.name, "strong") }
			if not s.origin then
				table.insert(title, ui.span("  " .. (s.category or ""), "muted"))
			end
			table.insert(head, ui.text(title))
			if s.origin then
				local summary = extra.summaryFor(s.name)
				if summary then
					table.insert(body, ui.text(ui.span(summary, "strong")))
				end
				if not s.builtin then
					table.insert(body, ui.text(ui.span("来源：" .. s.origin, "muted")))
				end
			end
			if s.description and s.description ~= "" then
				table.insert(body, ui.text(ui.span(s.description, "muted")))
			end
			local status: string? = nil
			if s.builtin then
				status = state.skillStatus[s.name] or "unknown"
				local groupLabel = if s.origin then s.origin else extra.labelFor(s.group or "")
				table.insert(body, ui.text({
					ui.span("随插件内置", "muted"),
					ui.span("  ·  分组：" .. groupLabel, "muted"),
				}))
				table.insert(body, ui.text(ui.span("baseCommit：" .. (s.baseCommit or "未知"), "muted")))
				table.insert(body, ui.text({
					ui.span("状态：", "muted"),
					ui.span(enable.statusLabel(status), enable.statusTone(status)),
				}))
				local reason = builtinReason(status, s.name)
				if reason then
					table.insert(body, ui.text(ui.span(reason, "warning")))
				end
			end
			table.insert(body, ui.rule(ui.span("注入命令")))
			table.insert(body, ui.code(commands.buildSkillCommand(s), "bash"))
			local doc = state.skillBody or skills.readDoc(s)
			if doc and doc ~= "" then
				table.insert(body, ui.rule(ui.span("技能正文")))
				table.insert(body, ui.md(doc, { cwd = dirOf(s.path) }))
			end

			local busy = state.linkBusy == true
			local injectDisabled: any = nil
			if s.builtin and status ~= "enabled" then
				injectDisabled = "先启用技能"
			end
			table.insert(foot, ui.button("注入技能", {
				icon = "send",
				size = "sm",
				variant = "primary",
				tone = "accent",
				disabled = injectDisabled,
				actions = { click = "inject-skill" },
			}))
			table.insert(foot, ui.button("复制命令", {
				icon = "copy",
				size = "sm",
				tone = "muted",
				actions = { click = "copy-skill" },
			}))
			if s.builtin then
				local busyDisabled: any = if busy then "正在处理技能启停" else nil
				if status == "absent" then
					table.insert(foot, ui.button("启用技能", {
						icon = "check",
						size = "sm",
						variant = "primary",
						tone = "accent",
						busy = busy,
						disabled = busyDisabled,
						actions = { click = "enable-skill:" .. s.name },
					}))
				elseif status == "enabled" then
					table.insert(foot, ui.button("停用技能", {
						icon = "close",
						size = "sm",
						tone = "warning",
						busy = busy,
						disabled = busyDisabled,
						actions = { click = "disable-skill:" .. s.name },
					}))
				elseif status == "stale" then
					table.insert(foot, ui.button("重新启用", {
						icon = "refresh",
						size = "sm",
						variant = "primary",
						tone = "accent",
						busy = busy,
						disabled = busyDisabled,
						actions = { click = "enable-skill:" .. s.name },
					}))
					table.insert(foot, ui.button("停用", {
						icon = "close",
						size = "sm",
						tone = "warning",
						busy = busy,
						disabled = busyDisabled,
						actions = { click = "disable-skill:" .. s.name },
					}))
				elseif status == "conflict" then
					table.insert(foot, ui.button("卸载并启用", {
						icon = "refresh",
						size = "sm",
						variant = "primary",
						tone = "warning",
						busy = busy,
						disabled = busyDisabled,
						actions = { click = "takeover-skill:" .. s.name },
					}))
					table.insert(foot, ui.button("卸载已安装", {
						icon = "close",
						size = "sm",
						tone = "warning",
						busy = busy,
						disabled = busyDisabled,
						actions = { click = "uninstall-skill:" .. s.name },
					}))
				end
			end
		end
	end
	table.insert(foot, overlay.close())
	return overlay.page("detail", "sparkle", "技能详情", name or "", "lg", body, foot, false)
end

return M
