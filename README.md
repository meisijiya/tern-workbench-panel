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
  <img src="./assets/readme/panel-skills.webp" width="48%" alt="技能工作区：按工作阶段泳道分组的技能列表与命令名">
  <img src="./assets/readme/panel-prompts.webp" width="48%" alt="提示词工作区：分类、筛选与可编辑的提示词列表">
</p>
<p align="center">
  <img src="./assets/readme/panel-terms.webp" width="48%" alt="术语工作区：按分类筛选的中英文术语列表">
  <img src="./assets/readme/panel-detail.webp" width="48%" alt="提示词详情浮层：展示正文，并提供填入、发送与复制正文操作">
</p>

### 打开插件

- 命令面板：搜索并运行 `matt工作台`（命令 `plugin.tern-workbench-panel.panel`）。
- 底部 dock 组件：首次安装后自动在 Tern 底部组件栏放置“matt工作台”卡片，显示技能包版本、提示词数与术语数；手动移除后，可用命令面板中的 `把工作台放进组件栏` 恢复。
- 命令面板中的 `技能速览` 与 `快速插入提示词` 提供快速选择，并把内容填入或发送给当前 agent。
- 面板按半窗口设计，完整操作在面板内完成。

### 五个工作区

| 工作区 | 能力 |
| --- | --- |
| 技能 | 只读浏览本机已安装的 Matt 技能包、cursor/plugins（pstack 与 cursor-team-kit）、[oil-dev-skills](https://github.com/oil-oil/oil-dev-skills) 与 [oil-skill-creator](https://github.com/oil-oil/oil-skill-creator) 外部技能；按泳道分组，在详情中查看摘要、描述与正文，一键填入或发送到就近 agent 输入框。 |
| 提示词 | 预置 44 条提示词模板，支持浏览、搜索、筛选、排序与编辑；支持自定义条目、详情浮层、填入/发送/复制，以及把提示词同步为 `~/.omp/agent/commands/<name>.md` 命令文件。 |
| 术语 | 浏览预置与自定义术语，按分类、标签、别名搜索；详情展示中英文名、定义、正文、来源与相关术语。术语不写命令文件。 |
| 任务板 | 只读浏览 GitHub Issues 或仓库内的 `.scratch` Markdown 任务板，提供票列表、地图详情、票详情、前沿与阻塞关系、评论/时间线以及本地票正文。 |
| 技能包 | 查看已发现的技能包来源、安装状态与版本信息，提供安装命令参考，不代替用户执行安装或升级。 |

通用交互：

- 顶部五个工作区标签：技能 / 提示词 / 术语 / 任务板 / 技能包。
- 列表条目直接打开详情浮层；编辑与手动排序进入整页视图。
- 页面滚离顶部后底部出现“回到顶部”；动作结果在 Tern 处于后台时发送系统通知，点击可回到对应 agent。
- Markdown 相对路径按仓库根目录（知识库/任务板）或技能目录（技能正文）解析，代码块 Run 使用同一目录。
- `oil-dev` 系列技能可选读取目标仓库 `AGENTS.md` 的 `oil-dev` 小节与 `~/.oil-dev/preferences.md`；未配置时按各技能默认档位执行。仓库级开发约定（L0–L3 命令、高风险与禁改目录、重构建范围、文件上限）由 `oil-govern` 根据 `audit_repo.py` 快照起草并经确认后写入 `AGENTS.md`，没有独立的配置文件生成脚本；个人偏好由 `oil-explore` 的 `scripts/preferences.py` 管理（`show/get/set/unset`），当前仅 `oil-explore` 读取。`oil-skill-creator` 独立收录在 oil 泳道，不读取该配置。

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
| 技能 | 只读本机技能包，不安装、不删除、不升级。 |
| 任务板 | GitHub 与本地 `.scratch` 都只读；本地票只打开文档视图。 |
| 提示词 | 同步到 `~/.omp/agent/commands/<name>.md`，且只删除插件命令清单中记录过的派生文件，不触碰用户手写的其他命令文件。 |
| 术语 | 永不写命令文件，永不绑定 `omp` 命令。 |
| 凭证 | 插件不保存 GitHub Token；GitHub 访问由本机 `gh` CLI 完成。 |
| 本地数据 | 提示词/术语库、任务板缓存、动作通道与组件状态保存在 Tern 的插件数据目录（Windows 通常为 `%LOCALAPPDATA%/Tern/plugin-data/tern-workbench-panel/kv.json`，由 Tern 按平台管理）。 |
| 网络 | 插件自身不发送遥测，也不直接发起网络请求。 |

## 环境要求

- [Tern](https://tern.sh)（本仓库在 Tern `1.0.4` 上开发与验证）。
- 使用 GitHub 任务板时，本机需安装并登录 `gh` CLI（`gh auth login`）。
- 使用技能工作区时，本机需已安装技能包（例如 [mattpocock-skills-zh](https://github.com/devcxl/mattpocock-skills-zh)、[oil-dev-skills](https://github.com/oil-oil/oil-dev-skills) 与 [oil-skill-creator](https://github.com/oil-oil/oil-skill-creator)）；插件只读取本机安装结果。
- 使用提示词命令同步与 agent 填入功能时，需要本机可用的 `omp` 环境与就近 agent 窗格。

## 更多文档

- [GLOSSARY.md](GLOSSARY.md)：领域术语与对象定义。
- [docs/adr/](docs/adr/)：架构决策记录。
- [docs/agents/tern-dev.md](docs/agents/tern-dev.md)：受控窗口、`ctl` 探测、日志与检查命令。
- [docs/agents/board-data.md](docs/agents/board-data.md)：任务板缓存、快照合并与查询方向不变量。

## 许可证

本仓库尚未附带许可证文件。公开可见不代表授予复制、修改或分发许可；如需开源授权，请先添加 `LICENSE`。
