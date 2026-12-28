--!strict
-- 技能包详情浮层。

local enable = require("./enable")
local overlay = require("../common/overlay")
local packs = require("./packs")

local ui = tern.ui
type Node = any

local M = {}

export type State = {
	overlay: { kind: string, id: string? }?,
	packs: { packs.PackState },
	linkBusy: boolean?,
}

function M.view(state: State): Node
	local id = if state.overlay and state.overlay.kind == "pack" then state.overlay.id else ""
	local p = packs.byId(id)
	local cur: packs.PackState? = nil
	for _, item in ipairs(state.packs) do
		if item.id == id then
			cur = item
			break
		end
	end
	local body: { Node } = {}
	local foot: { Node } = {}
	if p then
		local builtin = p.builtin == true
		local head: { any } = { ui.badge("技能包", "info") }
		local title: { any } = { ui.span(p.title, "strong") }
		if builtin then
			table.insert(title, ui.span("  随插件内置", "muted"))
		else
			table.insert(title, ui.span("  " .. packs.versionLabel(cur and cur.version or nil), "muted"))
		end
		table.insert(head, ui.text(title))
		table.insert(body, ui.row(head))
		table.insert(body, ui.text(ui.span(p.purpose, "muted")))
		if p.skillNames then
			table.insert(body, ui.text({
				ui.span("收录：", "muted"),
				ui.span(table.concat(p.skillNames, "、"), "muted"),
			}))
		elseif p.skillName then
			table.insert(body, ui.text({
				ui.span("收录：", "muted"),
				ui.span(p.skillName, "muted"),
			}))
		end
		table.insert(body, ui.text(ui.link(packs.repoUrl(p.repo), packs.repoUrl(p.repo))))
		if not builtin then
			if cur and cur.latest then
				table.insert(body, ui.text({
					ui.span("上游最新：", "muted"),
					ui.span(cur.latest, "accent"),
				}))
			end
		end
		if cur and cur.status ~= "" then
			local conflict = builtin and string.find(cur.status, "冲突", 1, true) ~= nil
			local statusTone = if conflict then "warning" elseif (builtin or cur.installed) then "muted" else "warning"
			table.insert(body, ui.text({
				ui.span("状态：", "muted"),
				ui.span(cur.status, statusTone),
			}))
		end
		if builtin then
			local skillsList = cur and cur.skills or {}
			if #skillsList > 0 then
				table.insert(body, ui.rule(ui.span("内置技能")))
				for _, sk in ipairs(skillsList) do
					local label = enable.statusLabel(sk.status)
					local statusTone = if sk.status == "conflict" or sk.status == "unknown"
						then "warning"
						elseif sk.status == "enabled" then "success"
						elseif sk.status == "stale" then "warning"
						else "muted"
					local base12 = string.sub(sk.baseCommit or "", 1, 12)
					table.insert(body, ui.row({
						ui.text(ui.span(sk.name, "strong")),
						ui.text(ui.span("  " .. base12, "muted")),
						ui.text(ui.span("  " .. label, statusTone)),
					}))
				end
			end
		else
			table.insert(body, ui.rule(ui.span("安装指引")))
			for _, line in ipairs(p.install) do
				table.insert(body, ui.code(line, "bash"))
			end
		end

		table.insert(foot, ui.button("复制链接", {
			icon = "link",
			size = "sm",
			tone = "info",
			actions = { click = "copy-pack-repo:" .. id },
		}))
		if builtin then
			local skillsList = cur and cur.skills or {}
			local allUnknown = #skillsList > 0
			local single = p.skillName ~= nil and p.skillNames == nil
			local singleStatus: string? = nil
			for _, sk in ipairs(skillsList) do
				if sk.status ~= "unknown" then
					allUnknown = false
				end
				if single then
					singleStatus = sk.status
				end
			end
			local busy = state.linkBusy == true
			local disabledReason: any = nil
			if busy then
				disabledReason = "正在处理技能启停"
			elseif allUnknown then
				disabledReason = "状态检查失败"
			elseif single and (singleStatus == "conflict" or singleStatus == "unknown") then
				disabledReason = enable.statusLabel(singleStatus or "unknown")
			end
			local enableLabel = if single then "启用技能" else "启用本组"
			local disableLabel = if single then "停用技能" else "停用本组"
			table.insert(foot, ui.button(enableLabel, {
				icon = "check",
				size = "sm",
				tone = "accent",
				busy = busy,
				disabled = disabledReason,
				actions = { click = "enable-pack:" .. id },
			}))
			table.insert(foot, ui.button(disableLabel, {
				icon = "close",
				size = "sm",
				tone = "warning",
				busy = busy,
				disabled = disabledReason,
				actions = { click = "disable-pack:" .. id },
			}))
		else
			table.insert(foot, ui.button("复制安装", {
				icon = "copy",
				size = "sm",
				tone = "muted",
				actions = { click = "copy-pack-install:" .. id },
			}))
		end
	end
	table.insert(foot, overlay.close())
	return overlay.page("detail", "list", "技能包详情", p and p.title or id, "lg", body, foot, false)
end

return M
