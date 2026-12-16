--!strict
--!native
-- 宽度估算与动作按钮折行：CJK 按两格，宁可估宽也不裁切。

local M = {}

function M.cells(text: string): number
	local n = 0
	for _, cp in utf8.codes(text) do
		n += if cp > 0x7E then 2 else 1
	end
	return n
end

function M.buttonCells(spec: any): number
	local text = spec.text or spec.label or ""
	local icon = spec.icon or (spec.menu and spec.menu.icon)
	return M.cells(text) + (if icon then 2 else 0) + 6
end

--- 把按钮规格按 pane 宽度折成若干排；返回规格数组，由调用方转成节点。
function M.packRows(specs: { any }, cols: number): { { any } }
	local out: { { any } } = {}
	local row: { any } = {}
	local used = 0
	local limit = math.max(12, cols - 4)
	for _, spec in ipairs(specs) do
		local w = M.buttonCells(spec)
		if #row > 0 and used + w > limit then
			table.insert(out, row)
			row = {}
			used = 0
		end
		table.insert(row, spec)
		used += w
	end
	if #row > 0 then
		table.insert(out, row)
	end
	return out
end

function M.iconOnly(cols: number): boolean
	return cols < 56
end

return M
