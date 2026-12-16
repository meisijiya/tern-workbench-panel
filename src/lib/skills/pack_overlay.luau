--!strict
-- 技能包详情浮层。

local overlay = require("../common/overlay")
local packs = require("./packs")

local ui = tern.ui
type Node = any

local M = {}

export type State = {
	overlay: { kind: string, id: string? }?,
	packs: { packs.PackState },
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
	if p then
		table.insert(body, ui.row({
			ui.badge("技能包", "info"),
			ui.text({
				ui.span(p.title, "strong"),
				ui.span("  " .. packs.versionLabel(cur and cur.version or nil), "muted"),
			}),
		}))
		table.insert(body, ui.text(ui.span(p.purpose, "muted")))
		if p.skillNames then
			table.insert(body, ui.text({
				ui.span("收录：", "muted"),
				ui.span(table.concat(p.skillNames, "、"), "muted"),
			}))
		end
		table.insert(body, ui.text(ui.link(packs.repoUrl(p.repo), packs.repoUrl(p.repo))))
		if cur and cur.latest then
			table.insert(body, ui.text({
				ui.span("上游最新：", "muted"),
				ui.span(cur.latest, "accent"),
			}))
		end
		if cur and cur.status ~= "" then
			table.insert(body, ui.text({
				ui.span("状态：", "muted"),
				ui.span(cur.status, if cur.installed then "muted" else "warning"),
			}))
		end
		table.insert(body, ui.rule(ui.span("安装指引")))
		for _, line in ipairs(p.install) do
			table.insert(body, ui.code(line, "bash"))
		end
	end
	return overlay.page("detail", "list", "技能包详情", p and p.title or id, "lg", body, {
		ui.button("复制链接", {
			icon = "link",
			size = "sm",
			tone = "info",
			actions = { click = "copy-pack-repo:" .. id },
		}),
		ui.button("复制安装", {
			icon = "copy",
			size = "sm",
			tone = "muted",
			actions = { click = "copy-pack-install:" .. id },
		}),
		overlay.close(),
	}, false)
end

return M
