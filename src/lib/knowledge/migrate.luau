--!strict
-- 从两个旧插件的一次性迁移：只导入 prompt 库；旧 page 状态无法迁移。

local catalog = require("./catalog")
local library = require("./library")
local sync = require("./sync")

local M = {}

local MIGRATED_KEY = "wb_migrated"

local function parentOf(path: string): string
	local parent = string.match(path, "^(.*)/[^/]+$")
	return parent or path
end

local function readJson(path: string): (boolean, any)
	if not tern.fs.exists(path) then
		return true, nil
	end
	local ok, text = pcall(tern.fs.read, path, 4_000_000)
	if not ok or type(text) ~= "string" then
		return false, nil
	end
	local decodeOk, value = pcall(tern.json.decode, text)
	if not decodeOk or type(value) ~= "table" then
		return false, nil
	end
	return true, value
end

local function maxSeq(lib: library.Library, oldPrompt: any, oldMatt: any): number
	local current = 0
	local ok, action = pcall(tern.kv.get, "wb_action")
	if ok and type(action) == "table" and type(action.seq) == "number" then
		current = action.seq
	end
	local okSeq, wb = pcall(tern.kv.get, "wb_seq")
	if okSeq and type(wb) == "number" then
		current = math.max(current, wb)
	end
	if type(oldPrompt) == "table" and type(oldPrompt.seq) == "number" then
		current = math.max(current, oldPrompt.seq)
	end
	if type(oldMatt) == "table" then
		if type(oldMatt.seq) == "number" then
			current = math.max(current, oldMatt.seq)
		end
		if type(oldMatt.action) == "table" and type(oldMatt.action.seq) == "number" then
			current = math.max(current, oldMatt.action.seq)
		end
	end
	return current
end

--- 返回是否已完成（或已迁移过）。不可读的旧文件不标记，下次重试。
function M.run(): boolean
	local ok, done = pcall(tern.kv.get, MIGRATED_KEY)
	if ok and done == true then
		return true
	end

	local lib = library.read()
	local base = parentOf(tern.plugin.data)
	local promptPath = base .. "/tern-prompt-panel/kv.json"
	local mattPath = base .. "/tern-matt-panel/kv.json"

	local readPromptOk, promptDoc = readJson(promptPath)
	if not readPromptOk then
		tern.log.warn("migrate", "旧提示词面板 kv 不可读，保留迁移标记待下次重试")
		return false
	end
	local promptLib = if type(promptDoc) == "table" then promptDoc.library else nil
	local readMattOk, mattDoc = readJson(mattPath)
	if not readMattOk then
		mattDoc = nil
	end

	local emptyPrompt = next(lib.kinds.prompt.custom) == nil and next(lib.files) == nil
	if type(promptLib) == "table" and emptyPrompt then
		library.applyV1(lib, promptLib)
	end

	local seq = maxSeq(lib, promptLib, mattDoc)
	if seq > 0 then
		tern.kv.set("wb_seq", seq)
	end
	tern.kv.set(MIGRATED_KEY, true)
	library.write(lib)

	-- 采用旧 files 清单并生成当前预置的命令文件；撞上手写文件时 sync 会计数跳过。
	local entries = catalog.load("prompt").entries
	local _, skipped = sync.sync(lib, entries)
	library.write(lib)
	if skipped > 0 then
		tern.log.warn("migrate", string.format("同步命令时跳过 %d 个手写文件", skipped))
	end
	return true
end

return M
