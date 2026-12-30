# Tern 开发与调试

面板是 Tern 块，不是浏览器应用。改动 `host.luau`、`window.luau`、`styles.css` 后，用受控窗口看实际渲染树。

## 加载与运行

```bash
tern plugin link D:/omp/tern-workbench-panel
tern plugin reload tern-workbench-panel
tern --control 17311 --dir D:/omp/tern-workbench-panel
```

`plugin reload` 输出 `ready` 只说明清单能加载，不说明视图或事件不报错。

受控窗口可能恢复守护进程里遗留的会话与面板状态。要测干净状态时显式新建会话并切过去：

```bash
key="$(tern inspect 2>/dev/null | grep -oE '窗口 [0-9]+' | awk '{print $2}' | tail -1)"
tern new session e2e-dev --cwd D:/omp/tern-workbench-panel --window "$key"
tern ctl --control 17311 session switch e2e-dev
```

`--window` 使用 `tern inspect` 中受控窗口的数字 key，不使用可见窗口的 `""`。确认 `ctl state` 的活动标题是目录名后再打开面板。结束时执行 `ctl session close` 与 `ctl quit`；隐藏会话用 `tern kill session <name>` 清理。`test/e2e-local.sh --launch` 已封装这套启动与清理流程。

## 驱动面板

```bash
tern ctl --control 17311 palette "matt工作台"
tern ctl --control 17311 key Return
tern ctl --control 17311 tree
tern ctl --control 17311 tree '.sf-item'
tern ctl --control 17311 click 1023 185
tern ctl --control 17311 type "测试"
tern ctl --control 17311 wheel 0 5
tern ctl --control 17311 quit
```

`tree` 返回节点、class、rect 与文本，是判断按钮位置、浮层是否生成 `sf-ov-card`、页面是否滚动的直接证据。`type` 与 `key` 是两条不同的输入路径，都要测。

探索时优先用封装好的 probe，避免每次生成完整树再手写解析：

```bash
python test/probe.py --control 17311 text --grep 技能
python test/probe.py --control 17311 find 技能 --exact
python test/probe.py --control 17311 click 技能 --exact
python test/probe.py --control 17311 wait 工作台 --timeout 5
python test/probe.py --control 17311 errors --since 0
```

浮层底栏与背后 dock 可能有同名按钮（如 `注入技能`）：用 `--in` 限定容器；`--last` 取最后一个匹配；`wait --gone` 等消失；`rows` 汇总列表行数与重复项。

```bash
python test/probe.py --control 17311 click 注入技能 --exact --in sf-ov-foot
python test/probe.py --control 17311 wait 技能详情 --gone
python test/probe.py --control 17311 rows --in wb-scroll
```

## 日志

插件运行时错误不在启动日志的 stdout：

```text
%LOCALAPPDATA%\Tern\Logs\tern-daemon.log
%LOCALAPPDATA%\Tern\Logs\tern.log
```

关注：

```text
plugin handler failed
plugin style sheet has errors
runtime error
```

CSS 由 Tern 自己解析，标准 CSS 里可用的属性在这里可能报 `ParseError`。新增选择器必须带 surface 前缀 `[data-surface='plugin.tern-workbench-panel.workbench']`。

## 验证环境

- 窗口动作（注入、打开文档、新会话）和剪贴板验证使用默认 daemon 与默认 `LOCALAPPDATA`；本地 e2e 的 kv 在 `%LOCALAPPDATA%/Tern/plugin-data/tern-workbench-panel/kv.json`。
- 只读 GitHub 验证可用临时 `TERN_CONFIG_DIR` + `tern plugin link` 隔离；窗口动作 e2e 不使用隔离目录，避免 host/window 半边状态不同步。
- 临时验证结束后清理会话与窗口，确认 `tern ls` 没有遗留的 `e2e-*` 会话。

## 检查

```bash
bash test/build.sh /c/tools/luau/luau.exe             # 核心单测 + 预设（含 boardstate）
bash test/smoke.sh                                    # 编译、类型检查、CSS、任务板测试、可选受控窗口
python test/check_board_fail.py /c/tools/luau/luau.exe   # 任务板失败分支
python test/check_host_board.py /c/tools/luau/luau.exe   # 宿主任务板缓存、快照、排序与刷新一致性
python test/test_skills.py                               # vendor manifest、校验与同步脚本（不联网）
python test/check_types.py /c/tools/luau/luau-analyze.exe # 核心文件类型检查与基线
bash test/e2e-local.sh --launch --fixture /d/omp/wt/local-fixture  # 自起受控窗口跑本地 e2e
bash test/e2e.sh --launch                             # 完整端到端，需要 gh 与技能包
```

`test/smoke.sh` 没有 `tern` 时只跑静态检查；本机有 `tern` 时会开窗、打开工作台，并扫描本次启动后的 `tern-daemon.log` 尾部。`test/modules.txt` 只决定 `build.sh` 打包哪些纯逻辑模块，宿主任务板一致性由 `check_board_fail.py` 与 `check_host_board.py` 覆盖。任务板数据约束见 `docs/agents/board-data.md`。

## 代码入口

- `host.luau`：块定义、状态、知识/任务板视图、事件路由；内置技能探测与链接启停入口。
- `src/lib/skills/load.luau`：Matt 技能发现 + vendor manifest 内置技能加载 + 已装单技能包读取、双轴泳道归组。
- `src/lib/skills/builtin.luau`：内置技能 manifest 解析（纯逻辑）。
- `src/lib/skills/enable.luau`：启停状态判定、路径规范化、动作计划与探测输出解析（纯逻辑）。
- `scripts/sync_skills.py`：维护者离线校验与上游三方合并同步（`--check` / `--sync`）。
- `src/lib/skills/view.luau`：技能页双轴泳道卡片（开发流程 / 场景）。
- `src/lib/skills/packs_view.luau`：技能包页。
- `src/lib/skills/overlay.luau`：技能详情浮层。
- `src/lib/skills/pack_overlay.luau`：技能包详情浮层。
- `src/lib/knowledge/ui.luau`：知识库列表/编辑/排序、详情浮层、键盘与事件。
- `src/lib/board/ui.luau`：任务板、地图、票详情与票正文加载。
- `src/lib/tracker/boardstate.luau`：任务板缓存校验、快照合并、已关分页计划与详情查找（纯逻辑）。
- `src/lib/common/workspace.luau`：顶部五个工作区 tabs。
- `src/lib/common/overlay.luau`：所有二级页共用的浮层外壳。
- `window.luau`：窗口半边命令、动作总线、组件。
- `test/run_tests.luau`：纯逻辑单测；`test/modules.txt` 决定打包哪些模块。
- `tern.d.luau`：`tern plugin types .` 生成，不手改。

关键符号：

```text
view / event / key / save        路由入口
skill_load.load / loadPacks      技能与外部包发现
skill_view.view                  技能页
pack_view.view                   技能包页
skill_overlay.view               技能详情浮层
pack_overlay.view                技能包详情浮层
knowledge.view / key / event     知识库视图与交互
board_ui.board / map / ticket    任务板三视图
boardstate.applyCache / cacheRecord / build / mergeClosedPage  任务板纯状态
loadBoard / fetchIssues / fetchClosedPage / applyCachedIssues / writeIssuesCache  宿主任务板数据流
rebuildBoard / reconcileBoardDetail / fallbackBoard            快照重建与详情对账
knowledgeKey / knowledgeEvent    知识输入与动作
knowledgeDetailOverlay           提示词/术语弹出详情
skillOverlay                     技能详情
workspaceTabs                    顶部工作区
```

输入框节点 id 形如 `main.1.kscope-row.f_query`。匹配焦点用后缀 `f_*`，不要依赖固定前缀或块序号。
