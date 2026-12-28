--!strict
-- 技能包页：只列本地状态；安装指引与复制动作放进二级页。

local packs = require("./packs")

local ui = tern.ui
type Node = any
local M = {}

export type State = {
	packs: { packs.PackState },
	linkBusy: boolean,
}

local function allBuiltinUnknown(state: State): boolean
	local anyBuiltin = false
	local allUnknown = true
	for _, p in ipairs(state.packs) do
		if p.builtin then
			anyBuiltin = true
			local skills = p.skills or {}
			if #skills == 0 then
				allUnknown = false
			else
				for _, s in ipairs(skills) do
					if s.status ~= "unknown" then
						allUnknown = false
					end
				end
			end
		end
	end
	return anyBuiltin and allUnknown
end

function M.view(state: State): Node
	local main: { Node } = {}
	table.insert(main, ui.row({
		ui.badge("外部技能包", "info"),
		ui.text(ui.span("Matt 与单技能包探测本机安装，其余随插件内置，默认未启用", "muted")),
	}))
	local busy = state.linkBusy == true
	local probeFailed = allBuiltinUnknown(state)
	local linkDisabled: any = nil
	if busy then
		linkDisabled = "正在处理技能启停"
	elseif probeFailed then
		linkDisabled = "状态检查失败"
	end
	table.insert(main, ui.row({
		ui.button("刷新版本", {
			icon = "refresh",
			size = "sm",
			key = "packs-refresh",
			tone = "muted",
			actions = { click = "packs-refresh" },
		}),
		ui.button("全部启用", {
			icon = "check",
			size = "sm",
			tone = "accent",
			busy = busy,
			disabled = linkDisabled,
			actions = { click = "enable-all-skills" },
		}),
		ui.button("全部停用", {
			icon = "close",
			size = "sm",
			tone = "warning",
			busy = busy,
			disabled = linkDisabled,
			actions = { click = "disable-all-skills" },
		}),
	}))
	if #state.packs == 0 then
		table.insert(main, ui.text(ui.span("没有可展示的技能包", "muted")))
		return ui.col(main)
	end
	for _, p in ipairs(state.packs) do
		local conflict = p.builtin == true and string.find(p.status, "冲突", 1, true) ~= nil
		local head: { any } = { ui.span(p.title, "strong") }
		if not p.builtin then
			table.insert(head, ui.span("  " .. packs.versionLabel(p.version), "muted"))
			if p.latest then
				table.insert(head, ui.span("  → 上游 " .. p.latest, "muted"))
			end
		end
		local metaTone = if conflict then "warning" elseif (not p.builtin and not p.installed) then "warning" else "muted"
		local cardTone: string? = if conflict then "warning" elseif (not p.builtin and not p.installed) then "warning" else nil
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
			tone = cardTone,
			meta = ui.span(p.status, metaTone),
		}))
	end
	return ui.col(main)
end

return M
