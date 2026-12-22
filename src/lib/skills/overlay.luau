--!strict
-- 技能详情浮层。

local commands = require("../tracker/commands")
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
}

function M.view(state: State): Node
	local name = if state.overlay and state.overlay.kind == "skill" then state.overlay.name else state.skillSel
	local body: { Node } = {}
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
			end
			if s.description and s.description ~= "" then
				table.insert(body, ui.text(ui.span(s.description, "muted")))
			end
			table.insert(body, ui.rule(ui.span("注入命令")))
			table.insert(body, ui.code(commands.buildSkillCommand(s), "bash"))
			local doc = state.skillBody or skills.readDoc(s)
			if doc and doc ~= "" then
				table.insert(body, ui.rule(ui.span("技能正文")))
				table.insert(body, ui.md(doc, { cwd = dirOf(s.path) }))
			end
		end
	end
	return overlay.page("detail", "sparkle", "技能详情", name or "", "lg", body, {
		ui.button("注入技能", {
			icon = "send",
			size = "sm",
			variant = "primary",
			tone = "accent",
			actions = { click = "inject-skill" },
		}),
		ui.button("复制命令", {
			icon = "copy",
			size = "sm",
			tone = "muted",
			actions = { click = "copy-skill" },
		}),
		overlay.close(),
	}, false)
end

return M
