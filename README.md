# Tern 工作台

把中文技能包浏览、wayfinder 任务板、提示词模板库和术语库合成一个 Tern 插件：一个块、一个底部组件、一套数据。

## 安装

```bash
tern plugin link D:/omp/tern-workbench-panel
tern plugin reload tern-workbench-panel
```

首次启动会尝试从同级目录的 `tern-prompt-panel/kv.json` 导入旧提示词库，并初始化动作序号。迁移只做一次；之后以本插件 kv 为准。旧的 `tern-matt-panel`、`tern-prompt-panel` 建议停用，避免同时同步命令文件或保留旧组件。

## 打开

- 调色板：`Tern 工作台`（`panel`）。
- 底部组件：`工作台`；卡片显示技能包版本、提示词数、术语数。
- 只在半窗口使用：顶部五个工作区标签（技能 / 提示词 / 术语 / 任务板 / 技能包），知识条目在列表上直接点开弹出详情面板；编辑与排序仍是整页。
- 页面滚离顶部后底部出现“回到顶部”；动作结果在 Tern 处于后台时发系统通知，点击回到对应 agent；知识库编辑保存或取消后收起触屏键盘。
- Markdown 相对路径按仓库根目录（知识库/任务板）或技能目录（技能正文）解析，代码块 Run 使用同一目录。

## 提示词

- 预置在 `presets/prompts/`，自定义存 `tern.kv` 的 `library`。
- 每条提示词可绑定 omp 命令名；插件把命令文件写到 `~/.omp/agent/commands/<name>.md`，只删除自己清单里记录过的文件。
- 详情面板：`填入`（复制并填入就近 agent 输入框，不提交）、`发送`（提交）、`复制正文`。
- 底部 `更多` 里有 `同步命令`、`屏蔽全部预置`。

## 术语

- 预置在 `presets/terms/`，分类为 前端 / 后端 / 测试 / 文书 / 其他；当前 51 条，其中测试 19 条。
- 字段：中文名、英文名、别名、标签（≤3）、分类、一句话定义、正文、来源、相关术语。
- 术语永不写命令文件、永不绑定 omp 命令。
- 详情面板：`填入` 把术语信封填进 agent 输入框（不提交），`复制定义` 复制定义 + 正文 + 来源。
- 每条预置术语附可核实的公开来源，正文限定在定义范围内。

## 技能与任务板

- 技能只读本机已装技能包，不安装、不升级。
- 技能页保留 Matt 泳道，另设「土豆姐」泳道收录 `blast-radius`、`verify-this`、`correct`、`benchmark-checklist`、`unslop`，条目使用中文摘要便于选择。
- 任务板只读 GitHub 或本地 `.scratch`；唯一写路径是把本地 Markdown 打开到 Tern 文档视图。
- `gh` 拉取走宿主 `process.spawn`，运行中在状态栏显示 working；失败保留缓存与失败提示。
- 数据超过 2 小时标记过期；聚焦自动刷新与底部 `刷新` 都会全量重拉并更新缓存，底部的刷新在 GitHub 后端会忽略失败冷却。`加载更多` 只追加已关闭票页，不推进数据时刻与缓存时刻。`降序` / `升序` 位于任务板筛选栏，只改变当前视野的渲染顺序，不改变查询方向与缓存。

## 数据

- `library`：`{ version = 2, seq, nextId, kinds = { prompt, term }, files }`；只有宿主写。
- `wb_action` / `wb_inject_result`：宿主与窗口半边的动作通道。
- `wb_seq`：共享动作序号；迁移时取旧 prompt `library.seq`、旧 Matt `seq`/`action.seq` 与当前 action 的最大值。
- `wb_summary`：组件卡片缓存。
- `wb_migrated`：一次性迁移标记。
- `wb_widget_placed`：组件自动放置标记。

## 开发

```bash
bash test/build.sh /c/tools/luau/luau.exe   # 知识核心单测
bash test/smoke.sh                          # 编译 + 别名/ CSS + 可选受控窗口
tern plugin types .                         # 重新生成 tern.d.luau
```

端到端脚本需要受控 Tern 窗口；`test/e2e.sh --launch` 会自己起一个。
