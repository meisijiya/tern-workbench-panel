--!strict
-- 宿主半边：面板的画面（tern.ui 节点树）与数据获取。
--
-- 数据获取放在这一侧：`gh` 子进程与文件读取在宿主半边都能做。
-- 异步回调里改 state 再 cx:render() 即可重画，不必绕 kv。
--
-- 需要窗口半边才能做的只有一件：把提示词填进邻近 agent 的输入框（cx:run 是 window-only）。
-- 那一段走 tern.kv 传令：这里写 action 键，窗口半边轮询并执行。

local ui = tern.ui
local backend = require("./src/lib/tracker/backend")
local boardfilter = require("./src/lib/tracker/boardfilter")
local boardstate = require("./src/lib/tracker/boardstate")
local commands = require("./src/lib/tracker/commands")
local errors = require("./src/lib/tracker/errors")
local timeline = require("./src/lib/tracker/timeline")
local lanes = require("./src/lib/skills/lanes")
local skill_load = require("./src/lib/skills/load")
local skill_view = require("./src/lib/skills/view")
local pack_view = require("./src/lib/skills/packs_view")
local skill_overlay = require("./src/lib/skills/overlay")
local pack_overlay = require("./src/lib/skills/pack_overlay")
local overlay = require("./src/lib/common/overlay")
local workspace = require("./src/lib/common/workspace")
local overlayPage = overlay.page
local closeButton = overlay.close
local localtracker = require("./src/lib/tracker/localtracker")
local enable = require("./src/lib/skills/enable")
local builtin = require("./src/lib/skills/builtin")
local packs = require("./src/lib/skills/packs")
local paths = require("./src/lib/skills/paths")
local quota = require("./src/lib/tracker/quota")
local sections = require("./src/lib/tracker/sections")
local skills = require("./src/lib/skills/skills")
local action_templates = require("./src/lib/tracker/templates")
local tracker = require("./src/lib/tracker/tracker")
local util = require("./src/lib/common/util")
local text = require("./src/lib/common/text")
local width = require("./src/lib/common/width")
local field = require("./src/lib/common/field")
local catalog = require("./src/lib/knowledge/catalog")
local kinds = require("./src/lib/knowledge/kinds")
local kfilter = require("./src/lib/knowledge/filter")
local library = require("./src/lib/knowledge/library")
local migrate = require("./src/lib/knowledge/migrate")
local sync = require("./src/lib/knowledge/sync")
local termlib = require("./src/lib/knowledge/terms")
local knowledge_templates = require("./src/lib/knowledge/templates")
local knowledge = require("./src/lib/knowledge/ui")
local board_ui = require("./src/lib/board/ui")
local autorefresh = require("./src/lib/board/autorefresh")

--- 拿当前秒数。宿主沙箱没在类型里暴露 os，用 pcall 兜住：
--- 拿不到就退化成「没有冷却」，宁可多打一次也不崩。
local function nowSec(): number?
	local ok, v = pcall(function()
		return os.time()
	end)
	if ok and type(v) == "number" then
		return v
	end
	return nil
end

--- 把时间戳格式化成「2026-11-07 10:51」。沙箱没暴露 os.date 时退化成原始秒数：
--- 提示词里写个时间戳总比写「刚刚」强，用户能据此判断该不该重新拉。
local function fmtTime(t: number?): string?
	if not t then
		return nil
	end
	local ok, v = pcall(function()
		return os.date("%Y-%m-%d %H:%M", t)
	end)
	if ok and type(v) == "string" then
		return v
	end
	return string.format("epoch %d", t)
end
local STALE_SEC = 7200
--- 拉取失败后安静一会儿。限流期间连点刷新只会让恢复更慢。
local COOLDOWN_SEC = 60

--- 任务板自动刷新间隔存在全局插件 kv 里，所有窗口与面板共享。
local AUTO_REFRESH_KEY = "wb_auto_refresh_sec"

--- 技能包查上游版本的最短间隔：手动刷新才查，且不能连点。
--- 每套包的检查要各跑一次 gh，配额是共享的。
local PACK_CHECK_SEC = 300

local ACTION_KEY = "wb_action"
local INJECT_RESULT_KEY = "wb_inject_result"
local REPO_KEY = "wb_repo"
local SEQ_KEY = "wb_seq"
local BLOCK_ID = "workbench"

local function readAutoRefreshSec(): number
	local ok, value = pcall(tern.kv.get, AUTO_REFRESH_KEY)
	if ok then
		return autorefresh.normalize(value)
	end
	return autorefresh.DEFAULT_SEC
end

type View = "skills" | "board" | "packs"
type Workspace = "skills" | "prompts" | "terms" | "board" | "packs"
type KnowledgeMode = "browse" | "detail" | "sort" | "edit"

type KnowledgeState = {
	kind: string,
	mode: KnowledgeMode,
	categoryByKind: { [string]: string },
	scope: string,
	showHidden: boolean,
	query: field.Field,
	sel: string?,
	focus: string?,
	draft: any?,
	trash: any?,
	related: any?,
	more: boolean?,
	detail: boolean?,
	message: string?,
}

--- 二级页：条目详情与需要二次选择的动作都开在 layer 里的浮层，不破坏原页排版。
type Overlay =
	| { kind: "skill", name: string }
	| { kind: "pack", id: string }
	| { kind: "new-demand" }
	| { kind: "frontend" }
	| { kind: "status" }
	| { kind: "board-ticket", id: string }
	| { kind: "board-map", id: string }

--- 一次「问下一步」的状态。独立进程跑完才有结论，中间态要能渲染。
type State = {
	workspace: Workspace,
	view: View,
	knowledge: KnowledgeState,
	lib: library.Library,
	presets: { [string]: catalog.LoadResult },
	skillsVersion: string?,
	-- 技能面板
	skills: { skills.Skill },
	flowLanes: { lanes.Lane },
	scenarioLanes: { lanes.Lane },
	skillAxis: lanes.Axis,
	-- 选中的技能名（列表用名字做行 id，鼠标点选与键盘移动共用）
	skillSel: string?,
	skillBody: string?,
	showHidden: boolean,
	-- 任务板
	maps: { tracker.Map },
	tickets: { tracker.Ticket },
	-- 拉取原始 issue（GraphQL nodes）：open 全量、已关分页累积。
	openIssues: { any },
	closedIssues: { any },
	closedCursor: string?,
	-- 已加载已关页的查询方向；查询固定新到旧，视图升降序不改变它。
	closedSortNewest: boolean?,
	-- 任务板拉取世代：新刷新/换仓库递增，旧回调据此丢弃，避免旧数据混进新序列。
	boardGen: number,
	closedHasNext: boolean,
	closedLoading: boolean,
	-- 选中的地图与票：身份字符串（GitHub 后端是编号，本地后端是 `<工作单元>/<NN>`）
	mapSel: string?,
	ticketSel: string?,
	boardSel: string?,
	-- 任务板筛选
	filterState: string,
	filterQueue: string,
	filterLabels: { string },
	-- 票按创建时间排：降序（新到旧）为默认
	sortNewest: boolean,
	-- 可折叠卡片的折叠状态，键是卡片稳定 key（地图 / Spec / 四组票）。
	-- 只存用户翻过的那些：没翻过的卡片交给 Tern 自己的本地状态，由 key 认身份。
	folded: { [string]: boolean },
	-- 二级页：详情与二次选择都挂在这里，由 layer 渲染。
	overlay: Overlay?,
	-- 票详情
	ticket: tracker.Ticket?,
	ticketBody: string?,
	-- 服务端给的评论总数；取不到就是 nil（不拿已加载条数冒充总数）。
	ticketCommentTotal: number?,
	-- GitHub 时间线：评论与事件合流，分页加载。
	timeline: { timeline.Event }?,
	timelineError: string?,
	timelineLoading: number?,
	timelineNextPage: number,
	timelineHasMore: boolean,
	timelineLoadingMore: boolean,
	timelineGen: number,
	-- GitHub 配额读数（剩余/上限）；读不到就是 nil，界面写「未知」不写 0。
	quota: quota.Quota?,
	-- 待确认的模板正文：点按钮先摊开，用户看清、改完再按「注入」。
	pending: { name: string, body: string, note: string? }?,
	-- 正在用 REST 拉某张票的正文；view 里发请求必须靠它防重入
	ticketBodyLoading: number?,
	-- 票正文请求的世代号：同一张票连着点两次会有两条请求在途，
	-- 旧的那条回包不能覆盖新的（否则旧失败会把新取到的正文抹掉）。
	ticketBodyGen: number,
	-- 票正文取失败的原因。nil = 没失败（或还没取）。
	-- 与评论一样分三态：正文取不到就说取不到，不能说「这张票没有正文」。
	ticketBodyError: string?,
	-- 正在拉某张地图的正文。存地图对象而不是编号：
	-- 刷新会重建 Map 对象，同一张地图的新旧两个对象编号相同，
	-- 按编号判会把新对象的请求当成「已在取」而永远不发出去。
	mapBodyLoading: tracker.Map?,
	-- 地图正文请求的世代号：同一张地图连着点两次会有两条请求在途，
	-- 旧的那条回包不能覆盖新的。
	mapBodyGen: number,
	-- 上次拉取失败后到这个时刻之前不再发请求
	cooldownUntil: number?,
	cooldownRepo: string?,
	-- 上次真正发出拉取的时刻；自动刷新按它节流
	lastLoadAt: number?,
	-- 抓取时刻的唯一真源：秒数。显示字符串每次从它格式化，避免两份数据不一致。
	fetchedAtSec: number?,
	-- 旧缓存里只有字符串、没有秒数：只能显示，算不出年龄
	legacyFetchedAt: string?,
	-- 通用
	scrollTop: number,
	scrollId: string?,
	message: string?,
	pendingSeq: number?,
	-- 待回执的请求种类决定回执文案（"inject" / "open-doc"）
	pendingKind: string?,
	loading: boolean,
	repo: string?,
	-- git 的仓库根（cwd 可能只是仓库里的一层，也可能不在仓库里）
	root: string?,
	-- 仓库是目录自动识别来的，还是退到上次手动指定的
	repoManual: boolean,
	-- 没识别到仓库时给用户的下一步说明（含失败原因）
	setupHint: string?,
	-- 后端判定（ADR-0003）：用哪套数据源、依据从哪来
	backend: string?, -- "github" | "local"；nil = 判不出来
	backendSource: string?, -- "contract" | "detected" | "manual"
	backendReason: string?,
	localRoot: string?, -- 本地后端的仓库根（绝对路径）
	scanErrors: { { path: string, message: string } },
	skillVersion: string?,
	hasSkills: boolean,
	-- 内置技能 manifest 索引（name -> Entry）与启停状态
	builtin: { [string]: builtin.Entry },
	builtinOrder: { string },
	skillStatus: { [string]: string },
	linkBusy: boolean,
	-- 正在执行外部技能包更新
	packUpdateBusy: boolean,
	-- 外部技能包：本地状态（装了没、什么版本）
	packs: { packs.PackState },
	-- 上次向上游检查版本的时刻；节流用，打开视图不发请求
	packsCheckedAt: number?,
	-- 自动刷新：只有聚焦且位于任务板页时才计时
	autoFocused: boolean,
	autoRefreshSec: number,
	autoTimer: any?,
}

--- 清掉票详情里的六份数据：正文、正文错误、评论、评论总数、评论错误、loading 标志。
--- 换票、清盘、返回任务板时都要清，漏一处就会把上一张票的内容挂到新票上。
--- loading 标志也一起清：那条在途请求已经被作废了，标志留着会让下一次点同一张票
--- 以为「还在取」而不再发请求，界面永远停在「正在取正文…」。
local function clearTicketDetail(state: State)
	state.ticketBody = nil
	state.ticketBodyError = nil
	state.ticketCommentTotal = nil
	state.ticketBodyLoading = nil
	state.timeline = nil
	state.timelineError = nil
	state.timelineLoading = nil
	state.timelineNextPage = 2
	state.timelineHasMore = false
	state.timelineLoadingMore = false
	state.timelineGen += 1
end

--- 任务板数据重建后，把仍打开的详情浮层挂到新的票/地图对象上。
--- reload=true 时作废旧详情并重新拉取；地图正文在对象重建后同样需要重拉。
local function reconcileBoardDetail(state: State, cx: BlockCx, repo: string?, reload: boolean)
	local overlay = state.overlay
	if not overlay then
		return
	end
	if overlay.kind == "board-ticket" then
		local t = boardstate.findTicket(state.tickets, state.maps, overlay.id)
		if not t then
			state.overlay = nil
			state.pending = nil
			state.ticket = nil
			state.ticketSel = nil
			state.boardSel = nil
			clearTicketDetail(state)
			return
		end
		state.ticket = t
		state.ticketSel = t.id
		state.boardSel = t.id
		if reload and state.backend == "github" and repo then
			clearTicketDetail(state)
			board_ui.loadTicketBody(state, cx, t)
		end
		return
	end
	if overlay.kind == "board-map" then
		local found = boardstate.findMap(state.maps, overlay.id)
		if not found then
			state.overlay = nil
			state.pending = nil
			state.mapSel = nil
			state.boardSel = nil
			return
		end
		state.mapSel = found.id
		state.boardSel = found.id
		if repo then
			board_ui.ensureMapBody(state, cx, repo)
		end
	end
end

--- 空状态。init 与 save 恢复共用。
local function blank(): State
	local filter = boardfilter.defaultFilter()
	return {
		workspace = "skills",
		view = "skills",
		knowledge = {
			kind = kinds.PROMPT,
			mode = "browse",
			categoryByKind = { prompt = "编程", term = "前端" },
			scope = "all",
			showHidden = false,
			query = field.new(""),
			sel = nil,
			focus = nil,
			draft = nil,
			trash = nil,
			related = nil,
			more = nil,
			detail = false,
			message = nil,
		},
		lib = library.empty(),
		presets = { prompt = { entries = {}, errors = {} }, term = { entries = {}, errors = {} } },
		skillsVersion = nil,
		sortNewest = true,
		folded = {},
		overlay = nil,
		skills = {},
		flowLanes = {},
		scenarioLanes = {},
		skillAxis = "flow",
		skillSel = nil,
		skillBody = nil,
		showHidden = false,
		maps = {},
		tickets = {},
		openIssues = {},
		closedIssues = {},
		closedCursor = nil,
		closedSortNewest = nil,
		boardGen = 0,
		closedHasNext = false,
		closedLoading = false,
		mapSel = nil,
		ticketSel = nil,
		boardSel = nil,
		filterState = filter.state,
		filterQueue = filter.queue,
		filterLabels = filter.labels,
		ticket = nil,
		ticketBody = nil,
		ticketBodyError = nil,
		ticketBodyGen = 0,
		ticketCommentTotal = nil,
		timeline = nil,
		timelineError = nil,
		timelineLoading = nil,
		timelineNextPage = 2,
		timelineHasMore = false,
		timelineLoadingMore = false,
		timelineGen = 0,
		quota = nil,
		pending = nil,
		ticketBodyLoading = nil,
		mapBodyLoading = nil,
		mapBodyGen = 0,
		cooldownUntil = nil,
		cooldownRepo = nil,
		lastLoadAt = nil,
		fetchedAtSec = nil,
		legacyFetchedAt = nil,
		scrollTop = 0,
		scrollId = nil,
		message = nil,
		pendingSeq = nil,
		pendingKind = nil,
		loading = false,
		repo = nil,
		root = nil,
		repoManual = false,
		setupHint = nil,
		backend = nil,
		backendSource = nil,
		backendReason = nil,
		localRoot = nil,
		scanErrors = {},
		skillVersion = nil,
		hasSkills = false,
		builtin = {},
		builtinOrder = {},
		skillStatus = {},
		linkBusy = false,
		packUpdateBusy = false,
		packs = {},
		packsCheckedAt = nil,
		autoFocused = false,
		autoRefreshSec = autorefresh.DEFAULT_SEC,
		autoTimer = nil,
	}
end

--- 显示用的抓取时刻：始终从秒数格式化，旧缓存没有秒数时才退回它自己的字符串。
local function fetchedLabel(state: State): string?
	return fmtTime(state.fetchedAtSec) or state.legacyFetchedAt
end

--- 登记里没有（或登记副本不存在）时，回退插件缓存里的同名副本：
--- 目录名形如 <包名>___<来源>___<版本>，与 paths 的兜底口径一致。
local function cachedPackRoot(id: string, home: string?): string?
	if not home then
		return nil
	end
	local dir = home .. "/.omp/plugins/cache/plugins"
	local ok, names = pcall(tern.fs.list, dir)
	if not ok then
		return nil
	end
	for _, n in ipairs(names) do
		if string.sub(n, 1, #id + 3) == id .. "___" then
			return dir .. "/" .. n
		end
	end
	return nil
end

local function skillSource(name: string): string
	return enable.normalizePath(tostring(tern.plugin.dir), false) .. "/vendor/skills/" .. name
end

local function skillsTargetRoot(): string?
	local home = paths.home()
	if not home or home == "" then
		return nil
	end
	return enable.normalizePath(home, false) .. "/.omp/agent/skills"
end

--- 其它 omp 用户级技能目录：这些路径下的同名副本也会被 omp 识别。
local function skillsAltRoots(): { string }
	local home = paths.home()
	if not home or home == "" then
		return {}
	end
	local normHome = enable.normalizePath(home, false)
	return {
		normHome .. "/.agents/skills",
		normHome .. "/.claude/skills",
	}
end

--- 内置技能名按 manifest 顺序，以 load.luau 的 state.builtin 为唯一来源。
local function builtinNames(state: State): { string }
	local out: { string } = {}
	for _, name in ipairs(state.builtinOrder) do
		if state.builtin[name] ~= nil then
			table.insert(out, name)
		end
	end
	return out
end

local function sourceExists(name: string): boolean
	local ok, exists = pcall(tern.fs.exists, skillSource(name))
	return ok and exists == true
end

--- 内置包收录的技能名（按 manifest 顺序：18 个 cursor + 4 个 oil）。
local function packSkillNames(pack: packs.Pack): { string }
	if pack.skillNames then
		return pack.skillNames
	end
	if pack.skillName then
		return { pack.skillName }
	end
	return {}
end

local function packBuiltinNames(state: State, pack: packs.Pack): { string }
	local inPack: { [string]: boolean } = {}
	for _, name in ipairs(packSkillNames(pack)) do
		inPack[name] = true
	end
	local out: { string } = {}
	for _, name in ipairs(builtinNames(state)) do
		if inPack[name] then
			table.insert(out, name)
		end
	end
	return out
end

--- 探外部技能包：登记里查得到就按 installPath 探；外部技能按发现链找本机副本。
--- 内置包直接读 manifest 条目与当前链接状态，不探测本机目录。
--- 只读，不联网：待更新检查由显式的刷新触发。
local function loadPacks(state: State, cx: BlockCx)
	-- 项目级通道用面板当前仓库根：state.root 是 git 顶层，cx.cwd 是面板所在目录。
	-- 两者都没有就跳过这一档（取不到就不探）。
	local projectRoot = state.root or cx.cwd
	local out: { packs.PackState } = {}
	local home = paths.home()
	local regText: string? = nil
	if home then
		local ok, text = pcall(tern.fs.read, home .. "/.omp/plugins/installed_plugins.json")
		if ok and type(text) == "string" then
			regText = text
		end
	end
	local old: { [string]: packs.PackState } = {}
	for _, p in ipairs(state.packs) do
		old[p.id] = p
	end
	for _, pack in ipairs(packs.PACKS) do
		if pack.builtin then
			local skillStates: { packs.BuiltinSkillState } = {}
			for _, name in ipairs(packBuiltinNames(state, pack)) do
				local entry = state.builtin[name]
				table.insert(skillStates, {
					name = name,
					baseCommit = entry.baseCommit,
					status = state.skillStatus[name] or "unknown",
				})
			end
			table.insert(out, packs.builtinState(pack, skillStates))
		else
		local installed = false
		local version: string? = nil
		local installedAt: string? = nil
		if pack.skillNames then
			-- 多技能包：全部找到才算已装；任一缺失都提示未装，避免半套可用被误认为完整。
			local found = 0
			local seen: string? = nil
			for _, name in ipairs(pack.skillNames) do
				local hit = paths.findSkillDir({
					home = home,
					name = name,
					registryText = regText,
					registryKey = pack.registryKey,
					projectRoot = projectRoot,
					cachePrefix = pack.id .. "___",
				})
				if hit then
					found += 1
					seen = seen or hit.version
				end
			end
			installed = found == #pack.skillNames
			version = if installed then seen else nil
		elseif pack.skillName then
			-- 外部技能：按发现链找本机副本（登记 → omp 技能目录 → skills CLI 全局
			-- → skills CLI 项目级 → Claude 技能目录 → marketplace 缓存）。
			-- 只读探测，不代装；版本读不到是「未知」，不等于「未装」。
			local hit = paths.findSkillDir({
				home = home,
				name = pack.skillName,
				registryText = regText,
				registryKey = pack.registryKey,
				projectRoot = projectRoot,
				cachePrefix = pack.id .. "___",
			})
			if hit then
				installed = true
				version = hit.version
			end
		elseif pack.registryKey then
			local entry = paths.parseRegistryEntry(regText, pack.registryKey)
			if entry then
				local exists = false
				pcall(function()
					exists = tern.fs.exists(entry.installPath)
				end)
				installed = exists
				version = entry.version
				installedAt = entry.installedAt
				if installed and (not version or version == "") then
					version = paths.packageVersion(entry.installPath)
				end
			end
			if not installed then
				local root = cachedPackRoot(pack.id, home)
				if root then
					installed = true
					version = paths.packageVersion(root)
				end
			end
		end
		local next_ = packs.stateOf(pack, installed, version, installedAt)
		-- 重新探测会丢掉上次查到的上游版本：刷新/切视图后状态不能凭空退回「已装」。
		local prev = old[pack.id]
		if prev and prev.checkedAt and next_.installed then
			next_ = packs.withCheck(next_, prev.latest, prev.failed, prev.checkedAt, prev.latestCommit)
		end
		table.insert(out, next_)
		end
	end
	state.packs = out
end

--- 内置技能链接：目标根固定 ~/.omp/agent/skills，源固定 tern.plugin.dir/vendor/skills/<name>。
local IS_WINDOWS = false
do
	local okOs, osName = pcall(function()
		return tern.runtime.os
	end)
	if okOs and osName == "windows" then
		IS_WINDOWS = true
	end
end

local function readSkillsKV(): enable.KV
	local ok, raw = pcall(tern.kv.get, enable.KV_KEY)
	if not ok then
		return enable.parseKV(nil)
	end
	return enable.parseKV(raw)
end

local function writeSkillsKV(kv: enable.KV)
	pcall(tern.kv.set, enable.KV_KEY, { enabled = kv.enabled, links = kv.links })
end

--- 启动子进程；启动失败或回调异常都归一成 cb(nil, reason)。
local function startProcess(argv: { string }, opts: any, cb: (any, string?) -> ())
	local launched, awaitable = pcall(function()
		return tern.process.run(argv, opts)
	end)
	if not launched then
		cb(nil, tostring(awaitable))
		return
	end
	local okNext, errNext = pcall(function()
		(awaitable :: any):next(function(result: any, err: any, _cx: any)
			if result == nil then
				cb(nil, if err ~= nil then tostring(err) else "进程未返回结果")
			else
				cb(result, nil)
			end
		end)
	end)
	if not okNext then
		cb(nil, tostring(errNext))
	end
end

local function processReason(result: any, err: string?): string
	if err and err ~= "" then
		return err
	end
	if type(result) == "table" then
		local stderr = util.trim(tostring(result.stderr or ""))
		if stderr ~= "" then
			return string.sub(stderr, 1, 240)
		end
		if result.timed_out then
			return "超时"
		end
		return "退出码 " .. tostring(result.status)
	end
	return "进程启动失败"
end

local function probeCommand(root: string, names: { string }): ({ string }, any)
	if IS_WINDOWS then
		local ps = [[
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=New-Object System.Text.UTF8Encoding($false)
$root=$env:TWP_ROOT
if(-not (Test-Path -LiteralPath $root)){exit 0}
$names=$env:TWP_NAMES -split [char]10
foreach($n in $names){
  if([string]::IsNullOrWhiteSpace($n)){continue}
  $p=Join-Path $root $n
  $item=Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
  if($null -eq $item){continue}
  $lt=$item.LinkType
  if($lt -eq 'Junction' -or $lt -eq 'SymbolicLink'){
    $kind=if($lt -eq 'Junction'){'junction'}else{'symlink'}
    $t=$item.Target
    if($t -is [array]){$t=$t[0]}
    Write-Output ($n + [char]9 + $kind + [char]9 + [string]$t)
  }
}
exit 0
]]
		local opts = {
			env = {
				TWP_ROOT = root,
				TWP_NAMES = table.concat(names, "\n"),
			},
		}
		return { "powershell.exe", "-NoProfile", "-NonInteractive", "-Command", ps }, opts
	end
	local script = [[
root=$1; shift
[ -d "$root" ] || exit 0
for name in "$@"; do
  p="$root/$name"
  if [ -L "$p" ]; then
    t=$(readlink "$p" 2>/dev/null) || exit 1
    printf '%s\tsymlink\t%s\n' "$name" "$t"
  fi
done
exit 0
]]
	local argv: { string } = { "sh", "-c", script, "sh", root }
	for _, name in ipairs(names) do
		table.insert(argv, name)
	end
	return argv, {}
end

--- 批量探测链接；返回链接表（仅含 junction/symlink 行）。
local function probeLinks(root: string, names: { string }, cb: (boolean, { [string]: enable.ProbeEntry }?, string?) -> ())
	local argv, opts = probeCommand(root, names)
	startProcess(argv, opts, function(result, launchErr)
		if launchErr then
			if IS_WINDOWS then
				cb(false, nil, "无法调用 PowerShell")
			else
				cb(false, nil, launchErr)
			end
			return
		end
		if result == nil or result.status ~= 0 then
			cb(false, nil, processReason(result, nil))
			return
		end
		cb(true, enable.parseProbeOutput(tostring(result.stdout or "")), nil)
	end)
end

--- 探测其它 omp 技能目录中的链接（含断链）占用。
local function probeAltOccupied(
	altRoots: { string },
	names: { string },
	cb: (boolean, { [string]: boolean }?, string?) -> ()
)
	local occupied: { [string]: boolean } = {}
	local index = 0
	local function step()
		index += 1
		if index > #altRoots then
			cb(true, occupied, nil)
			return
		end
		probeLinks(altRoots[index], names, function(ok, links, err)
			if not ok then
				cb(false, nil, err)
				return
			end
			for name in pairs(links or {}) do
				occupied[name] = true
			end
			step()
		end)
	end
	step()
end

--- 由探测结果与 KV 计算每个内置技能的状态；路径存在性检查失败返回 nil。
local function computeStatuses(
	root: string,
	altRoots: { string },
	names: { string },
	links: { [string]: enable.ProbeEntry },
	kv: enable.KV,
	altLinks: { [string]: boolean }
): ({ [string]: string }?, string?)
	local statuses: { [string]: string } = {}
	for _, name in ipairs(names) do
		local targetPath = root .. "/" .. name
		local okExists, exists = pcall(tern.fs.exists, targetPath)
		if not okExists then
			return nil, "无法检查路径：" .. tostring(exists)
		end
		if not sourceExists(name) then
			-- vendor 源缺失：不判 enabled，按状态未知阻止启停。
			statuses[name] = "unknown"
		else
			local link = links[name]
			local primary = enable.classify({
				name = name,
				source = skillSource(name),
				exists = exists == true,
				linkTarget = if link then link.target else nil,
				registered = kv.links[name],
				probeOk = true,
			}, IS_WINDOWS)
			local altOccupied = altLinks[name] == true
			if not altOccupied then
				for _, altRoot in ipairs(altRoots) do
					local okAlt, altExists = pcall(tern.fs.exists, altRoot .. "/" .. name)
					if not okAlt then
						return nil, "无法检查路径：" .. tostring(altExists)
					end
					if altExists == true then
						altOccupied = true
						break
					end
				end
			end
			statuses[name] = enable.combineStatus(primary, altOccupied)
		end
	end
	return statuses, nil
end

--- 校准 KV：enabled 只在探测确认当前链接时写 true；links 记录当前与 stale 的托管源。
local function reconcileKV(
	kv: enable.KV,
	statuses: { [string]: string },
	links: { [string]: enable.ProbeEntry },
	names: { string }
): enable.KV
	local out: enable.KV = { enabled = {}, links = {} }
	local builtinSet: { [string]: boolean } = {}
	for _, name in ipairs(names) do
		builtinSet[name] = true
	end
	for key, value in pairs(kv.enabled) do
		if not builtinSet[key] then
			out.enabled[key] = value
		end
	end
	for key, value in pairs(kv.links) do
		if not builtinSet[key] then
			out.links[key] = value
		end
	end
	for _, name in ipairs(names) do
		local status = statuses[name]
		if status == "enabled" then
			out.enabled[name] = true
			out.links[name] = skillSource(name)
		elseif status == "stale" then
			local link = links[name]
			if link and type(link.target) == "string" and link.target ~= "" then
				out.links[name] = link.target
			end
		end
	end
	return out
end

--- 初始与每次刷新后异步探测；探测失败全部 unknown，绝不回退本机副本。
local function refreshSkillProbe(state: State, cx: BlockCx, onDone: ((boolean) -> ())?)
	local names = builtinNames(state)
	local root = skillsTargetRoot()
	local altRoots = skillsAltRoots()
	if not root or #names == 0 then
		for _, name in ipairs(names) do
			state.skillStatus[name] = "unknown"
		end
		if not root then
			tern.log.warn("skills", "skill probe skipped: home not found")
		else
			tern.log.warn("skills", "skill probe skipped: builtin manifest unavailable")
		end
		if onDone then
			onDone(false)
		end
		loadPacks(state, cx)
		cx:render()
		return
	end
	probeLinks(root, names, function(ok, links, err)
		if not ok or not links then
			for _, name in ipairs(names) do
				state.skillStatus[name] = "unknown"
			end
			tern.log.warn("skills", "skill probe failed: " .. tostring(err))
			if onDone then
				onDone(false)
			end
			loadPacks(state, cx)
			cx:render()
			return
		end
		probeAltOccupied(altRoots, names, function(altOk, altLinks, altErr)
			if not altOk or not altLinks then
				for _, name in ipairs(names) do
					state.skillStatus[name] = "unknown"
				end
				tern.log.warn("skills", "skill probe failed: " .. tostring(altErr))
				if onDone then
					onDone(false)
				end
				loadPacks(state, cx)
				cx:render()
				return
			end
			local kv = readSkillsKV()
			local statuses, cerr = computeStatuses(root, altRoots, names, links, kv, altLinks)
			if not statuses then
				for _, name in ipairs(names) do
					state.skillStatus[name] = "unknown"
				end
				tern.log.warn("skills", "skill probe failed: " .. tostring(cerr))
				if onDone then
					onDone(false)
				end
				loadPacks(state, cx)
				cx:render()
				return
			end
			state.skillStatus = statuses
			writeSkillsKV(reconcileKV(kv, statuses, links, names))
			if onDone then
				onDone(true)
			end
			loadPacks(state, cx)
			cx:render()
		end)
	end)
end

local function ensureTargetRoot(root: string): (boolean, string?)
	local okExists, exists = pcall(tern.fs.exists, root)
	if okExists and exists == true then
		return true, nil
	end
	local ok, err = pcall(tern.fs.mkdir, root)
	if not ok then
		return false, "无法创建技能目录：" .. tostring(err)
	end
	return true, nil
end

--- 创建目录链接：Windows 用 PowerShell Junction（免管理员、路径经环境变量），POSIX 用 ln -s。
local function createLink(dest: string, source: string, cb: (boolean, string?) -> ())
	local argv: { string }
	local opts: any = {}
	if IS_WINDOWS then
		argv = {
			"powershell.exe", "-NoProfile", "-NonInteractive", "-Command",
			"$ErrorActionPreference='Stop'; try { New-Item -ItemType Junction -Path $env:TWP_DEST -Target $env:TWP_SRC | Out-Null } catch { [Console]::Error.WriteLine($_.Exception.Message); exit 1 }",
		}
		opts = { env = { TWP_DEST = dest, TWP_SRC = source } }
	else
		argv = { "ln", "-s", source, dest }
	end
	startProcess(argv, opts, function(result, launchErr)
		if launchErr then
			if IS_WINDOWS then
				cb(false, "无法调用 PowerShell")
			else
				cb(false, launchErr)
			end
			return
		end
		if result == nil or result.status ~= 0 then
			cb(false, processReason(result, nil))
			return
		end
		cb(true, nil)
	end)
end

--- 只删除验证过类型与目标的托管链接；禁止递归删除或删除真实目录/文件/他处链接。
local function deleteLink(dest: string, expected: string, cb: (boolean, string?) -> ())
	local argv: { string }
	local opts: any = {}
	if IS_WINDOWS then
		local ps = [[
$ErrorActionPreference='Stop'
try {
  $p=$env:TWP_DEST
  $want=$env:TWP_SRC
  $item=Get-Item -LiteralPath $p -Force -ErrorAction Stop
  $lt=$item.LinkType
  if($lt -ne 'Junction' -and $lt -ne 'SymbolicLink'){ throw '目标不是链接，拒绝删除' }
  $t=$item.Target
  if($t -is [array]){ $t=$t[0] }
  $raw=[string]$t
  if($raw.StartsWith('\\?\UNC\')){ $raw='\\' + $raw.Substring(8) }
  elseif($raw.StartsWith('\\?\')){ $raw=$raw.Substring(4) }
  $norm=($raw -replace '\\','/').TrimEnd('/').ToLowerInvariant()
  $rawWant=[string]$want
  if($rawWant.StartsWith('\\?\UNC\')){ $rawWant='\\' + $rawWant.Substring(8) }
  elseif($rawWant.StartsWith('\\?\')){ $rawWant=$rawWant.Substring(4) }
  $normWant=($rawWant -replace '\\','/').TrimEnd('/').ToLowerInvariant()
  if($norm -ne $normWant){ throw ('链接目标不匹配：' + $norm) }
  if($item.PSIsContainer){ [System.IO.Directory]::Delete($p, $false) } else { [System.IO.File]::Delete($p) }
} catch {
  [Console]::Error.WriteLine($_.Exception.Message)
  exit 1
}
]]
		argv = { "powershell.exe", "-NoProfile", "-NonInteractive", "-Command", ps }
		opts = { env = { TWP_DEST = dest, TWP_SRC = expected } }
	else
		local script = [[
p=$1
want=$2
norm() {
  printf '%s' "$1" | sed -e 's#\\#/#g' -e 's#^\(.*[^/]\)/*$#\1#'
}
if [ ! -L "$p" ]; then
  echo "目标不是符号链接，拒绝删除" >&2
  exit 3
fi
got=$(readlink "$p") || { echo "无法读取链接目标" >&2; exit 4; }
if [ "$(norm "$got")" != "$(norm "$want")" ]; then
  echo "链接目标不匹配" >&2
  exit 5
fi
unlink "$p"
]]
		argv = { "sh", "-c", script, "sh", dest, expected }
	end
	startProcess(argv, opts, function(result, launchErr)
		if launchErr then
			if IS_WINDOWS then
				cb(false, "无法调用 PowerShell")
			else
				cb(false, launchErr)
			end
			return
		end
		if result == nil or result.status ~= 0 then
			cb(false, processReason(result, nil))
			return
		end
		cb(true, nil)
	end)
end

--- 显式接管/卸载时删除目标路径：链接只删链接本身，真实目录递归删除；路径不存在视为成功。
local function removeSkillPath(path: string, cb: (boolean, string?) -> ())
	local argv: { string }
	local opts: any = {}
	if IS_WINDOWS then
		local ps = [[
$ErrorActionPreference='Stop'
try {
  $p=$env:TWP_PATH
  $item=Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
  if($null -eq $item){ exit 0 }
  $lt=$item.LinkType
  if($lt -eq 'Junction' -or $lt -eq 'SymbolicLink'){
    if($item.PSIsContainer){ [System.IO.Directory]::Delete($p, $false) } else { [System.IO.File]::Delete($p) }
  } else {
    Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction Stop
  }
} catch {
  [Console]::Error.WriteLine($_.Exception.Message)
  exit 1
}
]]
		argv = { "powershell.exe", "-NoProfile", "-NonInteractive", "-Command", ps }
		opts = { env = { TWP_PATH = path } }
	else
		local script = [[
p=$1
if [ -L "$p" ]; then
  unlink "$p" || exit 1
elif [ -e "$p" ]; then
  rm -rf -- "$p" || exit 1
fi
]]
		argv = { "sh", "-c", script, "sh", path }
	end
	startProcess(argv, opts, function(result, launchErr)
		if launchErr then
			if IS_WINDOWS then
				cb(false, "无法调用 PowerShell")
			else
				cb(false, launchErr)
			end
			return
		end
		if result == nil or result.status ~= 0 then
			cb(false, processReason(result, nil))
			return
		end
		cb(true, nil)
	end)
end

local function removeSkillPaths(paths: { string }, cb: (boolean, string?) -> ())
	local index = 0
	local function step()
		index += 1
		if index > #paths then
			cb(true, nil)
			return
		end
		local path = paths[index]
		removeSkillPath(path, function(ok, err)
			if not ok then
				cb(false, path .. "：" .. (err or "删除失败"))
				return
			end
			step()
		end)
	end
	step()
end

--- 按 enable.plan 执行启停：默认冲突/unknown 跳过；显式接管时 conflict 走 takeover/uninstall。
local function applySkillPlan(state: State, cx: BlockCx, names: { string }, wantEnable: boolean, allowConflict: boolean?)
	if state.linkBusy then
		state.message = "技能启停：正在处理中，请稍后再试"
		cx:render()
		return
	end
	if #names == 0 then
		state.message = "技能启停：没有可操作的内置技能"
		cx:render()
		return
	end
	local root = skillsTargetRoot()
	if not root then
		state.message = "技能启停：找不到用户主目录，未操作"
		cx:render()
		return
	end
	local altRoots = skillsAltRoots()
	local statuses = state.skillStatus
	local items = enable.plan(names, statuses, wantEnable, allowConflict)
	local single = #names == 1
	local verb = if wantEnable then "启用" else "停用"
	local counts = { ok = 0, skipped = 0, failed = 0, uninstalled = 0 }
	local hasRunnable = false
	for _, item in ipairs(items) do
		if item.action == "create" or item.action == "replace" or item.action == "remove" or item.action == "takeover" or item.action == "uninstall" then
			hasRunnable = true
		end
	end
	if not hasRunnable then
		for _, item in ipairs(items) do
			if item.action == "blocked" then
				counts.skipped += 1
			else
				counts.ok += 1
			end
		end
		if single then
			local item = items[1]
			if item.action == "blocked" then
				local st = statuses[item.name] or "unknown"
				state.message = "无法" .. verb .. " " .. item.name .. "：" .. enable.statusLabel(st)
			else
				state.message = (if wantEnable then "已启用技能：" else "已停用技能：") .. item.name
			end
		else
			local doneVerb = if wantEnable then "已启用" else "已停用"
			state.message = string.format("技能启停：%s %d、跳过/冲突 %d、失败 %d", doneVerb, counts.ok, counts.skipped, counts.failed)
		end
		cx:render()
		return
	end
	state.linkBusy = true
	state.message = "技能启停：正在" .. verb .. "…"
	cx:render()

	local lastFailure: string? = nil
	local index = 0

	local finish: () -> ()
	local nextItem: () -> ()

	finish = function()
		state.linkBusy = false
		if not single then
			local doneVerb = "已停用"
			if wantEnable then
				doneVerb = "已启用"
			elseif counts.ok > 0 and counts.uninstalled == counts.ok then
				doneVerb = "已卸载"
			end
			local summary = string.format("技能启停：%s %d、跳过/冲突 %d、失败 %d", doneVerb, counts.ok, counts.skipped, counts.failed)
			if counts.failed > 0 and lastFailure and lastFailure ~= "" then
				summary ..= "；" .. lastFailure
			end
			state.message = summary
		end
		loadPacks(state, cx)
		cx:render()
	end

	local function failItem(name: string, reason: string)
		counts.failed += 1
		local text = verb .. "失败：" .. name .. "（" .. reason .. "）"
		lastFailure = text
		if single then
			state.message = text
		end
	end

	local function succeedItem(name: string, action: string)
		counts.ok += 1
		if action == "uninstall" then
			counts.uninstalled += 1
		end
		if single then
			if action == "takeover" then
				state.message = "已接管并启用技能：" .. name
			elseif action == "uninstall" then
				state.message = "已卸载已安装副本：" .. name
			else
				state.message = (if wantEnable then "已启用技能：" else "已停用技能：") .. name
			end
		end
	end

	nextItem = function()
		index += 1
		while index <= #items do
			local item = items[index]
			local name = item.name
			if item.action == "blocked" then
				counts.skipped += 1
				if single then
					local st = statuses[name] or "unknown"
					state.message = "无法" .. verb .. " " .. name .. "：" .. enable.statusLabel(st)
				end
				index += 1
			elseif item.action == "noop" then
				counts.ok += 1
				if single then
					state.message = (if wantEnable then "已启用技能：" else "已停用技能：") .. name
				end
				index += 1
			else
				local action = item.action
				local oldStatus = statuses[name] or "unknown"
				local dest = root .. "/" .. name
				local allNames = builtinNames(state)

				local function recheck()
					probeLinks(root, allNames, function(probeOk, links, perr)
						if not probeOk or not links then
							failItem(name, perr or "探测失败")
							if single then
								finish()
							else
								nextItem()
							end
							return
						end
						probeAltOccupied(altRoots, allNames, function(altOk, altLinks, altErr)
							if not altOk or not altLinks then
								failItem(name, altErr or "探测失败")
								if single then
									finish()
								else
									nextItem()
								end
								return
							end
							local kvNow = readSkillsKV()
							local newStatuses, cerr = computeStatuses(root, altRoots, allNames, links, kvNow, altLinks)
							if not newStatuses then
								failItem(name, cerr or "状态计算失败")
								if single then
									finish()
								else
									nextItem()
								end
								return
							end
							local actual = newStatuses[name]
							local desired = if wantEnable then "enabled" else "absent"
							-- 无论成功失败都记录探测到的真实状态（例如 stale 替换中途失败后目标可能已消失）
							state.skillStatus = newStatuses
							if actual == desired then
								writeSkillsKV(reconcileKV(kvNow, newStatuses, links, allNames))
								succeedItem(name, action)
							else
								-- 失败不写 KV，保留真实探测状态供下一次操作判定
								failItem(name, enable.statusLabel(actual))
							end
							if single then
								finish()
							else
								nextItem()
							end
						end)
					end)
				end

				local function afterStep(okStep: boolean, reason: string?)
					if not okStep then
						failItem(name, reason or "操作失败")
						if single then
							finish()
						else
							nextItem()
						end
						return
					end
					recheck()
				end

				if (action == "create" or action == "replace" or action == "takeover") and not sourceExists(name) then
					afterStep(false, "vendor 源不存在：" .. skillSource(name))
					return
				end
				if action == "create" then
					local okMk, errMk = ensureTargetRoot(root)
					if not okMk then
						afterStep(false, errMk)
						return
					end
					createLink(dest, skillSource(name), afterStep)
					return
				elseif action == "remove" then
					local expected = if oldStatus == "stale" then readSkillsKV().links[name] else skillSource(name)
					if not expected or expected == "" then
						afterStep(false, "找不到登记的托管源")
						return
					end
					deleteLink(dest, expected, afterStep)
					return
				elseif action == "replace" then
					local oldSource = readSkillsKV().links[name]
					if not oldSource or oldSource == "" then
						afterStep(false, "找不到登记的旧托管源")
						return
					end
					deleteLink(dest, oldSource, function(delOk, delErr)
						if not delOk then
							afterStep(false, delErr)
							return
						end
						local okMk, errMk = ensureTargetRoot(root)
						if not okMk then
							afterStep(false, errMk)
							return
						end
						createLink(dest, skillSource(name), afterStep)
					end)
					return
				elseif action == "takeover" then
					local paths = { dest }
					for _, altRoot in ipairs(altRoots) do
						table.insert(paths, altRoot .. "/" .. name)
					end
					removeSkillPaths(paths, function(remOk, remErr)
						if not remOk then
							afterStep(false, "卸载冲突失败：" .. (remErr or "删除失败"))
							return
						end
						local okMk, errMk = ensureTargetRoot(root)
						if not okMk then
							afterStep(false, errMk)
							return
						end
						createLink(dest, skillSource(name), afterStep)
					end)
					return
				elseif action == "uninstall" then
					local paths = { dest }
					for _, altRoot in ipairs(altRoots) do
						table.insert(paths, altRoot .. "/" .. name)
					end
					removeSkillPaths(paths, afterStep)
					return
				end
				index += 1
			end
		end
		finish()
	end

	nextItem()
end

--- 查上游最新版本：逐套跑 gh release，结论写回对应包。
--- 只由显式刷新触发（打开视图不发请求），失败保留上一次的结果。
local function checkPacks(state: State, cx: BlockCx)
	local now = nowSec()
	if not now then
		state.message = "版本检查：拿不到时间，跳过"
		cx:render()
		return
	end
	if state.packsCheckedAt and now - state.packsCheckedAt < PACK_CHECK_SEC then
		state.message = string.format("版本检查：刚查过，%d 秒后再查", PACK_CHECK_SEC - (now - state.packsCheckedAt))
		cx:render()
		return
	end
	local checked = 0
	local remaining = 0
	state.message = "版本检查：进行中…"

	--- 每次查完一套就收敛一次；全部回来时把「检查中」换成结论。
	local function finish(id: string, tag: string?, commitDate: string?)
		for i, cur in ipairs(state.packs) do
			if cur.id == id then
				local failed = tag == nil
				local label = if failed then cur.checkedAt else fmtTime(nowSec())
				state.packs[i] = packs.withCheck(cur, tag, failed, label, commitDate)
			end
		end
		remaining -= 1
		if remaining > 0 then
			cx:render()
			return
		end
		local outdated, failedCount = 0, 0
		for _, cur in ipairs(state.packs) do
			if cur.status == "待更新" then
				outdated += 1
			elseif string.find(cur.status, "检查失败", 1, true) then
				failedCount += 1
			end
		end
		state.message = string.format("版本检查：已查 %d 套 · %d 套待更新", checked, outdated)
		if failedCount > 0 then
			state.message ..= string.format(" · %d 套检查失败", failedCount)
		end
		cx:render()
	end

	for _, ps in ipairs(state.packs) do
		if ps.builtin then
			continue
		end
		if not ps.installed then
			continue
		end
		checked += 1
		remaining += 1
		local id = ps.id
		local repo = ps.repo
		--- 查上游最新提交：只有拿到安装时间才比较，否则沿用 tag 结论。
		local function afterTag(tag: string?)
			if not tag then
				finish(id, nil, nil)
				return
			end
			local curState: packs.PackState? = nil
			for _, cur in ipairs(state.packs) do
				if cur.id == id then
					curState = cur
					break
				end
			end
			if not curState or not curState.installedAt then
				finish(id, tag, nil)
				return
			end
			tern.process.run({
				"gh", "api", "repos/" .. repo .. "/commits/HEAD", "--jq", ".commit.committer.date",
			}):next(function(result: any)
				local commitDate: string? = nil
				if result and result.status == 0 then
					local s = util.trim(tostring(result.stdout or ""))
					if s ~= "" then
						commitDate = s
					end
				end
				finish(id, tag, commitDate)
			end)
		end
		--- 先查 release；只打 tag 的仓库查不到 release，回退 tags。
		local function onTags(result: any)
			local tag: string? = nil
			if result and result.status == 0 then
				tag = packs.tagFromOutput(tostring(result.stdout or ""))
			end
			afterTag(tag)
		end
		tern.process.run({
			"gh", "api", "repos/" .. repo .. "/releases/latest", "--jq", ".tag_name",
		}):next(function(result: any)
			local tag: string? = nil
			if result and result.status == 0 then
				tag = packs.tagFromOutput(tostring(result.stdout or ""))
			end
			if tag then
				afterTag(tag)
				return
			end
			tern.process.run({
				"gh", "api", "repos/" .. repo .. "/tags", "--jq", ".[0].name",
			}):next(onTags)
		end)
	end
	-- 只在真的发出检查时开始计时：一套都没装就别浪费下一个五分钟。
	if checked > 0 then
		state.packsCheckedAt = now
	else
		state.message = "版本检查：没有已安装的技能包，没什么可查"
	end
	cx:render()
end

--- 面板内更新外部技能包：按包定义的 argv 序列依次执行，成功后重新探测本地状态。
local function updatePack(state: State, cx: BlockCx, id: string)
	if state.packUpdateBusy then
		state.message = "技能包更新：正在更新中，请稍后再试"
		cx:render()
		return
	end
	local pack = packs.byId(id)
	if not pack or pack.builtin or not pack.update then
		state.message = "这套技能包不支持面板内更新"
		cx:render()
		return
	end
	local cur: packs.PackState? = nil
	for _, p in ipairs(state.packs) do
		if p.id == id then
			cur = p
			break
		end
	end
	if not cur or not cur.installed then
		state.message = "技能包未安装，无法更新"
		cx:render()
		return
	end
	local argvList = pack.update
	state.packUpdateBusy = true
	state.message = "技能包更新：正在更新 " .. pack.title .. "…"
	cx:render()
	local index = 0
	local function runNext()
		index += 1
		local argv = argvList[index]
		if not argv then
			state.packUpdateBusy = false
			state.message = "已更新技能包：" .. pack.title
			state.packsCheckedAt = nil
			loadPacks(state, cx)
			cx:render()
			return
		end
		startProcess(argv, { timeout_ms = 120000 }, function(result, launchErr)
			if launchErr or result == nil or result.status ~= 0 then
				state.packUpdateBusy = false
				state.message = "技能包更新失败：" .. processReason(result, launchErr)
				cx:render()
				return
			end
			runNext()
		end)
	end
	runNext()
end

--- 拉取成功的 issue 缓存。拉取失败（多半是 GitHub 限流）时退到这里，
--- 免得面板变成空白 —— 用户刚才还看得到数据。
local ISSUES_CACHE_KEY = "issues_cache"

local function applyCachedIssues(state: State, repo: string): boolean
	local ok, value = pcall(tern.kv.get, ISSUES_CACHE_KEY)
	return ok and boardstate.applyCache(state, repo, value)
end

--- 写成功快照。同一仓库里，完成时刻或起步时刻更早的快照不能覆盖更新缓存。
local function writeIssuesCache(repo: string, issues: { any }, fetchedAtSec: number, startedAtSec: number?)
	local ok, current = pcall(tern.kv.get, ISSUES_CACHE_KEY)
	local record = boardstate.cacheRecord(repo, issues, fetchedAtSec, startedAtSec, if ok then current else nil)
	if record then
		pcall(tern.kv.set, ISSUES_CACHE_KEY, record)
	end
end

--- 真正拉 issue 的那一步。
local fetchIssues: (State, BlockCx, string, number) -> ()
local fetchClosedPage: (State, BlockCx, string, boolean, number, { any }?) -> ()

--- 从 git remote 推断 owner/repo。
--- 失败时把原因带回去：只回 nil，用户看到的永远是「没识别到」，不知道卡在哪。
local function inferRepo(cx: BlockCx, cb: (string?, string?) -> ())
	local cwd = cx.cwd
	if not cwd or cwd == "" then
		cb(nil, "宿主没给工作目录")
		return
	end
	tern.process.run({ "git", "-C", cwd, "remote", "get-url", "origin" }):next(function(result: any, _err: any, _cx: any)
		if result == nil then
			cb(nil, "git 没跑起来（命令本身失败）")
			return
		end
		if result.status ~= 0 then
			local err = util.trim(tostring(result.stderr or ""))
			-- 不传退出码：gh 的 4（未登录）对 git 没有这个含义。
			local f = errors.classify(err, nil)
			local why = if f.kind == "unknown" then err:sub(1, 90) else f.label
			cb(nil, "git 拿不到 remote：" .. why)
			return
		end
		local url = tostring(result.stdout or "")
		local repo = util.parseRemoteUrl(url)
		if not repo then
			cb(nil, "这条 remote 解析不出 owner/repo：" .. url:sub(1, 60))
			return
		end
		cb(repo, nil)
	end)
end

--- 把 gh 的 JSON 输出解码成表。解码失败返回 nil。
local function decodeJson(text: string): { any }?
	-- 取属性也要包进 pcall：tern.json 不存在时 `tern.json.decode` 本身就抛，
	-- 那样会把整个拉取流程带崩，而不是走「解析失败」这条正常退路。
	local ok, value = pcall(function()
		return tern.json.decode(text)
	end)
	if not ok or type(value) ~= "table" then
		return nil
	end
	return value
end

--- 读一次 GitHub 配额。rate_limit 端点不消耗配额，读它不花钱。
--- 读不到就留 nil（界面写「未知」），不拿 0 冒充「真的一滴都没有」。
local function loadQuota(state: State, cx: BlockCx)
	tern.process.run({ "gh", "api", "rate_limit" }):next(function(result: any, _err: any, _cx: any)
		if result ~= nil and result.status == 0 then
			state.quota = quota.parse(decodeJson(tostring(result.stdout or "")))
		end
		cx:render()
	end)
end

--- 记住仓库根：提示词里指文档路径要用真正的根，本地后端的扫描也以它为界。
--- 面板所在目录可能只是仓库里的一层。
local function resolveRoot(state: State, cx: BlockCx, repo: string)
	local cwd = cx.cwd
	if not cwd or cwd == "" then
		return
	end
	tern.process.run({ "git", "-C", cwd, "rev-parse", "--show-toplevel" }):next(function(result: any)
		if result and result.status == 0 then
			local root = util.trim(tostring(result.stdout or ""))
			if root ~= "" and state.backend == "github" and state.repo == repo then
				state.root = root
			end
		end
	end)
end

--- 拉任务板：先判后端，再按后端取数据。
---
--- 后端由目标仓库的跟踪器约定文件决定（ADR-0003），面板不持有选择：
---   GitHub  → `gh api graphql` 游标分页
---   本地 md → 扫 `.scratch/<工作单元>/`，一次读进内存
--- 判不出来就落到 setup 卡，说清卡在哪一步。
local function loadBoard(state: State, cx: BlockCx, force: boolean?)
	-- 新一轮拉取：旧的在途回调随后都会被世代号丢弃，不能靠 loading 挡住。
	state.boardGen += 1
	local gen = state.boardGen
	state.closedLoading = false
	-- 记下发出时刻：自动刷新用它节流。放在所有早退之前，
	-- 否则「识别不到仓库」这种稳态会让节流永远不生效。
	state.lastLoadAt = nowSec()
	state.loading = true

	local function dropBoardOverlay()
		if state.overlay and (state.overlay.kind == "board-ticket" or state.overlay.kind == "board-map") then
			state.overlay = nil
			state.pending = nil
		end
	end

	--- 清空当前仓库的数据，用于判不出后端 / 识别不到仓库。
	local function clearBoard(reason: string?)
		dropBoardOverlay()
		state.loading = false
		state.repo = nil
		state.repoManual = false
		state.backend = nil
		state.backendSource = nil
		state.backendReason = reason
		state.localRoot = nil
		state.scanErrors = {}
		state.tickets = {}
		state.maps = {}
		state.openIssues = {}
		state.closedIssues = {}
		state.closedCursor = nil
		state.closedSortNewest = nil
		state.closedHasNext = false
		state.closedLoading = false
		state.ticket = nil
		clearTicketDetail(state)
		state.mapSel = nil
		state.ticketSel = nil
		state.boardSel = nil
		state.setupHint = reason or "当前目录没识别到 git remote"
		state.fetchedAtSec = nil
		state.legacyFetchedAt = nil
		state.message = nil
		cx:render()
	end

	--- 换数据源时把上一个仓库的显示状态清掉，别让旧票挂在新仓库名下。
	local function clearRows()
		dropBoardOverlay()
		state.scanErrors = {}
		state.tickets = {}
		state.maps = {}
		state.openIssues = {}
		state.closedIssues = {}
		state.closedCursor = nil
		state.closedSortNewest = nil
		state.closedHasNext = false
		state.closedLoading = false
		state.ticket = nil
		clearTicketDetail(state)
		state.mapSel = nil
		state.ticketSel = nil
		state.boardSel = nil
		state.fetchedAtSec = nil
		state.legacyFetchedAt = nil
	end

	--- 开始拉某个 GitHub 仓库。manual=true 表示来自「换仓库」。
	local function beginGithub(repo: string, manual: boolean)
		if gen ~= state.boardGen then
			return
		end
		state.setupHint = nil
		state.backend = "github"
		state.localRoot = nil
		if state.repo ~= repo then
			clearRows()
		end
		state.repo = repo
		state.repoManual = manual
		local now = nowSec()
		if not force and now and state.cooldownUntil and now < state.cooldownUntil and state.cooldownRepo == repo then
			state.loading = false
			state.message = string.format("上次拉取失败，%d 秒后再试", state.cooldownUntil - now)
			cx:render()
			return
		end
		fetchIssues(state, cx, repo, gen)
		resolveRoot(state, cx, repo)
	end

	--- 本地 markdown 后端：一次扫描 → 内存快照，不再读盘。
	local function beginLocal(root: string)
		if gen ~= state.boardGen then
			return
		end
		state.setupHint = nil
		state.repo = nil
		state.repoManual = false
		state.backend = "local"
		state.localRoot = root
		state.root = root
		local openOverlay = if state.overlay and (state.overlay.kind == "board-ticket" or state.overlay.kind == "board-map")
			then { kind = state.overlay.kind, id = state.overlay.id }
			else nil
		clearRows()
		local scan = localtracker.scan(root)
		state.maps = scan.maps
		state.tickets = scan.tickets
		state.scanErrors = scan.errors
		if openOverlay then
			if openOverlay.kind == "board-map" then
				for _, m in ipairs(state.maps) do
					if m.id == openOverlay.id then
						state.mapSel = m.id
						state.ticketSel = nil
						state.boardSel = m.id
						state.overlay = { kind = "board-map", id = m.id }
						break
					end
				end
			else
				local found: tracker.Ticket? = nil
				for _, t in ipairs(state.tickets) do
					if t.id == openOverlay.id then
						found = t
						break
					end
				end
				if not found then
					for _, m in ipairs(state.maps) do
						for _, t in ipairs(m.tickets) do
							if t.id == openOverlay.id then
								found = t
								break
							end
						end
						if found then
							break
						end
					end
				end
				if found then
					state.ticketSel = found.id
					state.ticket = found
					state.boardSel = found.id
					state.overlay = { kind = "board-ticket", id = found.id }
				end
			end
		end
		state.loading = false
		state.fetchedAtSec = nowSec()
		state.legacyFetchedAt = nil
		-- 读不动的文件由任务板常驻列出，这里不再另发一条只闪一次的提示。
		if #scan.errors == 0 and #state.tickets == 0 and #state.maps == 0 then
			state.message = "这个 .scratch 目录里还没有地图与票"
		end
		cx:render()
	end

	--- 手动指定的仓库：只在本窗口、且只在 GitHub 后端下生效。
	--- 后端本身由仓库契约决定，手动选择改不了它（ADR-0003）——
	--- 否则本地 markdown 仓库会被一条存过的 owner/repo 顶成 GitHub 后端。
	local manualRepo: string? = nil
	do
		local ok, value = pcall(tern.kv.get, REPO_KEY)
		if ok and type(value) == "table" and value.pane == cx.pane
			and type(value.repo) == "string" and value.repo ~= "" then
			manualRepo = value.repo
		end
	end

	-- 判后端的依据：仓库根、origin、约定文件、.scratch 目录。
	local cwd = cx.cwd
	if not cwd or cwd == "" then
		clearBoard("宿主没给工作目录")
		return
	end
	tern.process.run({ "git", "-C", cwd, "rev-parse", "--show-toplevel" }):next(function(result: any)
		if gen ~= state.boardGen then
			return
		end
		local root = cwd
		if result and result.status == 0 then
			local top = util.trim(tostring(result.stdout or ""))
			if top ~= "" then
				root = top
			end
		end
		state.root = root
		tern.process.run({ "git", "-C", root, "remote", "get-url", "origin" }):next(function(remote: any)
			if gen ~= state.boardGen then
				return
			end
			local originUrl: string? = nil
			if remote and remote.status == 0 then
				local url = util.trim(tostring(remote.stdout or ""))
				if url ~= "" then
					originUrl = url
				end
			end
			local contractText: string? = nil
			local okRead, text = pcall(tern.fs.read, root .. "/" .. backend.CONTRACT_PATH)
			if okRead and type(text) == "string" then
				contractText = text
			end
			local okScratch, hasScratch = pcall(tern.fs.exists, root .. "/" .. localtracker.SCRATCH)
			local decision = backend.decide({
				contractText = contractText,
				originUrl = originUrl,
				hasScratch = okScratch and hasScratch == true,
			})
			if decision.backend == "local" then
				state.backendSource = decision.source
				state.backendReason = decision.reason
				beginLocal(root)
				return
			end
			if decision.backend == "github" then
				if manualRepo then
					state.backendSource = "manual"
					state.backendReason = "按手动指定的仓库"
					beginGithub(manualRepo, true)
					return
				end
				local repo = util.parseRemoteUrl(originUrl or "")
				if not repo then
					clearBoard("按 GitHub 后端处理，但这条 remote 解析不出 owner/repo：" .. (originUrl or "（没有 origin）"))
					return
				end
				state.backendSource = decision.source
				state.backendReason = decision.reason
				beginGithub(repo, false)
				return
			end
			clearBoard(decision.reason)
		end)
	end)
end

--- 已关票累积上限。
local CLOSED_CAP = 500

--- GraphQL 查询：每页 50，排序方向由上游执行。states 只取 OPEN/CLOSED 两个字面量，
--- 免得往 gh 传数组参数。after 省略时就是第一页。
local function graphqlQuery(stateName: string): string
	return table.concat({
		"query($owner:String!,$name:String!,$direction:OrderDirection!,$after:String){",
		"repository(owner:$owner,name:$name){issues(first:", tostring(tracker.PAGE_SIZE),
		",states:", stateName, ",after:$after,orderBy:{field:CREATED_AT,direction:$direction}){",
		"pageInfo{hasNextPage endCursor}",
		"nodes{number title state url createdAt updatedAt stateReason",
		" author{login} milestone{title}",
		" labels(first:50){nodes{name color}}",
		" assignees(first:10){nodes{login}} parent{number}",
		" blockedBy(first:50){nodes{number}}}",
		"}}}",
	})
end

local function graphqlArgv(repo: string, stateName: string, direction: string, after: string?): { string }?
	local owner, name = string.match(repo, "^([^/]+)/(.+)$")
	if not owner or not name then
		return nil
	end
	local argv = {
		"gh", "api", "graphql",
		"-f", "query=" .. graphqlQuery(stateName),
		"-F", "owner=" .. owner,
		"-F", "name=" .. name,
		"-F", "direction=" .. direction,
	}
	if after and after ~= "" then
		table.insert(argv, "-f")
		table.insert(argv, "after=" .. after)
	end
	return argv
end

--- 从 gh 结果里取一页；失败返回 nil。
local function readPage(result: any): { issues: { any }, hasNextPage: boolean, endCursor: string? }?
	if result == nil or result.status ~= 0 then
		return nil
	end
	local payload = decodeJson(tostring(result.stdout or ""))
	if not payload then
		return nil
	end
	return tracker.parseIssuePage(payload)
end

local function mergeBoardIssues(state: State): { any }
	return boardstate.mergeIssues(state.openIssues, state.closedIssues)
end

--- 用当前 open/closed 原始票重建显示数据。
local function rebuildBoard(state: State)
	local built = boardstate.build(state.openIssues, state.closedIssues)
	state.tickets = built.tickets
	state.maps = built.maps
end

--- 失败时退到缓存或保留当前仓库已有的快照。返回是否仍有数据可显示。
local function fallbackBoard(state: State, cx: BlockCx, repo: string): boolean
	local applied = applyCachedIssues(state, repo)
	if applied then
		reconcileBoardDetail(state, cx, repo, true)
	end
	return applied or boardstate.hasData(state, repo)
end

--- 拉取失败：保留已看到的数据，冷却，必要时退到缓存。
local function failLoad(state: State, cx: BlockCx, repo: string, message: string)
	state.loading = false
	state.closedLoading = false
	local now = nowSec()
	if now then
		state.cooldownUntil = now + COOLDOWN_SEC
		state.cooldownRepo = repo
	end
	local kept = fallbackBoard(state, cx, repo)
	local time = if kept then fetchedLabel(state) else nil
	state.message = message
		.. (if kept then "（显示上次拉到的数据" .. (if time then "，" .. time else "") .. "）" else "")
	cx:render()
end

--- 已关票一页：reset 时成功后才替换，失败保留旧内容；否则续拉下一页。
--- 每次 reset 递增世代号：在途的续拉/旧刷新回调随后会被丢弃。
fetchClosedPage = function(state: State, cx: BlockCx, repo: string, reset: boolean, gen: number, nextOpen: { any }?)
	if not reset and state.closedLoading then
		return
	end
	local plan = boardstate.closedPlan(reset, state.closedSortNewest, state.closedCursor, state.closedHasNext)
	if plan == nil then
		return
	end
	local pageReset = plan.reset
	if pageReset then
		state.boardGen += 1
		gen = state.boardGen
	end
	local argv = graphqlArgv(repo, "CLOSED", plan.direction, plan.cursor)
	if not argv then
		state.loading = false
		state.message = "仓库名解析失败：" .. repo
		cx:render()
		return
	end
	state.closedLoading = true
	tern.process.run(argv):next(function(result: any)
		if gen ~= state.boardGen then
			return
		end
		state.closedLoading = false
		local page = readPage(result)
		if not page then
			state.loading = false
			state.message = "已关票拉取失败：" .. errors.describe(errors.fromRun(result))
			if pageReset then
				local cleared = state.closedSortNewest ~= boardstate.QUERY_NEWEST
				if cleared then
					-- 旧页属于旧方向，失败后不能继续挂在当前排序里。
					state.closedIssues = {}
					state.closedHasNext = false
					state.closedCursor = nil
					state.closedSortNewest = nil
					rebuildBoard(state)
					reconcileBoardDetail(state, cx, repo, true)
				end
				local kept = fallbackBoard(state, cx, repo)
				if not kept and nextOpen then
					state.openIssues = nextOpen
					rebuildBoard(state)
					reconcileBoardDetail(state, cx, repo, true)
				end
				if kept then
					local time = fetchedLabel(state)
					state.message = state.message
						.. "（显示上次拉到的数据" .. (if time then "，" .. time else "") .. "）"
				end
			end
			cx:render()
			return
		end
		if pageReset and nextOpen then
			state.openIssues = nextOpen
		end
		local merged = boardstate.mergeClosedPage(
			pageReset,
			state.closedIssues,
			page.issues,
			page.hasNextPage,
			page.endCursor,
			CLOSED_CAP
		)
		state.closedIssues = merged.issues
		state.closedCursor = merged.cursor
		state.closedSortNewest = if pageReset then boardstate.QUERY_NEWEST else (state.closedSortNewest == true)
		state.closedHasNext = merged.hasNext
		state.loading = false
		rebuildBoard(state)
		reconcileBoardDetail(state, cx, repo, pageReset)
		if #state.tickets == 0 then
			state.message = "这个仓库还没有 issue"
		end
		-- 缓存带着时刻：拉取失败退到缓存时，接收方能判断这份数据是不是过期的。
		-- 只有整轮刷新（带 nextOpen 的 reset）才推进数据时刻并重写共享缓存；
		-- 加载更多与仅重拉已关页只改内存快照，旧 open 集合不能覆盖其他窗口的新缓存。
		local fullRefresh = pageReset and nextOpen ~= nil
		local now = nowSec()
		if fullRefresh then
			state.cooldownUntil = nil
			state.cooldownRepo = nil
			if state.message == "正在全量刷新…" then
				state.message = "已全量刷新"
			end
			if now then
				state.fetchedAtSec = now
				state.legacyFetchedAt = nil
				writeIssuesCache(repo, mergeBoardIssues(state), now, state.lastLoadAt)
			end
		end
		-- 顺带读一次配额：端点不花钱，读数给底部状态行用。
		-- 只在整轮刷新读一次：续拉下一页不必再读。
		if pageReset then
			loadQuota(state, cx)
		end
		cx:render()
	end)
end

--- 刷新：open 全量翻页（前沿判定必须看到每张 OPEN 阻塞票），再拉已关首屏一页。
fetchIssues = function(state: State, cx: BlockCx, repo: string, gen: number)
	local acc: { any } = {}
	local direction = tracker.orderDirection(boardstate.QUERY_NEWEST)

	local step: (string?) -> ()
	step = function(after: string?)
		local argv = graphqlArgv(repo, "OPEN", direction, after)
		if not argv then
			failLoad(state, cx, repo, "仓库名解析失败：" .. repo)
			return
		end
		tern.process.run(argv):next(function(result: any)
			if gen ~= state.boardGen then
				return
			end
			local page = readPage(result)
			if not page then
				failLoad(state, cx, repo, "gh 拉取失败：" .. errors.describe(errors.fromRun(result)))
				return
			end
			acc = tracker.mergeIssues(acc, page.issues)
			-- 上游说有下一页且给了游标就继续；游标缺失时收尾，避免死循环。
			if page.hasNextPage and page.endCursor then
				step(page.endCursor)
				return
			end
			fetchClosedPage(state, cx, repo, true, gen, acc)
		end)
	end
	step(nil)
end

--- 写一条给窗口半边的指令。
---
--- seq 必须全局单调递增并持久化：窗口半边启动时会把 kv 里已有的 action.seq 当作"已处理"，
--- 若新请求的 seq 不比它大，请求会被静默丢弃。所以序号要同时越过
--- 计数器与现存 action 的 seq（两者可能不同步——计数器是新的，action 是旧的）。
local function nextSeq(): number
	local last = 0
	local ok, value = pcall(tern.kv.get, SEQ_KEY)
	if ok and type(value) == "number" then
		last = value
	end
	local okAction, action = pcall(tern.kv.get, ACTION_KEY)
	if okAction and type(action) == "table" and type(action.seq) == "number" and action.seq > last then
		last = action.seq
	end
	local seq = last + 1
	tern.kv.set(SEQ_KEY, seq)
	return seq
end

local function sendAction(
	state: State,
	cx: BlockCx,
	kind: string,
	body: string,
	name: string,
	extra: { [string]: any }?
): number
	local seq = nextSeq()
	local action: { [string]: any } = {
		seq = seq,
		kind = kind,
		pane = cx.pane,
		body = body,
		name = name,
	}
	if extra then
		for k, v in pairs(extra) do
			action[k] = v
		end
	end
	tern.kv.set(ACTION_KEY, action)
	return seq
end

board_ui.configure({ sendAction = sendAction })

--- 让窗口半边弹输入框问仓库名。当前目录不是 git 仓库、或用户想换仓库时用。
--- 本地 markdown 后端下换仓库没有意义（换的是 GitHub 的 owner/repo），直接说清。
local function pickRepo(state: State, cx: BlockCx)
	if state.backend == "local" then
		state.message = "当前是本地 markdown 后端，没有 owner/repo 可换"
		return
	end
	tern.kv.set(ACTION_KEY, {
		seq = nextSeq(),
		kind = "pick-repo",
		pane = cx.pane,
		body = state.repo or "",
		name = "仓库",
	})
end

--- 注入回执看门狗：窗口半边没起来（最典型是热重载读到了半成品文件）时，
--- 提示会永远停在「填入中」，用户只会觉得按钮坏了。几秒没回执就换成排障提示。
--- 宿主半边不保证有 tern.timer：拿不到就跳过，不能因此报错。
local function watchInjection(state: State, cx: BlockCx, seq: number, name: string)
	local ok, timer = pcall(function()
		return tern.timer
	end)
	if not ok or type(timer) ~= "function" then
		return
	end
	pcall(timer, 4000, function()
		-- 不清 pendingSeq：窗口半边可能只是慢（热重载、机器忙），
		-- 迟到的回执还要靠它认领，否则会把「已填入」判成失败。
		if state.pendingSeq ~= seq then
			return
		end
		state.message = "还没回执：" .. name .. " —— 窗口半边可能没起来：跑 tern plugin reload 后重开面板；正文可能已经填进输入框"
		pcall(function()
			cx:render()
		end)
	end)
end

--- 把一段文本填进邻近 agent 的输入框（真正执行在窗口半边），不提交。
--- 用户看过、补完自己的内容再按回车。
---
--- 宿主不能自己下"成功"的结论：填入可能失败（没 agent、写不进去）。
--- 所以这里只标"填入中"，等窗口半边把结果写回 INJECT_RESULT_KEY 再改口。
local function inject(state: State, cx: BlockCx, body: string, name: string)
	if body == "" then
		state.message = "没有正文，不注入"
		return
	end
	local seq = sendAction(state, cx, "inject", body, name)
	state.pendingSeq = seq
	state.pendingKind = "inject"
	state.message = "填入中：" .. name
	watchInjection(state, cx, seq, name)
end

--- 点按钮先摊开模板，由用户按「注入」确认；单行技能命令没有正文可看，直接投递。
local function requestInject(state: State, cx: BlockCx, body: string, name: string, note: string?)
	if body == "" then
		state.message = "没有正文，不注入"
		return
	end
	if not string.find(body, "\n", 1, true) then
		inject(state, cx, body, name)
		return
	end
	state.overlay = nil
	state.pending = { name = name, body = body, note = note }
	state.message = nil
end

--- 读窗口半边写回的结果，更新提示。
--- 结果里的 seq 与请求的 seq 对得上才算这次请求的结论。
local function readResult(state: State)
	local ok, value = pcall(tern.kv.get, INJECT_RESULT_KEY)
	if not ok or type(value) ~= "table" then
		return
	end
	local seq = value.seq
	if type(seq) ~= "number" or seq ~= state.pendingSeq then
		return
	end
	state.pendingSeq = nil
	local ok2 = value.ok == true
	local kind = state.pendingKind
	local verb = if kind == "open-doc"
		then "打开文档"
		elseif kind == "new-session" then "新建会话"
		elseif kind == "ask" then "发送"
		else "填入"
	state.pendingKind = nil
	local errorText = tostring(value.error or "")
	if ok2 and value.queued == true then
		state.message = "已排队：" .. tostring(value.name or "")
	elseif ok2 then
		state.message = (if verb == "打开文档" then "已打开文档：" else "已" .. verb .. "：") .. tostring(value.name or "")
	elseif string.find(errorText, "复制", 1, true) then
		state.message = "未" .. verb .. "：" .. tostring(value.name or "") .. "；正文已复制到剪贴板"
	else
		state.message = verb .. "失败：" .. tostring(value.name or "") .. " —— " .. errorText
	end
	if state.workspace == "prompts" or state.workspace == "terms" then
		state.knowledge.message = state.message
	end
end

local function truncateTitle(s: string, maxChars: number): string
	local out: { string } = {}
	local count = 0
	local truncated = false
	for _, code in utf8.codes(s) do
		if count >= maxChars then
			truncated = true
			break
		end
		count += 1
		table.insert(out, utf8.char(code))
	end
	return table.concat(out) .. (if truncated then "…" else "")
end

local function findTicket(state: State, id: string): tracker.Ticket?
	for _, t in ipairs(state.tickets) do
		if t.id == id then
			return t
		end
	end
	for _, m in ipairs(state.maps) do
		for _, t in ipairs(m.tickets) do
			if t.id == id then
				return t
			end
		end
	end
	return nil
end

local function ticketCommandFor(state: State, t: tracker.Ticket, tpl: action_templates.Template): string
	return commands.buildTicketCommand({
		url = t.url,
		title = t.title,
		number = t.number,
		path = t.path,
		backend = state.backend,
	}, tpl)
end

local function activateTicketTemplate(state: State, cx: BlockCx, t: tracker.Ticket, tplId: string)
	local tpl = action_templates.byId(tplId)
	if not tpl then
		return
	end
	inject(state, cx, ticketCommandFor(state, t, tpl), t.title)
end

local function startNewSession(state: State, cx: BlockCx, t: tracker.Ticket)
	local tpl = action_templates.byTicketType(t.type)
	if not tpl then
		state.message = "这张票没有类型，没有对应模板"
		return
	end
	local body = ticketCommandFor(state, t, tpl)
	local prefix = if state.backend == "local" then "票 " .. t.id else "票 #" .. tostring(t.number)
	local name = prefix .. " " .. truncateTitle(t.title, 24)
	local seq = sendAction(state, cx, "new-session", body, name, { cwd = state.root or cx.cwd or "" })
	state.pendingSeq = seq
	state.pendingKind = "new-session"
	state.message = "正在新建会话：" .. name
	watchInjection(state, cx, seq, name)
end

knowledge.configure({ sendAction = sendAction, readResult = readResult })

--- 票的动作按钮：按票类型给出。
--- 顶部工具条：三层，按「我在哪」→「能做什么」→「工具」排列，视图与动作分开。
---
--- 层 1：视图导航（页级 tabs，当前视图高亮）。
--- 层 2：仓库级动作（新增需求、前端、提 BUG、体检、收尾、总览）+ 当前视图的主动作。
--- 层 3：工具（刷新、换仓库、排序、实验技能开关），只在相关视图出现。
--- 任何宽度下都要换行而不是裁掉按钮；每层单独换行，层与层的语义不会混。
type ToolButton = {
	label: string,
	icon: string,
	variant: string?,
	tone: string?,
	key: string?,
	click: string,
	title: string?,
}

--- 一行动作按钮：按实际宽度折行；窄面板只留图标，文字放进 title。
local function buttonNodes(buttons: { ToolButton }, cols: number): { Node }
	local iconOnly = cols < 56
	local nodes: { Node } = {}
	for _, b in ipairs(buttons) do
		local props: { [string]: any } = {
			icon = b.icon,
			size = "sm",
			actions = { click = b.click },
		}
		if b.variant then
			props.variant = b.variant
		end
		if b.tone then
			props.tone = b.tone
		end
		if b.key then
			props.key = b.key
		end
		if iconOnly then
			props.title = b.label
			table.insert(nodes, ui.button("", props))
		else
			if b.title then
				props.title = b.title
			end
			table.insert(nodes, ui.button(b.label, props))
		end
	end
	return nodes
end

--- 视图导航：页级切换用 tabs，动作按钮只放动作。
local function viewTabs(state: State): Node
	return ui.node("tabs", {
		key = "views",
		variant = "underline",
		active = state.view,
		items = {
			{ id = "skills", label = { ui.span("技能"), ui.span(" " .. tostring(#state.skills), "muted") } },
			{ id = "board", label = { ui.span("任务板"), ui.span(" " .. tostring(#state.tickets), "muted") } },
			{ id = "packs", label = { ui.span("技能包"), ui.span(" " .. tostring(#state.packs), "muted") } },
		},
	})
end

--- 状态按钮的颜色：失败红、过期黄、有提示 accent，其余 muted。
local function statusTone(state: State): string
	local msg = state.message or ""
	if string.find(msg, "失败", 1, true) or string.find(msg, "没取到", 1, true) then
		return "error"
	end
	local now = nowSec()
	if now and state.fetchedAtSec and util.isStale(now, state.fetchedAtSec, STALE_SEC) then
		return "warning"
	end
	if msg ~= "" then
		return "accent"
	end
	return "muted"
end

--- 底部动作条：所有功能按钮排成一条列表，按面板宽度折行，固定在 dock。
--- 颜色保留分类语义：accent 主操作、success 新建、warning 维护、info 分析、muted 工具。
local function actionBar(state: State, cx: BlockCx): Node
	local items: { ToolButton } = {}
	if state.view == "board" then
		table.insert(items, {
			label = "问下一步", icon = "send", variant = "primary", tone = "accent",
			click = "next-step", title = "让会话核事实并给建议",
		})
	end
	if state.view == "skills" then
		table.insert(items, {
			label = "注入技能", icon = "send", variant = "primary", tone = "accent",
			click = "inject-skill",
		})
	end
	for _, b in ipairs({
		{ label = "新增需求", icon = "plus", tone = "success", click = "new-demand", title = "建路线图或直接收敛规格" },
		{ label = "前端", icon = "sparkle", tone = "success", click = "frontend", title = "设计工作拆成三条路线" },
		{ label = "提 BUG", icon = "warning", tone = "success", click = "new-bug", title = "按 wayfinder 建 bug 票" },
		{ label = "体检", icon = "check", tone = "warning", click = "health-check", title = "把游离的开放票归位" },
		{ label = "收尾", icon = "pr", tone = "warning", click = "wrap-up", title = "这段工作工程化收口" },
		{ label = "总览", icon = "eye", tone = "info", click = "overview", title = "从全局视角重述蓝图与进度" },
	}) do
		table.insert(items, b)
	end

	-- 窗口半边写完注入结果后要戳宿主重画，戳的就是这个按钮的节点 id
	-- （区块.dock.actions.按钮 key）。没有 key 就没人能戳到它。
	-- GitHub 后端的刷新直接走强制全量刷新（忽略失败冷却、重拉并重写缓存）；
	-- 本地后端仍是重新扫描。
	local refreshClick = if state.backend == "github" then "force-reload" else "reload"
	local refreshTitle = if state.backend == "github"
		then "从 GitHub 全量重拉并重写缓存，忽略失败冷却"
		else nil
	table.insert(items, {
		label = "刷新", icon = "refresh", key = "refresh", tone = "muted",
		click = refreshClick, title = refreshTitle,
	})
	if state.backend ~= "local" then
		table.insert(items, { label = "换仓库", icon = "repo", tone = "muted", click = "pick-repo" })
		if state.repoManual then
			table.insert(items, { label = "重置仓库", icon = "back", tone = "muted", click = "reset-repo" })
		end
	end
	if state.view == "skills" then
		table.insert(items, {
			label = if state.showHidden then "隐藏实验技能" else "显示实验技能",
			icon = "eye",
			tone = "muted",
			click = "toggle-hidden",
		})
	end
	if state.scrollTop > 24 then
		table.insert(items, {
			label = "回到顶部", icon = "chev-up", key = "scroll-top", tone = "muted", click = "scroll-top",
		})
	end
	table.insert(items, {
		label = "状态", icon = "info", key = "status", tone = statusTone(state), click = "open-status",
		title = "数据时刻、配额与最近提示",
	})
	local rows: { Node } = {
		ui.node("row", { key = "actions", gap = "sm", wrap = true }, buttonNodes(items, cx.cols)),
	}
	-- 数据时刻与配额收进「状态」页；最近一条操作提示仍要在手边，否则注入失败会被藏起来。
	if state.message and state.message ~= "" then
		table.insert(rows, ui.text(ui.span(state.message, statusTone(state))))
	end
	return ui.col(rows)
end

--- 待确认的模板：抬到二级页里看全文，脚注上做决定。
local function pendingOverlay(state: State, cx: BlockCx): Node
	local p = state.pending
	if not p then
		return ui.col({})
	end
	local body: { Node } = {
		ui.text({ ui.span("动作：", "muted"), ui.span(p.name, "strong") }),
	}
	if p.note and p.note ~= "" then
		table.insert(body, ui.text(ui.span(p.note, "warning")))
	end
	table.insert(body, ui.md(p.body, { cwd = state.root or cx.cwd }))
	return overlayPage("detail", "send", "待注入确认", p.name, "lg", body, {
		ui.button("注入", {
			icon = "send",
			size = "sm",
			variant = "primary",
			tone = "accent",
			actions = { click = "inject-pending" },
		}),
		ui.button("发送", {
			icon = "send",
			size = "sm",
			tone = "info",
			actions = { click = "send-pending" },
		}),
		ui.button("复制正文", {
			icon = "copy",
			size = "sm",
			tone = "muted",
			actions = { click = "copy-preview" },
		}),
		closeButton(),
	})
end

--- 状态页：数据时刻、配额与最近提示。
local function statusOverlay(state: State): Node
	local body: { Node } = {}
	local at = fetchedLabel(state)
	local now = nowSec()
	local stale = if at and now and state.fetchedAtSec
		then util.isStale(now, state.fetchedAtSec, STALE_SEC)
		else false
	if at then
		table.insert(body, ui.text({
			ui.span("数据时刻：", "muted"),
			ui.span(at, if stale then "error" else "strong"),
			if stale then ui.span("  · 建议刷新", "error") else ui.span("", "muted"),
		}))
	else
		table.insert(body, ui.text(ui.span("数据时刻：尚未拉取", "muted")))
	end
	if state.backend ~= "local" then
		table.insert(body, ui.text({
			ui.span("GitHub 配额：", "muted"),
			ui.span(quota.describe(state.quota), "strong"),
		}))
	else
		table.insert(body, ui.text(ui.span("数据源：本地 markdown", "muted")))
	end
	local hint = board_ui.backendHint(state)
	if hint ~= "" then
		table.insert(body, ui.text(ui.span("后端依据：" .. hint, "muted")))
	end
	if state.message and state.message ~= "" then
		table.insert(body, ui.rule(ui.span("最近提示")))
		table.insert(body, ui.text(ui.span(state.message, statusTone(state))))
	else
		table.insert(body, ui.text(ui.span("最近提示：无", "muted")))
	end
	table.insert(body, ui.text(ui.span("点行看内容 · 点按钮操作", "muted")))
	return overlayPage("detail", "info", "面板状态", "数据与提示", "md", body, { closeButton() }, false)
end

--- 二次选择页：按钮后面还有一层选择的，都放这里，不在原页展开。
local function chooserOverlay(state: State): Node
	if state.overlay and state.overlay.kind == "frontend" then
		local cards = {
			{ title = "新建设计", click = "frontend-new", desc = "从 0 到 1 定视觉方向，写入 DESIGN.md" },
			{ title = "设计迭代", click = "frontend-iterate", desc = "改已有页面，先读 DESIGN.md，只更新变更 token" },
			{ title = "只解释术语", click = "frontend-explain", desc = "不读仓库、不改文件，把描述改写成准确需求" },
		}
		local body: { Node } = { ui.text(ui.span("按目标选一条路线；选完直接进入待注入确认。", "muted")) }
		for _, c in ipairs(cards) do
			table.insert(body, ui.card(ui.span(c.title, "strong"), {
				ui.text(ui.span(c.desc, "muted")),
				ui.row({
					ui.button("选这条", {
						icon = "send",
						size = "sm",
						variant = "primary",
						tone = "accent",
						actions = { click = c.click },
					}),
				}),
			}, { icon = "sparkle" }))
		end
		return overlayPage("detail", "sparkle", "前端 · 选一条路线", "二次选择", "md", body, {
			closeButton(),
		}, false)
	end

	local body: { Node } = { ui.text(ui.span("需求还没摸清就走路线图；已经明确就直接收敛规格。", "muted")) }
	for _, e in ipairs(action_templates.ENTRIES) do
		table.insert(body, ui.card(ui.span(e.title, "strong"), {
			ui.text(ui.span(e.hint, "muted")),
			ui.row({
				ui.button("选这条", {
					icon = if e.id == "explore" then "map" else "message",
					size = "sm",
					variant = "primary",
					tone = "accent",
					actions = { click = "new:" .. e.id },
				}),
			}),
		}, { icon = if e.id == "explore" then "map" else "message" }))
	end
	return overlayPage("detail", "plus", "新增需求 · 选一条路", "二次选择", "md", body, {
		closeButton(),
	}, false)
end

--- 当前要显示的二级页。pending 优先：点动作后先确认正文，再回到原页。
local function scrollMainToTop(cx: BlockCx, id: string?)
	if not id then
		return
	end
	pcall(function()
		cx:frame({ { "scroll", id, "start" } })
	end)
end

local function layerView(state: State, cx: BlockCx): Node?
	if state.pending then
		return ui.col({ pendingOverlay(state, cx) })
	end
	if not state.overlay then
		return nil
	end
	if state.overlay.kind == "skill" then
		return ui.col({ skill_overlay.view(state) })
	end
	if state.overlay.kind == "pack" then
		return ui.col({ pack_overlay.view(state) })
	end
	if state.overlay.kind == "status" then
		return ui.col({ statusOverlay(state) })
	end
	if state.overlay.kind == "board-ticket" then
		return ui.col({ board_ui.ticket(state, cx) })
	end
	if state.overlay.kind == "board-map" then
		return ui.col({ board_ui.map(state, cx) })
	end
	return ui.col({ chooserOverlay(state) })
end

local function closeOverlay(state: State)
	local kind = state.overlay and state.overlay.kind
	if kind == "board-ticket" or kind == "board-map" then
		state.overlay = nil
		state.pending = nil
		state.view = "board"
		state.ticket = nil
		state.mapSel = nil
		clearTicketDetail(state)
		return
	end
	state.overlay = nil
	state.pending = nil
end

local function openMapDetail(state: State, cx: BlockCx, id: string, m: tracker.Map)
	state.mapSel = id
	state.ticketSel = nil
	state.boardSel = id
	state.view = "board"
	state.overlay = { kind = "board-map", id = id }
	m.bodyError = nil
	if state.repo then
		board_ui.loadMapBody(state, cx, state.repo, m)
	end
end

local function openTicketDetail(state: State, cx: BlockCx, id: string, t: tracker.Ticket)
	state.ticketSel = id
	state.ticket = t
	state.boardSel = id
	state.view = "board"
	state.overlay = { kind = "board-ticket", id = id }
	clearTicketDetail(state)
	if state.backend == "github" then
		board_ui.loadTicketBody(state, cx, t)
	end
end

---------------------------------------------------------------- 块定义

--- 技能列表里当前选中的技能。
local function selectedSkill(state: State): skills.Skill?
	local flat = skill_load.flat(state)
	if #flat == 0 then
		return nil
	end
	for _, s in ipairs(flat) do
		if s.name == state.skillSel then
			return s
		end
	end
	return flat[1]
end

--- 任务板里当前选中的票（四组里任一）。
--- 选中一个技能并读出原文。
local function openSkill(state: State, name: string)
	local byName: { [string]: skills.Skill } = {}
	for _, s in ipairs(state.skills) do
		byName[s.name] = s
	end
	local s = byName[name]
	if not s then
		return
	end
	state.skillSel = name
	state.skillBody = skills.readDoc(s)
	state.overlay = { kind = "skill", name = name }
end

local function cancelAutoTimer(state: State)
	local handle = state.autoTimer
	state.autoTimer = nil
	if handle then
		pcall(function()
			handle:cancel()
		end)
	end
end

local autoRefreshTick: (State, BlockCx) -> ()

local function scheduleAutoRefresh(state: State, cx: BlockCx)
	cancelAutoTimer(state)
	local interval = readAutoRefreshSec()
	state.autoRefreshSec = interval
	local delay = autorefresh.waitSec({
		focused = state.autoFocused,
		onBoard = state.workspace == "board",
		intervalSec = interval,
		now = nowSec(),
		lastLoadAt = state.lastLoadAt,
		loading = state.loading,
		cooldownUntil = state.cooldownUntil,
		cooldownRepo = state.cooldownRepo,
		repo = state.repo,
	})
	if delay == nil then
		return
	end
	local ok, timer = pcall(function()
		return tern.timer
	end)
	if not ok or type(timer) ~= "function" then
		return
	end
	local scheduled, handle = pcall(timer, delay * 1000, function()
		state.autoTimer = nil
		autoRefreshTick(state, cx)
	end)
	if scheduled and handle then
		state.autoTimer = handle
	end
end

autoRefreshTick = function(state: State, cx: BlockCx)
	local interval = readAutoRefreshSec()
	state.autoRefreshSec = interval
	local delay = autorefresh.waitSec({
		focused = state.autoFocused,
		onBoard = state.workspace == "board",
		intervalSec = interval,
		now = nowSec(),
		lastLoadAt = state.lastLoadAt,
		loading = state.loading,
		cooldownUntil = state.cooldownUntil,
		cooldownRepo = state.cooldownRepo,
		repo = state.repo,
	})
	if delay == nil then
		return
	end
	if delay > 0 then
		scheduleAutoRefresh(state, cx)
		return
	end
	loadBoard(state, cx)
	scheduleAutoRefresh(state, cx)
end

-- ── 知识库的浮层与键盘 ─────────────────────────────────────────────
tern.block.define(BLOCK_ID, {
	init = function(cx: BlockCx, _args: { string }, saved: any): State
		local state = blank()
		local migrated, migrationErr = pcall(migrate.run)
		if not migrated then
			tern.log.warn("migrate", tostring(migrationErr))
		end
		state.lib = library.read()
		state.presets.prompt = catalog.load(kinds.PROMPT)
		state.presets.term = catalog.load(kinds.TERM)
		if type(saved) == "table" then
			state.view = if saved.view == "skills" or saved.view == "board" or saved.view == "packs" then saved.view else "skills"
			if saved.workspace == "skills" or saved.workspace == "prompts" or saved.workspace == "terms" or saved.workspace == "board" or saved.workspace == "packs" then
				state.workspace = saved.workspace
			end
			if type(saved.knowledge) == "table" then
				local k = saved.knowledge
				if type(k.categoryByKind) == "table" then
					for kind, category in pairs(k.categoryByKind) do
						if (kind == "prompt" or kind == "term") and type(category) == "string" and kinds.isCategory(kind, category) then
							state.knowledge.categoryByKind[kind] = category
						end
					end
				end
				if k.scope == "all" or k.scope == "preset" or k.scope == "custom" then
					state.knowledge.scope = k.scope
				end
				state.knowledge.showHidden = k.showHidden == true
				state.knowledge.sel = if type(k.sel) == "string" then k.sel else nil
				state.knowledge.query = field.new(if type(k.query) == "string" then k.query else "")
				state.knowledge.mode = "browse"
				state.knowledge.detail = k.mode == "detail" and state.knowledge.sel ~= nil
			end
			state.showHidden = saved.showHidden == true
			state.repo = if type(saved.repo) == "string" then saved.repo else nil
			state.skillSel = if type(saved.skillSel) == "string" then saved.skillSel else nil
			local savedFilter = boardfilter.normalize(saved.boardFilter)
			state.filterState = savedFilter.state
			state.filterQueue = savedFilter.queue
			state.filterLabels = savedFilter.labels
			if type(saved.sortNewest) == "boolean" then
				state.sortNewest = saved.sortNewest
			end
			-- 折叠态跨插件重载保留：init 拿到的 saved 就是上一版 state 的快照。
			if type(saved.folded) == "table" then
				for k, v in pairs(saved.folded) do
					if type(k) == "string" and type(v) == "boolean" then
						state.folded[k] = v
					end
				end
			end
		end
		skill_load.load(state, cx.cwd)
		loadPacks(state, cx)
		refreshSkillProbe(state, cx)
		loadBoard(state, cx)
		state.skillsVersion = state.skillVersion
		knowledge.writeSummary(state)
		if state.workspace == "prompts" or state.workspace == "terms" then
			state.knowledge.kind = if state.workspace == "terms" then kinds.TERM else kinds.PROMPT
		end
		return state
	end,

	title = function(state: State): string
		if state.workspace == "prompts" or state.workspace == "terms" then
			local kind = knowledge.kindOf(state)
			return string.format("matt工作台 · %s %d", if kind == kinds.TERM then "术语" else "提示词", #knowledge.all(state, kind))
		elseif state.workspace == "skills" then
			return string.format("matt工作台 · 技能 %d", #state.skills)
		elseif state.workspace == "board" then
			return string.format("matt工作台 · 前沿 %d", #tracker.computeFrontier(state.tickets))
		elseif state.workspace == "packs" then
			return string.format("matt工作台 · 技能包 %d", #state.packs)
		end
		return "matt工作台"
	end,

	view = function(state: State, cx: BlockCx): BlockView
		readResult(state)
		if state.workspace == "prompts" or state.workspace == "terms" then
			return {
				main = knowledge.view(state, cx),
				dock = knowledge.dock(state, cx),
				layer = knowledge.layer(state) or layerView(state, cx),
			}
		end
		if state.workspace ~= "board" and state.workspace ~= "packs" and state.workspace ~= "skills" then
			state.workspace = "skills"
		end
		if state.workspace == "skills" then
			state.view = "skills"
		elseif state.workspace == "packs" then
			state.view = "packs"
		elseif state.view == "skills" or state.view == "packs" then
			state.view = "board"
		end
		local body: Node
		if state.view == "skills" then
			body = skill_view.view(state)
		elseif state.view == "packs" then
			body = pack_view.view(state)
		else
			state.view = "board"
			state.autoRefreshSec = readAutoRefreshSec()
			body = board_ui.board(state, cx)
		end
		local main: Node = ui.col({
			workspace.tabs(state, cx.cols),
			ui.el("div", { class = "wb-scroll" }, {
				ui.node("scroll", { key = "wbscroll-" .. state.workspace, report = true }, { body }),
			}),
		})
		return { main = main, dock = actionBar(state, cx), layer = layerView(state, cx) }
	end,

	key = function(state: State, key: Key, cx: BlockCx): boolean?
		if state.workspace == "prompts" or state.workspace == "terms" then
			return knowledge.key(state, key, cx)
		end
		-- 浮层不接管键盘：除 Escape 外，按键一律吃掉，不能落到背后的视图。
		if (state.pending or state.overlay) and key.name ~= "escape" then
			return true
		end
		if key.name == "tab" then
			state.workspace = if state.workspace == "board" then "skills" else "board"
			state.view = if state.workspace == "board" then "board" else "skills"
			state.scrollTop = 0
			state.scrollId = nil
			state.message = nil
			if state.workspace == "board" then
				state.autoFocused = true
			end
			scheduleAutoRefresh(state, cx)
			return true
		end
		if key.name == "escape" then
			if state.pending then
				state.pending = nil
				return true
			end
			if state.overlay then
				closeOverlay(state)
				return true
			end
			return false
		end
		if key.name == "r" and not key.shift then
			skill_load.load(state, cx.cwd)
			refreshSkillProbe(state, cx)
			loadBoard(state, cx)
			state.message = "已刷新"
			return true
		end
		if key.name == "r" and key.shift then
			pickRepo(state, cx)
			return true
		end
		if key.name == "s" then
			state.showHidden = not state.showHidden
			skill_load.load(state, cx.cwd)
			state.message = if state.showHidden then "显示 in-progress / deprecated" else "只显示正式技能"
			return true
		end

		if state.view == "skills" then
			local flat = skill_load.flat(state)
			if key.name == "up" then
				local cur = selectedSkill(state)
				local at = 1
				for i, s in ipairs(flat) do
					if cur and s.name == cur.name then
						at = i
						break
					end
				end
				state.skillSel = flat[math.max(1, at - 1)].name
				state.skillBody = nil
				return true
			end
			if key.name == "down" then
				local cur = selectedSkill(state)
				local at = 1
				for i, s in ipairs(flat) do
					if cur and s.name == cur.name then
						at = i
						break
					end
				end
				state.skillSel = flat[math.min(#flat, at + 1)].name
				state.skillBody = nil
				return true
			end
			if key.name == "enter" then
				local s = selectedSkill(state)
				if not s then
					return false
				end
				-- Enter 只负责看原文（二级页）；注入走 i 键，避免"按两次"这种要记住的约定。
				state.skillSel = s.name
				state.skillBody = skills.readDoc(s)
				state.overlay = { kind = "skill", name = s.name }
				return true
			end
			if key.name == "i" then
				local s = selectedSkill(state)
				if not s then
					return false
				end
				if s.builtin and (state.skillStatus[s.name] or "unknown") ~= "enabled" then
					state.message = "先启用技能"
					return true
				end
				inject(state, cx, commands.buildSkillCommand(s), s.name)
				return true
			end
			if key.name == "c" then
				local s = selectedSkill(state)
				if not s then
					return false
				end
				cx:copy(s.name)
				state.message = "已复制：" .. s.name
				return true
			end
			return false
		end

		if state.view == "board" then
			local rows = board_ui.listRows(state)
			local function selectedRow()
				for _, r in ipairs(rows) do
					if r.id == state.boardSel then
						return r
					end
				end
				return nil
			end
			if key.name == "up" or key.name == "down" then
				local at = 0
				for i, r in ipairs(rows) do
					if r.id == state.boardSel then
						at = i
						break
					end
				end
				if #rows > 0 then
					local next_ = if key.name == "up" then math.max(1, at - 1) else math.min(#rows, at + 1)
					if key.name == "down" and at == 0 then
						next_ = 1
					end
					state.boardSel = rows[next_].id
				end
				return true
			end
			if key.name == "enter" then
				local row = selectedRow()
				if not row then
					return false
				end
				if row.kind == "map" and row.map then
					openMapDetail(state, cx, row.id, row.map)
				elseif row.ticket then
					openTicketDetail(state, cx, row.id, row.ticket)
				end
				return true
			end
			if key.name == "c" then
				local row = selectedRow()
				if not row then
					return false
				end
				if row.kind == "map" then
					local m = row.map
					if not m then
						return false
					end
					local where = if state.backend == "local" then (m.path or "") else m.url
					cx:copy(m.title .. "\n" .. where)
					state.message = "已复制地图信息"
				elseif row.ticket then
					cx:copy(board_ui.ticketClip(state, row.ticket))
					state.message = "已复制票信息"
				else
					return false
				end
				return true
			end
			if key.name == "o" then
				local row = selectedRow()
				if not row then
					return false
				end
				if row.kind == "map" then
					local m = row.map
					if not m then
						return false
					end
					if state.backend == "local" then
						local abs = board_ui.filePath(state, m.path)
						if not abs then
							state.message = "这个对象没有对应的本地文件"
							return true
						end
						local rel = m.path or abs
						state.pendingSeq = sendAction(state, cx, "open-doc", abs, rel)
						state.pendingKind = "open-doc"
						state.message = "正在打开：" .. rel
					else
						cx:open(m.url)
					end
				elseif row.ticket then
					board_ui.openTicketTarget(state, cx, row.ticket)
				else
					return false
				end
				return true
			end
			return false
		end

		-- 票详情
		if key.name == "i" then
			local t = state.ticket
			if not t then
				return false
			end
			local tpl = action_templates.byTicketType(t.type)
			if not tpl then
				state.message = "这张票没有类型，没有对应动作"
				return true
			end
			inject(state, cx, commands.buildTicketCommand({ url = t.url, title = t.title, number = t.number, path = t.path, backend = state.backend }, tpl), t.title)
			return true
		end
		if key.name == "c" then
			local t = state.ticket
			if not t then
				return false
			end
			cx:copy(board_ui.ticketClip(state, t))
			state.message = "已复制票信息"
			return true
		end
		if key.name == "o" then
			local t = state.ticket
			if not t then
				return false
			end
			board_ui.openTicketTarget(state, cx, t)
			return true
		end
		return false
	end,

	event = function(state: State, ev: UiEvent, cx: BlockCx)
		local evId = type(ev.id) == "string" and ev.id or ""
		local function idIs(key: string): boolean
			return evId == key or string.sub(evId, -#key - 1) == "." .. key
		end
		if ev.ev == "select" and idIs("skillaxis") and type(ev.item) == "string" then
			if ev.item == "flow" or ev.item == "scenario" then
				state.skillAxis = ev.item :: lanes.Axis
			end
			return
		end
		if ev.ev == "scroll" then
			local value = ev.value
			if evId ~= "" then
				state.scrollId = evId
			end
			if type(value) == "table" and type(value.top) == "number" then
				state.scrollTop = value.top
			end
			return
		end
		if ev.ev == "select" and idIs(workspace.KEY) and type(ev.item) == "string" then
			local id = ev.item
			if id == "skills" or id == "prompts" or id == "terms" or id == "board" or id == "packs" then
				state.workspace = id
				state.overlay = nil
				state.knowledge.more = nil
				state.knowledge.related = nil
				state.knowledge.focus = nil
				state.scrollTop = 0
				state.scrollId = nil
				if id == "prompts" or id == "terms" then
					state.knowledge.kind = if id == "terms" then kinds.TERM else kinds.PROMPT
					state.knowledge.sel = nil
					state.knowledge.mode = "browse"
					state.knowledge.query = field.new("")
				elseif id == "skills" then
					state.view = "skills"
				elseif id == "packs" then
					state.view = "packs"
				elseif id == "board" then
					state.view = "board"
				end
				if id == "board" then
					state.autoFocused = true
				end
				scheduleAutoRefresh(state, cx)
				return
			end
		end
		if ev.ev == "action" and type(ev.act) == "string" and string.sub(ev.act, 1, 10) == "workspace=" then
			local id = string.sub(ev.act, 11)
			if id == "skills" or id == "prompts" or id == "terms" or id == "board" or id == "packs" then
				state.workspace = id
				state.overlay = nil
				state.knowledge.more = nil
				state.knowledge.related = nil
				state.scrollTop = 0
				state.scrollId = nil
				if id == "prompts" or id == "terms" then
					state.knowledge.kind = if id == "terms" then kinds.TERM else kinds.PROMPT
					state.knowledge.sel = nil
					state.knowledge.mode = "browse"
					state.knowledge.query = field.new("")
				elseif id == "skills" then
					state.view = "skills"
				elseif id == "packs" then
					state.view = "packs"
				elseif id == "board" then
					state.view = "board"
				end
				if id == "board" then
					state.autoFocused = true
				end
				scheduleAutoRefresh(state, cx)
				return
			end
		end
		if ev.ev == "action" and type(ev.act) == "string" and string.sub(ev.act, 1, 11) == "auto-focus:" then
			state.autoFocused = string.sub(ev.act, 12) == "1"
			state.autoRefreshSec = readAutoRefreshSec()
			scheduleAutoRefresh(state, cx)
			return
		end
		if ev.ev == "change" and idIs("auto-refresh") then
			local sec = autorefresh.parse(ev.value)
			if not sec then
				return
			end
			pcall(tern.kv.set, AUTO_REFRESH_KEY, sec)
			state.autoRefreshSec = sec
			state.autoFocused = true
			state.message = if sec == 0 then "自动刷新已关闭" else "自动刷新已设为 " .. autorefresh.label(sec)
			scheduleAutoRefresh(state, cx)
			return
		end
		if state.workspace == "prompts" or state.workspace == "terms" then
			knowledge.event(state, ev, cx)
			return
		end
		-- 折叠：Tern 自己已经翻了，这里只把结果记下来，下一次重绘才不会被默认值顶回去。
		if ev.ev == "toggle" and type(ev.key) == "string" then
			state.folded[ev.key] = ev.collapsed == true
			return
		end
		-- 列表点选：鼠标点行与键盘移动共用同一份选中状态。
		-- ev.item 形如 "main.<块号>.<列表key>.<行id>"，块号每窗不同，
		-- 所以只取最后一段当行 id。
		-- 视图导航是 tabs：item 就是视图 id，与列表行同一种事件但语义不同，先认它。
		if ev.ev == "select" and type(ev.item) == "string" and (ev.item == "skills" or ev.item == "board" or ev.item == "packs") then
			state.overlay = nil
			if ev.item == "board" then
				state.view = "board"
			else
				state.view = ev.item :: View
			end
			state.message = nil
			return
		end
		if (ev.ev == "select" or ev.ev == "activate") and type(ev.item) == "string" then
			local item = ev.item
			local last = string.match(item, "([^%.]+)$")
			if last then
				item = last
			end
			if state.view == "skills" then
				if ev.ev == "activate" then
					-- 双击 = 把 /技能名 放进剪贴板，不直接投给 agent。
					-- 注入是替用户做决定，双击只是「准备好」，发不发由人定。
					sendAction(state, cx, "compose", commands.buildSkillCommand({ name = item }), item)
					state.message = "已复制 /skill:" .. item .. "，粘到输入框"
				else
					openSkill(state, item)
				end
			elseif state.view == "packs" then
				state.overlay = { kind = "pack", id = item }
			elseif state.view == "board" then
				-- 行 key 就是身份：GitHub 后端是编号字符串，本地后端是 `<工作单元>/<NN>`。
				if item ~= "" then
					state.boardSel = item
					local pickedMap: tracker.Map? = nil
					for _, m in ipairs(state.maps) do
						if m.id == item then
							pickedMap = m
							break
						end
					end
					if pickedMap then
						openMapDetail(state, cx, item, pickedMap)
						return
					end
					local t = findTicket(state, item)
					if t then
						openTicketDetail(state, cx, item, t)
					end
				end
			end
			return
		end
		if ev.ev ~= "action" or type(ev.act) ~= "string" then
			return
		end

		local act = ev.act
		-- 窗口半边执行完注入后会戳一下，让宿主重画。
		if act == "refresh" then
			readResult(state)
			return
		end
		if act == "scroll-top" then
			state.scrollTop = 0
			scrollMainToTop(cx, state.scrollId)
			return
		end
		if act == "close-overlay" then
			closeOverlay(state)
			return
		end
		if act == "open-status" then
			state.overlay = { kind = "status" }
			return
		end
		if act == "copy-skill" then
			local s = selectedSkill(state)
			if not s then
				return
			end
			local ok = pcall(function()
				cx:copy(commands.buildSkillCommand(s))
			end)
			state.message = if ok then "已复制命令：" .. s.name else "复制命令失败"
			return
		end
		if act == "view-skills" then
			state.view = "skills"
			state.overlay = nil
			state.message = nil
			return
		end
		if act == "view-board" then
			state.view = "board"
			state.overlay = nil
			state.message = nil
			return
		end
		if act == "view-packs" then
			state.view = "packs"
			state.overlay = nil
			state.message = nil
			return
		end
		if act == "packs-refresh" then
			checkPacks(state, cx)
			return
		end
		if string.sub(act, 1, 13) == "enable-skill:" then
			local name = string.sub(act, 14)
			if state.builtin[name] == nil then
				state.message = "未知内置技能：" .. name
				return
			end
			applySkillPlan(state, cx, { name }, true)
			return
		end
		if string.sub(act, 1, 14) == "disable-skill:" then
			local name = string.sub(act, 15)
			if state.builtin[name] == nil then
				state.message = "未知内置技能：" .. name
				return
			end
			applySkillPlan(state, cx, { name }, false)
			return
		end
		if string.sub(act, 1, 15) == "takeover-skill:" then
			local name = string.sub(act, 16)
			if state.builtin[name] == nil then
				state.message = "未知内置技能：" .. name
				return
			end
			applySkillPlan(state, cx, { name }, true, true)
			return
		end
		if string.sub(act, 1, 16) == "uninstall-skill:" then
			local name = string.sub(act, 17)
			if state.builtin[name] == nil then
				state.message = "未知内置技能：" .. name
				return
			end
			applySkillPlan(state, cx, { name }, false, true)
			return
		end
		if string.sub(act, 1, 14) == "takeover-pack:" then
			local pack = packs.byId(string.sub(act, 15))
			if not pack or not pack.builtin then
				state.message = "没有这个内置技能包"
				return
			end
			applySkillPlan(state, cx, packBuiltinNames(state, pack), true, true)
			return
		end
		if string.sub(act, 1, 25) == "uninstall-pack-conflicts:" then
			local pack = packs.byId(string.sub(act, 26))
			if not pack or not pack.builtin then
				state.message = "没有这个内置技能包"
				return
			end
			local names: { string } = {}
			for _, name in ipairs(packBuiltinNames(state, pack)) do
				if (state.skillStatus[name] or "unknown") == "conflict" then
					table.insert(names, name)
				end
			end
			if #names == 0 then
				state.message = "没有可卸载的冲突副本"
				cx:render()
				return
			end
			applySkillPlan(state, cx, names, false, true)
			return
		end
		if string.sub(act, 1, 12) == "enable-pack:" or string.sub(act, 1, 13) == "disable-pack:" then
			local enablePack = string.sub(act, 1, 1) == "e"
			local id = string.sub(act, if enablePack then 13 else 14)
			local pack = packs.byId(id)
			if not pack or not pack.builtin then
				state.message = "没有这个内置技能包"
				return
			end
			applySkillPlan(state, cx, packBuiltinNames(state, pack), enablePack)
			return
		end
		if act == "enable-all-skills" then
			applySkillPlan(state, cx, builtinNames(state), true)
			return
		end
		if act == "disable-all-skills" then
			applySkillPlan(state, cx, builtinNames(state), false)
			return
		end
		if string.sub(act, 1, 12) == "update-pack:" then
			updatePack(state, cx, string.sub(act, 13))
			return
		end
		if string.sub(act, 1, 15) == "copy-pack-repo:" then
			local p = packs.byId(string.sub(act, 16))
			if not p then
				return
			end
			cx:copy(packs.repoUrl(p.repo))
			state.message = "已复制仓库链接：" .. p.title
			return
		end
		if string.sub(act, 1, 18) == "copy-pack-install:" then
			local p = packs.byId(string.sub(act, 19))
			if not p then
				return
			end
			if p.builtin then
				return
			end
			cx:copy(table.concat(p.install, "\n"))
			state.message = "已复制安装指引：" .. p.title
			return
		end
		if string.sub(act, 1, 10) == "open-pack:" then
			state.overlay = { kind = "pack", id = string.sub(act, 11) }
			return
		end
		if string.sub(act, 1, 4) == "new:" then
			local e = action_templates.entryById(string.sub(act, 5))
			if e then
				requestInject(state, cx, commands.buildInjectionBody(e.injectAction, action_templates.render(e, board_ui.templateVars(state))), e.title)
			end
			return
		end
		if act == "toggle-sort" then
			-- 降序/升序只作用于当前视野里的已加载数据，不改 GraphQL 查询方向、分页游标、
			-- 数据时刻与缓存；在途拉取照常完成。
			state.sortNewest = not state.sortNewest
			state.message = if state.sortNewest then "已切换为降序" else "已切换为升序"
			return
		end
		if act == "load-more-closed" then
			if state.repo and state.closedHasNext and not state.loading and #state.closedIssues < CLOSED_CAP then
				fetchClosedPage(state, cx, state.repo, false, state.boardGen)
			end
			return
		end
		if act == "next-step" then
			if not (state.repo or state.backend == "local") then
				state.message = "先识别到仓库，再问下一步"
				return
			end
			requestInject(state, cx, commands.buildInjectionBody("问下一步", action_templates.render(action_templates.NEXT_STEP, board_ui.templateVars(state))), "问下一步")
			return
		end
		if act == "inject-pending" then
			local p = state.pending
			if not p then
				return
			end
			state.pending = nil
			inject(state, cx, p.body, p.name)
			if p.note then
				state.message = "填入中：" .. p.name .. p.note
			end
			return
		end
		if act == "send-pending" then
			local p = state.pending
			if not p then
				return
			end
			state.pending = nil
			-- 「发送」走 ask 通道：能真正进 agent 输入框并提交。
			local seq = sendAction(state, cx, "ask", p.body, p.name)
			state.pendingSeq = seq
			state.pendingKind = "ask"
			state.message = "发送中：" .. p.name
			watchInjection(state, cx, seq, p.name)
			return
		end
		if act == "copy-preview" then
			local p = state.pending
			if not p then
				return
			end
			cx:copy(p.body)
			state.message = "已复制正文：" .. p.name
			return
		end
		if act == "new-demand" then
			state.view = "board"
			state.overlay = { kind = "new-demand" }
			state.message = nil
			return
		end
		if act == "frontend" then
			state.view = "board"
			state.overlay = { kind = "frontend" }
			state.message = nil
			return
		end
		-- 两条设计路线要仓库：没识别到就只提示，不注入。
		local function designRoute(label: string, tpl: any)
			if not (state.repo or state.backend == "local") then
				state.message = "先识别到仓库，再" .. label
				state.overlay = nil
				return
			end
			requestInject(state, cx, commands.buildInjectionBody("前端·" .. label, action_templates.render(tpl, board_ui.templateVars(state))), label)
		end
		if act == "frontend-new" then
			designRoute("新建设计", action_templates.FRONTEND_NEW)
			return
		end
		if act == "frontend-iterate" then
			designRoute("设计迭代", action_templates.FRONTEND_ITERATE)
			return
		end
		-- 只解释术语不读仓库，没有仓库也照常注入。
		if act == "frontend-explain" then
			requestInject(state, cx, commands.buildInjectionBody("前端·只解释术语", action_templates.render(action_templates.FRONTEND_EXPLAIN, board_ui.templateVars(state))), "只解释术语")
			return
		end
		if act == "new-bug" then
			requestInject(state, cx, commands.buildInjectionBody("提 BUG", action_templates.render(action_templates.NEW_BUG, board_ui.templateVars(state))), "提 BUG")
			return
		end
		if act == "wrap-up" then
			if not (state.repo or state.backend == "local") then
				state.message = "先识别到仓库，再收尾"
				return
			end
			-- 缺装不拦：模板自带降级路径，这里只把缺口说清。
			local missing: { string } = {}
			for _, p in ipairs(state.packs) do
				if not p.installed then
					table.insert(missing, p.title)
				end
			end
			requestInject(
				state,
				cx,
				commands.buildInjectionBody("收尾", action_templates.render(action_templates.WRAP_UP, board_ui.templateVars(state))),
				"收尾",
				if #missing > 0 then "（未装 " .. table.concat(missing, "、") .. "，相关步骤走降级路径）" else nil
			)
			return
		end
		if act == "health-check" then
			requestInject(state, cx, commands.buildInjectionBody("体检", action_templates.render(action_templates.HEALTH_CHECK, board_ui.templateVars(state))), "体检")
			return
		end
		if act == "overview" then
			if not (state.repo or state.backend == "local") then
				state.message = "先识别到仓库，再总览"
				return
			end
			requestInject(state, cx, commands.buildInjectionBody("总览", action_templates.render(action_templates.OVERVIEW, board_ui.templateVars(state))), "总览")
			return
		end
		if act == "reload" then
			skill_load.load(state, cx.cwd)
			refreshSkillProbe(state, cx)
			loadBoard(state, cx)
			state.message = "已刷新"
			return
		end
		if act == "force-reload" then
			skill_load.load(state, cx.cwd)
			refreshSkillProbe(state, cx)
			if state.backend == "local" then
				loadBoard(state, cx)
				state.message = "已刷新"
				return
			end
			loadBoard(state, cx, true)
			if state.loading then
				state.message = "正在全量刷新…"
			end
			return
		end
		if act == "reset-repo" then
			tern.kv.set(REPO_KEY, { repo = "", pane = cx.pane })
			state.message = "已恢复跟随当前目录"
			loadBoard(state, cx)
			return
		end
		if act == "pick-repo" then
			pickRepo(state, cx)
			return
		end
		if act == "toggle-hidden" then
			state.showHidden = not state.showHidden
			skill_load.load(state, cx.cwd)
			state.message = if state.showHidden then "显示 in-progress / deprecated" else "只显示正式技能"
			return
		end
		if act == "inject-skill" then
			local s = selectedSkill(state)
			if not s then
				state.message = "没有选中技能"
				return
			end
			if s.builtin and (state.skillStatus[s.name] or "unknown") ~= "enabled" then
				state.message = "先启用技能"
				return
			end
			inject(state, cx, commands.buildSkillCommand(s), s.name)
			return
		end
		if act == "back-board" then
			state.boardSel = state.ticketSel or state.boardSel
			closeOverlay(state)
			state.view = "board"
			return
		end
		if act == "copy-ticket" then
			local t = state.ticket
			if not t then
				return
			end
			cx:copy(board_ui.ticketClip(state, t))
			state.message = "已复制票信息"
			return
		end
		if act == "open-doc" then
			-- 路径只来自扫描结果，不拼用户输入。
			local rel: string? = nil
			if state.overlay and state.overlay.kind == "board-map" then
				local m = board_ui.selectedMap(state)
				rel = m and m.path or nil
			elseif state.ticket then
				rel = state.ticket.path
			end
			local abs = board_ui.filePath(state, rel)
			if not abs then
				state.message = "这个对象没有对应的本地文件"
				return
			end
			state.pendingSeq = sendAction(state, cx, "open-doc", abs, rel or abs)
			state.pendingKind = "open-doc"
			state.message = "正在打开：" .. (rel or abs)
			return
		end
		if act == "open-ticket" then
			local t = state.ticket
			if not t then
				return
			end
			board_ui.openTicketTarget(state, cx, t)
			return
		end
		local filterStateValue = string.match(act, "^filter%-state:(.+)$")
		if filterStateValue then
			if filterStateValue == "all" or filterStateValue == "open" or filterStateValue == "closed" then
				state.filterState = filterStateValue
				if filterStateValue == "closed" then
					state.filterQueue = "all"
				end
			end
			return
		end
		local filterQueueValue = string.match(act, "^filter%-queue:(.+)$")
		if filterQueueValue then
			if state.filterState ~= "closed"
				and (filterQueueValue == "all" or filterQueueValue == "claimable" or filterQueueValue == "assigned" or filterQueueValue == "blocked") then
				state.filterQueue = filterQueueValue
			end
			return
		end
		local filterLabelName = string.match(act, "^filter%-label:(.+)$")
		if filterLabelName then
			state.filterLabels = boardfilter.toggleLabel(state.filterLabels, filterLabelName)
			return
		end
		if act == "filter-labels-clear" then
			state.filterLabels = {}
			return
		end
		local openRowId = string.match(act, "^open%-ticket%-row:(.+)$")
		if openRowId then
			local t = findTicket(state, openRowId)
			if t then
				openTicketDetail(state, cx, openRowId, t)
			end
			return
		end
		local templateRest = string.match(act, "^ticket%-template:(.+)$")
		if templateRest then
			local tplId, id = string.match(templateRest, "^([^:]+):(.+)$")
			if tplId and id then
				local t = findTicket(state, id)
				if t then
					activateTicketTemplate(state, cx, t, tplId)
				end
			end
			return
		end
		local copyTicketId = string.match(act, "^ticket%-copy:(.+)$")
		if copyTicketId then
			local t = findTicket(state, copyTicketId)
			if t then
				cx:copy(board_ui.ticketClip(state, t))
				state.message = "已复制票信息"
			end
			return
		end
		local openTicketId = string.match(act, "^ticket%-open:(.+)$")
		if openTicketId then
			local t = findTicket(state, openTicketId)
			if t then
				board_ui.openTicketTarget(state, cx, t)
			end
			return
		end
		local newSessionTicketId = string.match(act, "^ticket%-new%-session:(.+)$")
		if newSessionTicketId then
			local t = findTicket(state, newSessionTicketId)
			if t then
				startNewSession(state, cx, t)
			end
			return
		end
		if act == "new-session" then
			if state.ticket then
				startNewSession(state, cx, state.ticket)
			end
			return
		end
		if act == "load-more-timeline" then
			if state.ticket and state.backend == "github" then
				board_ui.loadMoreTimeline(state, cx, state.ticket)
			end
			return
		end
		if act == "retry-ticket" then
			clearTicketDetail(state)
			return
		end
		if string.sub(act, 1, 4) == "act:" then
			local tpl = action_templates.byId(string.sub(act, 5))
			local t = state.ticket
			if not tpl or not t then
				return
			end
			inject(state, cx, commands.buildTicketCommand({ url = t.url, title = t.title, number = t.number, path = t.path, backend = state.backend }, tpl), t.title)
		end
	end,

	unmount = function(state: State, _cx: BlockCx)
		cancelAutoTimer(state)
	end,

	save = function(state: State): any
		return {
			workspace = state.workspace,
			view = state.view,
			showHidden = state.showHidden,
			repo = state.repo,
			skillSel = state.skillSel,
			folded = state.folded,
			boardFilter = {
				state = state.filterState,
				queue = state.filterQueue,
				labels = state.filterLabels,
			},
			sortNewest = state.sortNewest,
			knowledge = {
				categoryByKind = state.knowledge.categoryByKind,
				scope = state.knowledge.scope,
				showHidden = state.knowledge.showHidden,
				sel = state.knowledge.sel,
				query = state.knowledge.query.text,
				mode = if state.knowledge.mode == "detail" then "detail" else "browse",
			},
		}
	end,
})
