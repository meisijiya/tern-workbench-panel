--!strict
-- 二级页公共外壳：浮层卡片，脚注按钮固定在同一行。

local ui = tern.ui
type Node = any

local M = {}

function M.page(
	key: string,
	icon: string,
	head: string,
	meta: string?,
	size: string,
	children: { Node },
	foot: { Node },
	modal: boolean?
): Node
	local kids: { Node } = {}
	for _, c in ipairs(children) do
		table.insert(kids, c)
	end
	table.insert(kids, ui.node("row", { key = "foot", gap = "sm", justify = "end" }, foot))
	return ui.node("overlay", {
		key = key,
		icon = icon,
		head = { ui.span(head, "strong") },
		meta = if meta and meta ~= "" then ui.span(meta, "muted") else nil,
		size = size,
		modal = modal ~= false,
		actions = { outside = "close-overlay" },
		foot = "layer." .. key .. ".foot",
	}, kids)
end

function M.close(): Node
	return ui.button("关闭", {
		icon = "close",
		size = "sm",
		variant = "quiet",
		tone = "muted",
		actions = { click = "close-overlay" },
	})
end

return M
