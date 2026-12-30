# matt工作台

[![check](https://github.com/meisijiya/tern-workbench-panel/actions/workflows/check.yml/badge.svg)](https://github.com/meisijiya/tern-workbench-panel/actions/workflows/check.yml)

<p align="center">
  <img src="./assets/readme/hero.svg" width="100%" alt="matt工作台：Tern 插件，在 Tern 里浏览技能、提示词、术语与任务，把选中的内容填入或发送到就近 agent 输入框">
</p>

`tern-workbench-panel` 是一个 [Tern](https://tern.sh) 插件，把技能包浏览、提示词与术语库、任务板整合到同一个工作台：一个 block、一个底部 dock 组件、一套本地数据。界面语言为中文，面向使用 Tern 与 `omp` 的中文开发者。

## 安装

```bash
tern plugin install github.com/meisijiya/tern-workbench-panel
```

首次启动会尝试从同级目录的 `tern-prompt-panel/kv.json` 导入旧提示词库并初始化动作序号，迁移只执行一次。本机仍启用旧的 `tern-matt-panel` 或 `tern-prompt-panel` 时，建议停用，避免同时同步命令文件或保留旧组件。

本地开发使用链接模式：

```bash
git clone https://github.com/meisijiya/tern-workbench-panel
tern plugin link /path/to/tern-workbench-panel
tern plugin reload tern-workbench-panel
```

## 界面

<p align="center">
  <img src="./assets/readme/panel-skills.webp" width="48%" alt="技能工作区：按开发流程与场景双轴泳道分组的技能列表与命令名">
  <img src="./assets/readme/panel-prompts.webp" width="48%" alt="提示词工作区：分类、筛选与可编辑的提示词列表">
</p>
<p align="center">
  <img src="./assets/readme/panel-terms.webp" width="48%" alt="术语工作区：按分类筛选的中英文术语列表">
  <img src="./assets/readme/panel-detail.webp" width="48%" alt="提示词详情浮层：展示正文，并提供填入、发送与复制正文操作">
</p>

### 打开插件

- 命令面板：搜索并运行 `matt工作台`（命令 `plugin.tern-workbench-panel.panel`）。
- 底部 dock 组件：首次安装后自动在 Tern 底部组件栏放置“matt工作台”卡片，显示技能包版本、提示词数与术语数；手动移除后，可用命令面板中的 `把工作台放进组件栏` 恢复。
- 命令面板中的 `技能速览` 与 `快速插入提示词` 提供快速选择，并把内容填入或发送给当前 agent；`技能速览` 只列出已启用的内置技能。
- 面板按半窗口设计，完整操作在面板内完成。

### 五个工作区

| 工作区 | 能力 |
| --- | --- |
| 技能 | 浏览本机已安装的 Matt 技能包、随插件内置的 22 个技能（cursor/plugins 的 18 个 + oil 系列的 4 个）与已安装的 4 个单技能包；内置技能默认未启用，按「开发流程 / 场景」双轴泳道分组（顶部切换），在详情中查看状态、来源、baseCommit、摘要、描述与正文，启用后才可注入或发送到就近 agent 输入框。 |
| 提示词 | 预置 44 条提示词模板，支持浏览、搜索、筛选、排序与编辑；支持自定义条目、详情浮层、填入/发送/复制，以及把提示词同步为 `~/.omp/agent/commands/<name>.md` 命令文件。 |
| 术语 | 浏览预置与自定义术语，按分类、标签、别名搜索；详情展示中英文名、定义、正文、来源与相关术语。术语不写命令文件。 |
| 任务板 | 只读浏览 GitHub Issues 或仓库内的 `.scratch` Markdown 任务板，提供票列表、地图详情、票详情、前沿与阻塞关系、评论/时间线以及本地票正文。 |
| 技能包 | 查看 8 套技能包来源：Matt 与 4 个单技能包探测本机安装，其余 3 套随插件内置；内置包按组或单技能启用/停用，不代替用户执行安装或升级。 |

通用交互：

- 顶部五个工作区标签：技能 / 提示词 / 术语 / 任务板 / 技能包。
- 列表条目直接打开详情浮层；编辑与手动排序进入整页视图。
- 页面滚离顶部后底部出现“回到顶部”；动作结果在 Tern 处于后台时发送系统通知，点击可回到对应 agent。
- Markdown 相对路径按仓库根目录（知识库/任务板）或技能目录（技能正文）解析，代码块 Run 使用同一目录。
- 配置边界：目标仓库 `AGENTS.md`（没有时回退 `CLAUDE.md`）中标题含 `oil-dev` 的小节只服务 oil 系列自带脚本（`oil-explore` 的 `repo_map.py`、`oil-refactor` 的 `refactor_check.py`、`oil-govern` 的 `audit_repo.py`）；Matt 技能仍使用 `docs/agents/`、`GLOSSARY.md` 与 `docs/adr/`。`~/.oil-dev/preferences.md` 只由 `oil-explore` 读取（`scripts/preferences.py` 的 `show/get/set/unset`），其他 oil 技能不读；两套配置并存、不互抄；`oil-skill-creator` 不读这两套配置。未配置时按各技能默认档位执行。仓库级开发约定由 `oil-govern` 根据 `audit_repo.py` 快照起草并经确认后写入 `AGENTS.md`，没有独立的配置文件生成脚本。

### 内置技能与技能包

- 22 个适配技能随插件放在 `vendor/skills/<name>/`：`cursor/plugins` 的 18 个（pstack 6 个 + cursor-team-kit 12 个）与 oil 系列 4 个（`oil-explore`、`oil-refactor`、`oil-govern`、`oil-skill-creator`）。每个技能目录带一份 MIT `LICENSE`。
- 运行时以插件目录的 `vendor/skills/` 为唯一权威：不读取本机旧副本，也不回退本机副本。技能面板展示 manifest 中可用的内置技能（SKILL.md 缺失、无效或与 Matt 同名时告警并跳过），默认不启用；在面板中启用后，才在 `~/.omp/agent/skills/<name>` 创建指向 `vendor/skills/<name>` 的技能链接（Windows junction / POSIX symlink），停用时只删除经验证属于面板的托管链接。
- 面板同时检查 omp 用户级技能目录 `~/.omp/agent/skills`、`~/.agents/skills` 与 `~/.claude/skills`：任一路径已存在同名真实目录、文件、断链或指向他处的链接时显示同名冲突，不自动覆盖或删除。可在技能详情或技能包详情显式点击「卸载并启用」接管冲突（删除已安装副本后创建托管链接），或「卸载已安装」/「卸载冲突副本」只删除冲突副本；组级还提供「接管冲突并启用」。面板不会自动启用、自动重连、自动更新或清理用户同名副本。
- 4 个单技能包（`answer-me-with-html`、`find-skills`、`taste-skill`、`vibehub`）不进入 vendor，仍只探测本机安装；已安装且能定位到 `SKILL.md` 时，其技能进入技能页并在详情标注来源。

收录与重叠结论（全部保留，不新增收录）：

| 技能 | 结论与理由 |
| --- | --- |
| `thermo-nuclear-code-quality-review` | 保留。手动触发的严格结构维护性审计，可与 `code-review`（规范+规格双轴）和 `oil-refactor`（实际做等价重构）串联，不替代二者。 |
| `pr-review-canvas` | 保留。产出可交互 HTML PR 走查页，不是 `code-review` 的结论也不是 `get-pr-comments` 的意见清单。 |
| `make-pr-easy-to-review` | 保留。整理历史、PR 描述与审阅入口，发生在评审前，不是 `pr` 的创建动作或 `code-review`。 |
| `deslop` / `unslop` | 均保留：前者清代码 diff 的 AI 痕迹，后者清文章 AI 腔；其他技能可引用 `unslop`。 |
| `fix-ci` / `loop-on-ci` | 均保留：前者定位并修复失败检查，后者持续盯 PR 检查到通过；描述与触发分支互指分工。 |
| `oil-skill-creator` / `writing-for-agents` | 均保留：前者管 Skill 结构、触发边界评审、校验与交付，后者管内容写作与渐进披露；前者描述与正文指向后者。 |
| `control-cli` / `control-ui` / `diagnosing-bugs` | 均保留：前者构建本地 CLI/UI 验证工具，根因诊断交给 `diagnosing-bugs`。 |

跨技能引用已映射到已收录或已安装技能：`oil-research` → `research`，`oil-plan` → `grilling` + 提示用户手动运行 `/to-spec`（PR body 用 `pr` 模板撰写），`oil-bug-fix` → `diagnosing-bugs`，`oil-code-review` → `code-review`，`arena` 去掉技能名改写成多模型合并回答，`blast-radius` 只保留 `why`。

### 任务板

任务板只读跟踪 work，不修改 issue、不写回任务票。自动刷新间隔在任务板页的「自动刷新」下拉中选择，默认 5 分钟；设置存入插件 kv，对所有面板生效。只有当前聚焦且位于任务板页的面板才计时和拉取。

**GitHub Issues 后端**

- 通过本机 `gh` CLI 读取当前仓库或选定仓库的 Issues、评论与时间线。
- 支持按标签/状态筛选、按新到旧查询、加载已关闭票页、查看地图与子票阻塞关系。
- GitHub 数据超过 2 小时标记为过期；底部 `刷新` 执行全量重拉并更新缓存，且忽略失败冷却。
- `加载更多` 只追加已关闭票页，不推进数据时刻与共享缓存时刻；`降序` / `升序` 只改变当前视野的渲染顺序，不改变查询方向与分页游标。

**本地 `.scratch` 后端**

在仓库根目录下按以下约定组织任务板：

```text
.scratch/
└─ <工作单元>/
   ├─ map.md                 # 可选：地图条目
   ├─ spec.md                # 可选：规格（Spec）
   └─ issues/
      ├─ 01-<slug>.md        # 票，编号从 01 起
      └─ 02-<slug>.md
```

本地任务板的唯一写路径是把本地 Markdown 打开到 Tern 文档视图中查看；插件不会修改这些文件。

## 数据与权限边界

插件遵循只读优先与可区分写入边界：

| 项目 | 边界 |
| --- | --- |
| 技能 | 内置技能副本只读；启用时在 `~/.omp/agent/skills/<name>` 创建托管技能链接，停用时只删除经类型与目标验证的托管链接；同时探测 `~/.omp/agent/skills`、`~/.agents/skills`、`~/.claude/skills`，同名冲突不做自动覆盖或删除，仅在用户显式点击接管或卸载时清理冲突副本；不安装、不升级技能包。 |
| 内置技能状态 | 启停状态与托管链接源记录在 Tern 插件 kv 的 `wb_skills`；窗口半边只读 `enabled`。 |
| 任务板 | GitHub 与本地 `.scratch` 都只读；本地票只打开文档视图。 |
| 提示词 | 同步到 `~/.omp/agent/commands/<name>.md`，且只删除插件命令清单中记录过的派生文件，不触碰用户手写的其他命令文件。 |
| 术语 | 永不写命令文件，永不绑定 `omp` 命令。 |
| 凭证 | 插件不保存 GitHub Token；GitHub 访问由本机 `gh` CLI 完成。 |
| 本地数据 | 提示词/术语库、任务板缓存、动作通道与组件状态保存在 Tern 的插件数据目录（Windows 通常为 `%LOCALAPPDATA%/Tern/plugin-data/tern-workbench-panel/kv.json`，由 Tern 按平台管理）。 |
| 网络 | 插件自身不发送遥测，也不直接发起网络请求；版本检查通过本机 `gh` 查询，更新技能包通过本机 `omp` 执行，均只在用户显式操作时触发。 |

## 环境要求

- [Tern](https://tern.sh)（本仓库在 Tern `1.0.7` 上开发与验证）。
- 使用 GitHub 任务板时，本机需安装并登录 `gh` CLI（`gh auth login`）。
- 22 个内置技能随插件分发，无需手工复制；在插件面板中启用后才对 agent 可见。
- 使用 Matt 技能或 4 个单技能包时，本机需已安装对应技能包（如 [mattpocock-skills-zh](https://github.com/devcxl/mattpocock-skills-zh)、`answer-me-with-html`、`find-skills`、`taste-skill`、`vibehub`）；插件探测本机安装结果，不代装；详情页可对已安装且由 `omp` 托管的技能包执行更新，更新会改动用户级 `~/.omp/plugins`，其余包仍只提供安装指引。
- Windows 上启用/停用内置技能需要系统自带的 `powershell.exe`；无法调用时面板保持原状态并报错。
- 使用提示词命令同步与 agent 填入功能时，需要本机可用的 `omp` 环境与就近 agent 窗格。

## 维护者：同步内置技能

内置技能由 `vendor/upstreams.json` 固定上游版本（记录 repo、路径、ref/baseCommit、`source` 源链接与许可证），`vendor/skills/<name>/` 保存适配副本与许可证；插件运行时不同步、不联网、不自动更新。维护者更新流程：

```bash
python scripts/sync_skills.py --check   # 离线校验 manifest、22 个技能、许可证、frontmatter 与冲突标记
python scripts/sync_skills.py --sync    # 按 manifest 的 ref 解析目标 commit 并三方合并进 vendor
```

1. 修改 `vendor/upstreams.json` 中目标技能的 `ref`（40 位 commit SHA 或 tag）。
2. 运行 `--sync`：无冲突时把 `baseCommit` 与 `source` 更新为目标 commit 并输出 `旧 base → 新 base`；无变更输出 `unchanged`。`source` 固定指向 `baseCommit` 对应的上游目录链接。
3. 发生冲突时保留旧 `baseCommit` 并写入 `pendingCommit`，退出码为 2，同时列出冲突文件。文本冲突手工消除冲突标记；二进制冲突写入 `pendingConflicts`（路径与未解决文件哈希），需手工选定最终文件。再次运行 `--sync`，无冲突标记且未解决哈希都已替换时把 `pendingCommit` 提升为 `baseCommit`；否则继续失败。`--check` 遇到 `pendingCommit` 会失败，防止带未解决状态提交。

同步脚本只读上游并写本仓库 `vendor/` 与 `vendor/upstreams.json`，不写用户技能目录。

## 更多文档

- [GLOSSARY.md](GLOSSARY.md)：领域术语与对象定义。
- [docs/adr/](docs/adr/)：架构决策记录；内置技能与按需启用见 [0004-plugin-bundled-skills.md](docs/adr/0004-plugin-bundled-skills.md)。
- [docs/agents/tern-dev.md](docs/agents/tern-dev.md)：受控窗口、`ctl` 探测、日志与检查命令。
- [docs/agents/board-data.md](docs/agents/board-data.md)：任务板缓存、快照合并与查询方向不变量。

## 许可证

本仓库尚未附带许可证文件。公开可见不代表授予复制、修改或分发许可；如需开源授权，请先添加 `LICENSE`。
