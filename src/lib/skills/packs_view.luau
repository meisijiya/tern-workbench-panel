--!strict
-- 技能包页：只列本地状态；安装指引与复制动作放进二级页。

local packs = require("./packs")

local ui = tern.ui
type Node = any
local M = {}

export type State = {
	packs: { packs.PackState },
}

function M.view(state: State): Node
	local main: { Node } = {}
	table.insert(main, ui.row({
		ui.badge("外部技能包", "info"),
		ui.text(ui.span("面板引用它们，但不自带、不代装；点「查看详情」开二级页", "muted")),
	}))
	table.insert(main, ui.row({
		ui.button("刷新版本", {
			icon = "refresh",
			size = "sm",
			key = "packs-refresh",
			tone = "muted",
			actions = { click = "packs-refresh" },
		}),
	}))
	if #state.packs == 0 then
		table.insert(main, ui.text(ui.span("没有可展示的技能包", "muted")))
		return ui.col(main)
	end
	for _, p in ipairs(state.packs) do
		local head: { any } = {
			ui.span(p.title, "strong"),
			ui.span("  " .. packs.versionLabel(p.version), "muted"),
		}
		if p.latest then
			table.insert(head, ui.span("  → 上游 " .. p.latest, "muted"))
		end
		table.insert(main, ui.card(head, {
			ui.text(ui.span(p.purpose, "muted")),
			ui.row({
				ui.button("查看详情", {
					icon = "list",
					size = "sm",
					tone = "info",
					actions = { click = "open-pack:" .. p.id },
				}),
			}),
		}, {
			icon = "list",
			key = "pack-" .. p.id,
			tone = if p.installed then nil else "warning",
			meta = ui.span(p.status, if p.installed then "muted" else "warning"),
		}))
	end
	return ui.col(main)
end

return M
