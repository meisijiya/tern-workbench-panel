--!strict
-- 窗口半边：调色板命令、底部组件，以及把宿主半边发来的注入请求转交给邻近 agent。
--
-- 面板本身在宿主半边（host.luau）。两个半边不共享 Lua 状态，
-- 这里用 tern.kv 传令：宿主写 action 键，窗口轮询它并执行。
--
-- cx:run 是 window-only，所以「把提示词填进 agent 输入框」只能在这一侧完成。

local commands = require("./src/lib/tracker/commands")
local builtin = require("./src/lib/skills/builtin")
local paths = require("./src/lib/skills/paths")
local skills = require("./src/lib/skills/skills")
local util = require("./src/lib/common/util")
local catalog = require("./src/lib/knowledge/catalog")
local library = require("./src/lib/knowledge/library")
local kfilter = require("./src/lib/knowledge/filter")
local askresult = require("./src/lib/common/askresult")

local KIND = "tern-workbench-panel.workbench"
local ACTION_KEY = "wb_action"
local INJECT_RESULT_KEY = "wb_inject_result"
local REPO_KEY = "wb_repo"
--- 底部组件栏：组件 id 与设置里用的全名。
local WIDGET_ID = "workbench"
local WIDGET_REF = "tern-workbench-panel/" .. WIDGET_ID
--- 只在第一次安装时自动放进组件栏；用户移除后不再自动加回。
local WIDGET_PLACED_KEY = "wb_widget_placed"
local POLL_MS = 300
--- 动作结果通知的固定 id：新结果替换旧通知，不堆在通知中心。
local NOTIFY_ID = "wb-action-result"
--- 注入后核对输入框的延迟：cx:run 之后 surface 要过几个帧才更新（实测 300ms 内）。
local VERIFY_MS = 320
--- 疑似失败时的二次采样：单帧可能还没画完，不能拿它下「失败」结论。
local VERIFY_RETRY_MS = 200

-- 最近聚焦的 agent：面板没有绑定目标时的兜底。
local lastAgent: number? = nil
-- 当前拿到焦点的本插件面板 pane，用于只在焦点变化时同步 auto-focus。
local focusedPanel: number? = nil
-- 已经处理过的请求序号，避免重复注入。
local seenSeq = 0
-- 组件版本缓存：加载时读一次，focus 时重读；render 只读缓存。
local cachedVersion: string? = nil
local cachedSummary = { prompts = 0, terms = 0, skillsVersion = "" }

local function refreshSummary()
	local ok, value = pcall(tern.kv.get, "wb_summary")
	if not ok or type(value) ~= "table" then
		return
	end
	cachedSummary = {
		prompts = if type(value.prompts) == "number" then value.prompts else 0,
		terms = if type(value.terms) == "number" then value.terms else 0,
		skillsVersion = if type(value.skillsVersion) == "string" then value.skillsVersion else "",
	}
end

--- 聚焦的 pane 是不是一个 agent。
local function agentPaneOf(cx: WindowCx): number?
	local focused = cx.session:focused()
	if not focused then
		return nil
	end
	for _, agent in ipairs(cx.agents:list()) do
		if agent.pane == focused then
			return agent.pane
		end
	end
	return nil
end

local function rememberAgent(cx: WindowCx)
	local pane = agentPaneOf(cx)
	if pane then
		lastAgent = pane
	end
end

--- 面板块是不是这个窗口里的面板。
local function isPanel(p: any): boolean
	return type(p) == "table" and (p.block == KIND or p.program == KIND or p.kind == KIND)
end

--- 打开一个新面板：每个面板自己找旁边的 agent。
local function openPanel(cx: WindowCx)
	rememberAgent(cx)
	local pane = cx:new_block(KIND, nil, "beside")
	if pane == nil then
		cx:toast("error", "matt工作台没有加载", "把插件装在运行面板的机器上。")
	end
end

--- 多行正文包成括号粘贴：终端会当成一次粘贴整段塞进输入框，
--- 不会在第一个换行处把消息提前发出去。
local function pasteText(body: string): string
	if string.find(body, "\n", 1, true) then
		return "\27[200~" .. body .. "\27[201~"
	end
	return body
end

--- 切分树里目标 pane 的同胞子树，由近到远；目标不在树里时返回 nil。
local function siblingsOf(tree: any, target: number): { any }?
	if type(tree) ~= "table" then
		return nil
	end
	if tree.pane == target then
		return {}
	end
	for i = 1, #tree do
		local inner = siblingsOf(tree[i], target)
		if inner then
			local out: { any } = {}
			for _, s in ipairs(inner) do
				table.insert(out, s)
			end
			for j = 1, #tree do
				if j ~= i and tree[j] then
					table.insert(out, tree[j])
				end
			end
			return out
		end
	end
	return nil
end

--- 一棵子树里的全部 pane，按树的顺序。
local function panesIn(tree: any, out: { number }): { number }
	if type(tree) ~= "table" then
		return out
	end
	if tree.pane then
		table.insert(out, tree.pane)
	end
	for i = 1, #tree do
		panesIn(tree[i], out)
	end
	return out
end

--- 面板自己旁边的 agent：同 tab 的切分树里离它最近的 agent 块。
local function agentFor(cx: WindowCx, panelPane: number): number?
	local tab = cx.session:tab_of(panelPane)
	local layout = if tab then cx.session:layout(tab) else nil
	if not layout then
		return nil
	end
	local agents: { [number]: boolean } = {}
	for _, a in ipairs(cx.agents:list()) do
		agents[a.pane] = true
	end
	for _, sub in ipairs(siblingsOf(layout.root, panelPane) or {}) do
		for _, id in ipairs(panesIn(sub, {})) do
			if agents[id] then
				return id
			end
		end
	end
	return nil
end

--- 原生 omp 输入框的正文，从串流面读。
--- 原生 omp 的 chat 面没有无障碍树（view 对 chat 返回 nil 或没有 value），
--- 实时可读的只有 surface 里的 composer editor 节点。
--- 优先认作 composer 的 editor：节点或祖先带 composer role，或 id 以 .line/input 结尾
--- （omp 的输入框）。读不到就返回 nil：没有 editor、旧版 Tern 都不该当成「空框」。
--- 注意：非焦点/隐藏 tab 的 chat 读到的 text 会是空串，判失败前调用方还要确认 pane 是焦点块。
local function surfaceComposerText(cx: WindowCx, pane: number): string?
	local ok, surface = pcall(function()
		return cx.session:surface(pane, { depth = 60, nodes = 5000 })
	end)
	if not ok or type(surface) ~= "table" then
		return nil
	end
	local marked: string? = nil
	local function walk(n: any, inComposer: boolean)
		if type(n) ~= "table" then
			return
		end
		local p = n.p
		local composer = inComposer
		if type(p) == "table" and type(p.role) == "string" and string.find(p.role, "composer", 1, true) ~= nil then
			composer = true
		end
		if n.k == "editor" and type(p) == "table" and type(p.text) == "string" then
			local byId = type(n.id) == "string" and string.find(n.id, "line/input", 1, true) ~= nil
			if marked == nil and (composer or byId) then
				marked = p.text
			end
		end
		for _, kid in ipairs(n.c or {}) do
			walk(kid, composer)
		end
	end
	walk(surface.main, false)
	walk(surface.dock, false)
	return marked
end

--- 空白的差别不算差别：正文比对一律去掉空白再比。
local function textHas(text: string, marker: string): boolean
	return string.find(string.gsub(text, "%s+", ""), marker, 1, true) ~= nil
end

--- 核对用的指纹：去掉空白后的前 24 字。
local function markerOf(body: string): string
	local flat = string.gsub(body, "%s+", "")
	return string.sub(flat, 1, math.min(24, #flat))
end

--- 无障碍树里的输入框是不是真有这段正文。
--- 只有终端/旧版 Tern 走到这里（原生 omp chat 走 surface）。
--- 节点在但读不出内容时判「看不懂」，不能当成「没填进去」——那是把成功当失败。
local function composerHas(cx: WindowCx, pane: number, marker: string): boolean?
	local ok, view = pcall(function()
		return cx.session:view(pane, { depth = 10 })
	end)
	if not ok or type(view) ~= "table" then
		return nil
	end
	local found = false
	local readable = false
	local hit = false
	local function collect(n: any, acc: { string })
		if type(n) ~= "table" then
			return
		end
		if type(n.value) == "string" and n.value ~= "" then
			table.insert(acc, n.value)
		end
		if type(n.text) == "string" and n.text ~= "" then
			table.insert(acc, n.text)
		end
		for _, kid in ipairs(n.children or {}) do
			collect(kid, acc)
		end
	end
	local function walk(n: any)
		if hit or type(n) ~= "table" then
			return
		end
		if n.role == "MultilineTextInput" then
			local readonly = false
			for _, st in ipairs(n.states or {}) do
				if st == "readonly" then
					readonly = true
				end
			end
			if not readonly then
				found = true
				local parts: { string } = {}
				collect(n, parts)
				local text = table.concat(parts, "")
				if text ~= "" then
					readable = true
					local flat = string.gsub(text, "%s+", "")
					if string.find(flat, marker, 1, true) then
						hit = true
					end
				end
			end
		end
		for _, kid in ipairs(n.children or {}) do
			walk(kid)
		end
	end
	walk(view)
	if not found or not readable then
		return nil
	end
	return hit
end

local function clearAlert(cx: WindowCx, pane: number?)
	if type(pane) ~= "number" then
		return
	end
	pcall(function()
		cx.session:clear_alert(pane)
	end)
end

--- 把正文填进某个 agent 的输入框，不提交。
--- 用 cx:run 逐字打进 pane（多行包成括号粘贴），用户看过、补完再自己按回车。
--- 只负责送；「填进去了没有」由调用方读回核对（surface 的输入框要下一拍才更新）。
local function fillAgent(cx: WindowCx, pane: number, body: string): string?
	local isAgent = false
	for _, agent in ipairs(cx.agents:list()) do
		if agent.pane == pane then
			isAgent = true
			if agent.delivery_error then
				return tostring(agent.delivery_error)
			end
			break
		end
	end
	if not isAgent then
		return "找不到那个 agent"
	end
	local ok, err = pcall(function()
		cx:run(pane, pasteText(body))
	end)
	if not ok then
		return tostring(err)
	end
	clearAlert(cx, pane)
	return nil
end

--- 写剪贴板：cx:copy 不返回值，只能区分「抛错」与「没抛错」。
--- 返回错误说明；nil 表示没报错（不保证内容真进去了）。
--- 真机上出现过复制静默失败，所以任何「已复制」的提示都必须经过这里，
--- 抛错时要如实说出来，不能一律报成功。
local function copyOrErr(cx: WindowCx, body: string): string?
	local ok, err = pcall(function()
		cx:copy(body)
	end)
	if ok then
		return nil
	end
	return tostring(err)
end

--- 后台时发系统通知，点击回到对应 pane；Tern 在前台或旧版本不支持时退回 toast。
local function alertUser(cx: WindowCx, level: ToastLevel, title: string, sub: string?, pane: number?)
	local ok, posted = pcall(function()
		return cx:notify({ title = title, body = sub, id = NOTIFY_ID, pane = pane })
	end)
	if not ok or posted ~= true then
		cx:toast(level, title, sub)
	end
end

local function removeResultNotification(cx: WindowCx)
	pcall(function()
		cx:remove_notification(NOTIFY_ID)
	end)
end

--- 发送正文，按 try_ask 的受理状态区分立即发送、排队、正忙与已退出。
local function askAgent(cx: WindowCx, pane: number, body: string): askresult.Outcome
	local ok, result = pcall(function()
		return cx.agents:try_ask(pane, body)
	end)
	return askresult.classify(ok, result)
end

--- 执行宿主半边发来的请求。
---
--- kv 是全局的（所有窗口共享），所以要用 pane 归属来区分是哪个窗口的请求：
--- 宿主半边写请求时带上自己的 pane id，窗口半边只处理自己窗口里存在的那个 pane。
local function handleAction(cx: WindowCx)
	local ok, action = pcall(tern.kv.get, ACTION_KEY)
	if not ok or type(action) ~= "table" then
		return
	end
	local seq = action.seq
	if type(seq) ~= "number" or seq <= seenSeq then
		return
	end
	seenSeq = seq
	if type(action.body) ~= "string" then
		return
	end

	-- 不是本窗口的 pane，交给别的窗口处理。
	local pane = if type(action.pane) == "number" then action.pane else nil
	local mine = false
	if pane then
		-- pane lookup 对已关闭的 pane 可能抛错，不能让它冒泡。
		local okPane, info = pcall(cx.session.pane, cx.session, pane)
		mine = okPane and info ~= nil
	end
	if not mine then
		return
	end
	removeResultNotification(cx)
	if action.kind == "pick-repo" then
		-- cx:prompt 只有窗口半边有，所以仓库名在这里问、在这里写回 kv。
		cx:prompt({ placeholder = "owner/repo", value = action.body, icon = "list" }):next(function(repo, _err, cx)
			if not repo or not cx then
				return
			end
			repo = string.gsub(repo, "^%s+", "")
			repo = string.gsub(repo, "%s+$", "")
			if repo == "" then
				-- 空串 = 恢复跟随当前目录的 git remote。
				tern.kv.set(REPO_KEY, { repo = "", pane = pane })
				cx:toast("info", "恢复跟随当前目录", "按刷新重新识别仓库")
				return
			end
			local normalized = util.parseRemoteUrl(repo)
			if not normalized then
				cx:toast("error", "仓库格式不对", "填 owner/repo 或 GitHub 链接")
				return
			end
			repo = normalized
			-- 带上 pane：手动指定的仓库只对本窗口有效。
			-- 不绑 pane 的话，所有窗口都会读到这一份，新项目里开面板会显示别的仓库。
			tern.kv.set(REPO_KEY, { repo = repo, pane = pane })
			cx:toast("success", "仓库：" .. repo, "按面板里的 r 刷新")
		end)
		return
	end

	-- open-doc：把本地后端的票 / 地图 / 规格文件调进 tern 的文档视图，
	-- 人在那里改（平台自带撤销、自动保存、原子写）。路径由宿主按扫描结果给出。
	if action.kind == "open-doc" then
		local opened, paneOrErr = pcall(function()
			return cx.docs:open(action.body, { how = "tab" })
		end)
		-- 回执走 kv：宿主据此把「已请求打开」改成「已打开」或失败原因，
		-- 光靠 toast 会一闪而过，用户回头看不到结果。
		local okOpen = opened and paneOrErr ~= nil
		pcall(function()
			tern.kv.set(INJECT_RESULT_KEY, {
				seq = seq,
				ok = okOpen,
				name = tostring(action.name or ""),
				error = if okOpen then "" else tostring(paneOrErr),
			})
			cx.session:event(pane, { ev = "action", id = "dock.actions.refresh", act = "refresh" })
		end)
		local docPane = if type(paneOrErr) == "number" then paneOrErr else pane
		if okOpen then
			alertUser(cx, "info", "已打开文档：" .. tostring(action.name or ""), "改完回面板按 r 刷新。", docPane)
		else
			alertUser(cx, "error", "打开文档失败", tostring(paneOrErr), pane)
		end
		return
	end

	-- new-session：新建一个会话与 agent 标签，把模板填进输入框，不提交。
	if action.kind == "new-session" then
		local panelPane = pane
		local cwd = if type(action.cwd) == "string" and action.cwd ~= "" then action.cwd else nil
		local name = tostring(action.name or "新会话")
		local function report(ok: boolean, err: string?)
			pcall(function()
				tern.kv.set(INJECT_RESULT_KEY, { seq = seq, ok = ok, name = name, error = err or "" })
				cx.session:event(panelPane, { ev = "action", id = "dock.actions.refresh", act = "refresh" })
			end)
		end
		local okSession, sessionOrErr = pcall(function()
			return cx.sessions:create({ name = name, cwd = cwd })
		end)
		if not okSession then
			local err = tostring(sessionOrErr)
			report(false, err)
			alertUser(cx, "error", "新建会话失败：" .. name, err, panelPane)
			return
		end
		local okTab, paneOrErr = pcall(function()
			return cx.layout:new_tab({ cwd = cwd, command = "omp" })
		end)
		if not okTab or type(paneOrErr) ~= "number" then
			local reason = if okTab then "agent 标签没有打开" else tostring(paneOrErr)
			report(false, reason)
			alertUser(cx, "error", "新建会话失败：" .. name, reason, panelPane)
			return
		end
		local agentPane = paneOrErr :: number
		local attempts = 0
		local function waitAgent(c: WindowCx)
			for _, agent in ipairs(c.agents:list()) do
				if agent.pane == agentPane and agent.state ~= "exited" then
					local err = fillAgent(c, agentPane, action.body)
					if err then
						report(false, err)
						alertUser(c, "error", "新会话填入失败：" .. name, err, agentPane)
					else
						report(true, nil)
						alertUser(c, "success", "已新建会话并填入：" .. name, "看过、补完自己提交。", agentPane)
					end
					return
				end
			end
			attempts += 1
			if attempts >= 25 then
				report(false, "新会话里的 agent 没有就绪")
				alertUser(c, "error", "新会话填入失败：" .. name, "新会话里的 agent 没有就绪", panelPane)
				return
			end
			local okTimer, timer = pcall(function()
				return tern.timer
			end)
			if okTimer and type(timer) == "function" then
				pcall(timer, 200, function(nextCx)
					waitAgent(nextCx or c)
				end)
			end
		end
		waitAgent(cx)
		return
	end

	-- compose：只把内容放进剪贴板，连输入框都不碰。
	-- 技能面板双击走这条，用于「想换个地方贴」的场景。
	if action.kind == "compose" then
		local err = copyOrErr(cx, action.body)
		pcall(function()
			tern.kv.set(INJECT_RESULT_KEY, {
				seq = seq,
				ok = err == nil,
				name = tostring(action.name or ""),
				error = err or "",
			})
			cx.session:event(pane, { ev = "action", id = "dock.actions.refresh", act = "refresh" })
		end)
		if err then
			alertUser(cx, "error", "复制失败：" .. tostring(action.name or ""), err, pane)
			return
		end
		alertUser(cx, "info", "已复制：" .. tostring(action.name or ""), "粘到输入框再决定发不发。", pane)
		return
	end

	if action.kind == "ask" then
		-- 「发送」通道：ask 能进输入框并提交；「注入」用的 cx:run 只填不提交。
		local target = (if pane then agentFor(cx, pane) else nil) or lastAgent or agentPaneOf(cx)
		if not target then
			local copyErr = copyOrErr(cx, action.body)
			local tail = if copyErr then "剪贴板也写不进去：" .. copyErr else "正文已复制到剪贴板。"
			alertUser(cx, "info", "没有可用的 agent", tail, pane)
			pcall(function()
				tern.kv.set(INJECT_RESULT_KEY, { seq = seq, ok = false, name = tostring(action.name or ""), error = "没有可用的 agent（" .. tail .. "）" })
				cx.session:event(pane, { ev = "action", id = "dock.actions.refresh", act = "refresh" })
			end)
			return
		end
		local outcome = askAgent(cx, target, action.body)
		if outcome.ok then
			clearAlert(cx, target)
		end
		local errorText = ""
		if not outcome.ok then
			local copyErr = copyOrErr(cx, action.body)
			local tail = if copyErr then "剪贴板也写不进去：" .. copyErr else "正文已复制到剪贴板。"
			errorText = (outcome.detail or "agent 拒绝接收") .. "；" .. tail
		end
		pcall(function()
			tern.kv.set(INJECT_RESULT_KEY, {
				seq = seq,
				ok = outcome.ok,
				queued = outcome.queued,
				name = tostring(action.name or ""),
				error = errorText,
			})
			cx.session:event(pane, { ev = "action", id = "dock.actions.refresh", act = "refresh" })
		end)
		if outcome.ok and outcome.queued then
			alertUser(cx, "info", "已排队：" .. tostring(action.name or ""), "agent 正忙，正文会在空闲后发送。", target)
		elseif outcome.ok then
			alertUser(cx, "success", "已发送：" .. tostring(action.name or ""), "正文已进 agent 输入框并提交。", target)
		else
			alertUser(cx, "error", "发送失败：" .. tostring(action.name or ""), errorText, target)
		end
		return
	end

	if action.kind ~= "inject" then
		return
	end

	-- 结果回写：宿主不能自己下"成功"的结论，填入可能失败。
	-- 写回后戳宿主一下，让它重画（否则提示停在"填入中"）。
	local function report(ok: boolean, err: string?)
		pcall(function()
			tern.kv.set(INJECT_RESULT_KEY, {
				seq = seq,
				ok = ok,
				name = tostring(action.name or ""),
				error = err or "",
			})
		end)
		-- 通知宿主重画：往 pane 发一个 action 事件，宿主的 event 处理里会读 kv。
		-- id 必须指向真实节点 —— 宿主那边是工具条上的「刷新」按钮（key = "refresh"），
		-- 节点 id 是 <区块>.<区域>.<按钮key>。用编造的 id 事件会被丢掉，提示会停在「填入中」。
		pcall(function()
			cx.session:event(pane, { ev = "action", id = "dock.actions.refresh", act = "refresh" })
		end)
	end

	local agent = (if pane then agentFor(cx, pane) else nil) or lastAgent or agentPaneOf(cx)
	if not agent then
		-- 没有 agent 就退到剪贴板，别让用户白点一次。
		local copyErr = copyOrErr(cx, action.body)
		local tail = if copyErr then "剪贴板也写不进去：" .. copyErr else "正文已复制到剪贴板。"
		alertUser(cx, "info", "没有可用的 agent", tail, pane)
		report(false, "没有可用的 agent（" .. tail .. "）")
		return
	end
	local marker = markerOf(action.body)
	-- 注入前先记一份输入框：模板共用同一个信封前缀，框里留着上次未提交的正文时，
	-- 光看「含 marker」会判成功。所以核对要求文本确实变了。
	-- 必须在 fillAgent 之前采样：写入后输入框已是新正文，再取样拿到的是新值，
	-- 核对时 text == before 会被误判成「文本没变」。
	local before = surfaceComposerText(cx, agent)
	local err = fillAgent(cx, agent, action.body)
	if err then
		local copyErr = copyOrErr(cx, action.body)
		local tail = if copyErr then "剪贴板复制也失败：" .. copyErr else "正文已复制"
		alertUser(cx, "error", "填入失败：" .. tostring(action.name or ""), err .. "（" .. tail .. "）", agent)
		report(false, err .. "（" .. tail .. "）")
		return
	end

	local function toastFilled(c: WindowCx, verified: boolean)
		local name = tostring(action.name or "")
		if verified then
			alertUser(c, "success", "已填入输入框：" .. name, "看过、补完自己提交。", agent)
		else
			alertUser(c, "info", "已填入（未核对）：" .. name, "agent 不在前台时读不到输入框，切过去看一眼再提交。", agent)
		end
	end

	local function fillFailed(c: WindowCx)
		local copyErr = copyOrErr(c, action.body)
		local tail = if copyErr then "剪贴板复制也失败：" .. copyErr else "正文已复制"
		alertUser(c, "error", "填入失败：" .. tostring(action.name or ""), "输入框没收到正文（" .. tail .. "）", agent)
		report(false, "输入框没收到正文（" .. tail .. "）")
	end

	local function focused(c: WindowCx): boolean
		local ok, is = pcall(function()
			return c.session:focused() == agent
		end)
		return ok and is
	end

	-- true = 确认写进去了；false = 看起来没写进去；nil = 没有可读的 surface。
	local function surfaceVerdict(c: WindowCx): boolean?
		local text = surfaceComposerText(c, agent)
		if text == nil then
			return nil
		end

		if string.find(text, "\27", 1, true)
			or string.find(text, "200~", 1, true)
			or string.find(text, "201~", 1, true)
		then
			return false -- 括号粘贴标记漏进来了：文本被写坏
		end
		if not textHas(text, marker) then
			return false
		end
		if before ~= nil and text == before then
			return false -- 文本没变：旧信封还躺在框里
		end

		return true
	end

	-- 720ms 后才结束：单次 320ms 采样可能撞上慢帧；失败前再采一次样。
	local function settle(c: WindowCx)
		local verdict = surfaceVerdict(c)
		if verdict == true then
			toastFilled(c, true)
			report(true, nil)
			return
		end
		if verdict == nil then
			-- 没有 surface（终端型 agent / 旧版 Tern）：退回无障碍树，读不到按成功算。
			if composerHas(c, agent, marker) == false then
				fillFailed(c)
			else
				toastFilled(c, false)
				report(true, nil)
			end
			return
		end
		-- 疑似失败：只有焦点块看到的是实时帧，retained 旧帧和非焦点空串都不可信。
		if not focused(c) then
			toastFilled(c, false)
			report(true, nil)
			return
		end
		tern.timer(VERIFY_RETRY_MS, function(retryCx)
			local c2 = retryCx or c
			if surfaceVerdict(c2) == true then
				toastFilled(c2, true)
				report(true, nil)
				return
			end
			fillFailed(c2)
		end)
	end

	-- 总是进 timer：T0 读不到 surface（刚开 tab、瞬时错误）不代表这条通道不存在。
	tern.timer(VERIFY_MS, function(nextCx)
		settle(nextCx or cx)
	end)
end

local poll: (WindowCx?) -> ()

poll = function(cx)
	-- 请求本身带 pane id，归属判断在 handleAction 里做，
	-- 所以这里不必先判断面板开没开（pane.block 在窗口 inspection 里未必填）。
	--
	-- 整段必须 pcall：出错冒泡会跳过下面的重新排 timer，
	-- 轮询链一断，窗口半边就再也收不到请求了。
	if cx then
		pcall(function()
			handleAction(cx)
		end)
	end
	tern.timer(POLL_MS, poll)
end

tern.command({
	id = "panel",
	title = "matt工作台",
	description = "打开任务板、技能、提示词与术语工作台",
	icon = "list",
	run = openPanel,
})

tern.command({
	id = "quick-prompt",
	title = "快速插入提示词",
	description = "从提示词库选一条填入当前 agent 输入框",
	icon = "prompt",
	run = function(cx: WindowCx)
		local lib = library.read()
		local preset = catalog.load("prompt")
		local entries = kfilter.visible("prompt", preset.entries, lib, { scope = "all", showHidden = false })
		local items: { any } = {}
		for _, entry in ipairs(entries) do
			table.insert(items, {
				label = entry.name,
				detail = entry.summary or table.concat(entry.labels or {}, " · "),
				group = entry.category,
				body = util.stripCursor(entry.body or ""),
			})
		end
		cx:pick({ placeholder = "选一条提示词", icon = "prompt", items = items }):next(function(item, _err, c)
			if not item or not c then
				return
			end
			local copyErr = copyOrErr(c, item.body)
			local agent = lastAgent or agentPaneOf(c)
			if not agent then
				c:toast(if copyErr then "error" else "info", "已复制：" .. item.label, if copyErr then copyErr else "没有聚焦的 agent")
				return
			end
			local outcome = askAgent(c, agent, item.body)
			if outcome.ok then
				clearAlert(c, agent)
				if outcome.queued then
					c:toast("info", "已排队：" .. item.label, "agent 正忙，正文会在空闲后发送。")
				else
					c:toast("success", "已发送：" .. item.label, "正文已进 agent 输入框并提交。")
				end
			else
				local tail = if copyErr then "剪贴板也写不进去：" .. copyErr else "正文已复制到剪贴板。"
				c:toast("error", "发送失败：" .. item.label, (outcome.detail or "agent 拒绝接收") .. "；" .. tail)
			end
		end)
	end,
})

tern.command({
	id = "quick-skill",
	title = "技能速览",
	description = "速览技能包与技能说明",
	icon = "sparkle",
	run = function(cx: WindowCx)
		local resolved = paths.resolvePackage()
		local root = resolved and resolved.root
		if not root then
			local okKv, kv = pcall(tern.kv.get, "wb_skills")
			local enabled = if okKv and type(kv) == "table" and type(kv.enabled) == "table" then kv.enabled else {}
			local anyEnabled = false
			for _, on in pairs(enabled) do
				if on == true then
					anyEnabled = true
					break
				end
			end
			if not anyEnabled then
				cx:toast(
					"info",
					"没找到中文技能包",
					"安装：https://github.com/devcxl/mattpocock-skills-zh"
				)
				return
			end
		end
		local items: { any } = {}
		local seen: { [string]: boolean } = {}
		if root then
			local pkg = skills.readPackage(root, resolved and resolved.version)
			if pkg then
				for _, s in ipairs(pkg.skills) do
					seen[s.name] = true
					table.insert(items, {
						label = s.name,
						detail = s.description,
						group = s.category,
						body = commands.buildSkillCommand(s),
					})
				end
			end
		end
		local okKv, kv = pcall(tern.kv.get, "wb_skills")
		if okKv and type(kv) == "table" and type(kv.enabled) == "table" then
			local names: { string } = {}
			for name, on in pairs(kv.enabled) do
				if on == true and type(name) == "string" then
					table.insert(names, name)
				end
			end
			table.sort(names)
			local pluginDir = tostring(tern.plugin.dir or "")
			local manifest: { [string]: any } = {}
			local okManifest, manifestText = pcall(tern.fs.read, pluginDir .. "/vendor/upstreams.json")
			if okManifest and type(manifestText) == "string" then
				local okDecode, decoded = pcall(tern.json.decode, manifestText)
				if okDecode then
					local parsed = builtin.parse(decoded)
					if parsed then
						manifest = parsed.byName
					end
				end
			end
			for _, name in ipairs(names) do
				if manifest[name] ~= nil and not seen[name] then
					local dir = pluginDir .. "/vendor/skills/" .. name
					local skPath = dir .. "/SKILL.md"
					local okRead, text = pcall(tern.fs.read, skPath)
					if okRead and type(text) == "string" then
						local sk = skills.parseSkill(dir, skPath, text)
						if sk then
							seen[name] = true
							table.insert(items, {
								label = sk.name,
								detail = sk.description,
								group = "随插件内置",
								body = commands.buildSkillCommand(sk),
							})
						end
					end
				end
			end
		end
		if #items == 0 then
			cx:toast("info", "没有可选的技能", if root then "中文技能包里没有技能" else "先安装中文技能包或启用内置技能")
			return
		end
		cx:pick({ placeholder = "选一个技能", icon = "sparkle", items = items }):next(function(item, _err, cx)
			if not item or not cx then
				return
			end
			local copyErr = copyOrErr(cx, item.body)
			local agent = lastAgent or agentPaneOf(cx)
			if not agent then
				if copyErr then
					cx:toast("error", "没有聚焦的 agent", "剪贴板也写不进去：" .. copyErr)
					return
				end
				cx:toast("info", "已复制：" .. item.label, "没有聚焦的 agent")
				return
			end
			local err = fillAgent(cx, agent, item.body)
			if err then
				cx:toast("error", "填入失败：" .. item.label, err)
				return
			end
			cx:toast("success", "已填入输入框：" .. item.label)
		end)
	end,
})

tern.chrome.widget(WIDGET_ID, {
	name = "matt工作台",
	description = "技能、提示词、术语与 wayfinder 任务板",
	icon = "list",
	styles = { "text" },
	render = function(_pane)
		return {
			text = "matt工作台",
			command = "plugin.tern-workbench-panel.panel",
			card = {
				{ label = "技能包", text = if cachedSummary.skillsVersion ~= "" then cachedSummary.skillsVersion else (cachedVersion or "未知") },
				{ label = "提示词", text = tostring(cachedSummary.prompts) },
				{ label = "术语", text = tostring(cachedSummary.terms) },
			},
		}
	end,
})

local function hasWidget(widgets: { any }): boolean
	for _, w in ipairs(widgets) do
		if type(w) == "table" and w.id == WIDGET_REF then
			return true
		end
	end
	return false
end

--- 把组件放进底部组件栏。
--- 平台约定插件只「提供」组件、不摆放；为了装完不用手动加，这里写一次 settings.widgets。
--- force 用于调色板命令，用户手动移除后还能再加回来。
local function placeWidget(cx: WindowCx, force: boolean?): boolean
	local widgets = cx.settings:get("widgets")
	if type(widgets) ~= "table" then
		return false
	end
	if hasWidget(widgets) then
		pcall(tern.kv.set, WIDGET_PLACED_KEY, true)
		return true
	end
	local flagOk, flag = pcall(tern.kv.get, WIDGET_PLACED_KEY)
	if not force and flagOk and flag then
		return false
	end
	local nextWidgets: { any } = {}
	for _, w in ipairs(widgets) do
		table.insert(nextWidgets, w)
	end
	table.insert(nextWidgets, { id = WIDGET_REF })
	-- 先记标记：万一改设置触发窗口重载，下一轮不会再来一次。
	pcall(tern.kv.set, WIDGET_PLACED_KEY, true)
	local ok = pcall(cx.settings.set, cx.settings, "widgets", nextWidgets)
	if not ok then
		pcall(tern.kv.set, WIDGET_PLACED_KEY, nil)
		return false
	end
	return true
end

local function placeWidgetOnce(cx: WindowCx)
	local ok, placed = pcall(tern.kv.get, WIDGET_PLACED_KEY)
	if ok and placed then
		return
	end
	pcall(placeWidget, cx, false)
end

tern.command({
	id = "add-widget",
	title = "把工作台放进组件栏",
	description = "把工作台放进组件栏",
	icon = "list",
	run = function(cx: WindowCx)
		local ok, placed = pcall(placeWidget, cx, true)
		if ok and placed then
			pcall(function() tern.chrome.refresh() end)
			cx:toast("success", "工作台已放进组件栏", "在组件栏里可以调整位置与样式。")
			return
		end
		cx:toast("error", "放进组件栏失败", "打开「Edit widgets…」手动添加 " .. WIDGET_REF)
	end,
})

local function sendPanelFocus(cx: WindowCx, pane: number, focused: boolean)
	pcall(function()
		cx.session:event(pane, {
			ev = "action",
			id = "dock.actions.refresh",
			act = if focused then "auto-focus:1" else "auto-focus:0",
		})
	end)
end

local function syncPanelFocus(cx: WindowCx)
	local ok, panes = pcall(cx.session.panes, cx.session)
	if not ok or type(panes) ~= "table" then
		return
	end
	local focused = cx.session:focused()
	local nextPane: number? = nil
	if focused then
		for _, p in ipairs(panes) do
			if p.pane == focused and isPanel(p) then
				nextPane = focused
				break
			end
		end
	end
	if nextPane == focusedPanel then
		return
	end
	if focusedPanel then
		sendPanelFocus(cx, focusedPanel, false)
	end
	focusedPanel = nextPane
	if nextPane then
		sendPanelFocus(cx, nextPane, true)
	end
end

tern.on("window_start", function(cx: WindowCx)
	pcall(syncPanelFocus, cx)
end)

tern.on("pane_closed", function(ev: any, cx: WindowCx)
	if type(ev) == "table" and ev.pane == focusedPanel then
		focusedPanel = nil
		pcall(syncPanelFocus, cx)
	end
end)

tern.on("notification_action", function(ev: any, cx)
	local id = if type(ev) == "table" and type(ev.id) == "string" then ev.id else nil
	pcall(function()
		cx:remove_notification(id)
	end)
	if type(ev) == "table" and type(ev.pane) == "number" then
		clearAlert(cx, ev.pane)
	end
end)

tern.on("focus", function(ev: any, cx)
	refreshSummary()
	-- 重读版本并刷新底部组件；读失败保留上次值。
	pcall(function()
		local resolved, err = paths.resolvePackage()
		if resolved and resolved.version and resolved.version ~= "" then
			cachedVersion = resolved.version
		elseif not err then
			cachedVersion = nil
		end
	end)
	pcall(placeWidgetOnce, cx)
	pcall(function() tern.chrome.refresh() end)
	rememberAgent(cx)
	pcall(syncPanelFocus, cx)
end)

-- 窗口重启后第一次看到的请求当作已处理，避免重复注入。
do
	local ok, action = pcall(tern.kv.get, ACTION_KEY)
	if ok and type(action) == "table" and type(action.seq) == "number" then
		seenSeq = action.seq
	end
end

do
	refreshSummary()
	pcall(function()
		local resolved = paths.resolvePackage()
		if resolved and resolved.version and resolved.version ~= "" then
			cachedVersion = resolved.version
		end
	end)
end

-- 轮询从加载就开始：面板可以随时打开（也可能已经开着）。
tern.timer(POLL_MS, poll)

-- 首次加载就尝试把组件放进组件栏；放不进去（旧设置没有 widgets 列表）也不阻塞其它功能。
tern.timer(0, function(cx)
	if cx then
		pcall(placeWidgetOnce, cx)
		pcall(syncPanelFocus, cx)
	end
end)
