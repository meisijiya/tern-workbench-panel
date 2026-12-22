# matt工作台

[![check](https://github.com/meisijiya/tern-workbench-panel/actions/workflows/check.yml/badge.svg)](https://github.com/meisijiya/tern-workbench-panel/actions/workflows/check.yml)

`tern-workbench-panel` 是一个 [Tern](https://tern.sh) 插件，把技能包浏览、提示词与术语库、wayfinder 任务板整合到同一个工作台：一个 block、一个底部 dock 组件、一套本地数据。

界面语言为中文，面向使用 Tern 与 `omp` 的中文开发者。

## 功能

| 工作区 | 能力 |
| --- | --- |
| 技能 | 只读浏览本机已安装的 Matt 技能包、cursor/plugins 与 [oil-dev-skills](https://github.com/oil-oil/oil-dev-skills) 外部技能；按泳道分组，在详情中查看摘要、描述与正文，一键填入或发送到就近 agent 输入框。 |
| 提示词 | 浏览、搜索、筛选、排序与编辑提示词模板；支持自定义条目、详情浮层、填入/发送/复制，以及把提示词同步为 `~/.omp/agent/commands/<name>.md` 命令文件。 |
| 术语 | 浏览预置与自定义术语，按分类、标签、别名搜索；详情展示中英文名、定义、正文、来源与相关术语。术语不写命令文件。 |
| 任务板 | 只读浏览 GitHub Issues 或仓库内的 `.scratch` Markdown 任务板，提供票列表、地图详情、票详情、前沿与阻塞关系、评论/时间线以及本地票正文。 |
| 技能包 | 查看已发现的技能包来源、安装状态与版本信息，提供安装命令参考，不代替用户执行安装或升级。 |

通用交互：

- 顶部五个工作区标签：技能 / 提示词 / 术语 / 任务板 / 技能包。
- 列表条目直接打开详情浮层；编辑与手动排序进入整页视图。
- 页面滚离顶部后底部出现“回到顶部”；动作结果在 Tern 处于后台时发送系统通知，点击可回到对应 agent。
- Markdown 相对路径按仓库根目录（知识库/任务板）或技能目录（技能正文）解析，代码块 Run 使用同一目录。

## 环境要求

- [Tern](https://tern.sh)（本仓库在 Tern `1.0.1` 上开发与验证）。
- 使用 GitHub 任务板时，本机需安装并登录 `gh` CLI（`gh auth login`）。
- 使用技能工作区时，本机需已安装技能包（例如 [mattpocock-skills-zh](https://github.com/devcxl/mattpocock-skills-zh) 与 [oil-dev-skills](https://github.com/oil-oil/oil-dev-skills)）；插件只读取本机安装结果，不安装、不升级技能。
- 使用提示词命令同步与 agent 填入功能时，需要本机可用的 `omp` 环境与就近 agent 窗格。

## 安装

从 GitHub 安装：

```bash
tern plugin install github.com/meisijiya/tern-workbench-panel
```

本地开发时使用链接模式：

```bash
git clone https://github.com/meisijiya/tern-workbench-panel
tern plugin link D:/path/to/tern-workbench-panel
tern plugin reload tern-workbench-panel
```

`tern plugin link` 从原位置加载插件；修改代码后执行 `tern plugin reload tern-workbench-panel`。使用安装副本更新时重新运行 `tern plugin install ... --force`。

首次启动会尝试从同级目录的 `tern-prompt-panel/kv.json` 导入旧提示词库并初始化动作序号，迁移只执行一次。如果本机仍启用旧的 `tern-matt-panel` 或 `tern-prompt-panel`，建议停用，避免同时同步命令文件或保留旧组件。

## 打开插件

- 命令面板：搜索并运行 `matt工作台` 打开面板（命令 `plugin.tern-workbench-panel.panel`）。
- 底部 dock 组件：首次安装后自动在 Tern 底部组件栏放置“matt工作台”卡片，显示技能包版本、提示词数与术语数；如果手动移除，可用命令面板中的 `把工作台放进组件栏` 恢复。
- 命令面板中的 `技能速览` 提供技能快速选择，并把技能命令填入或发送给当前 agent。
- 面板按半窗口设计；完整操作在面板内完成，不依赖额外浏览器页面。

## 任务板

任务板只读跟踪 work，不修改 issue、不写回任务票。

自动刷新间隔在任务板页的「自动刷新」下拉中选择，默认 5 分钟；设置存入插件 kv，对所有面板生效。只有当前聚焦且位于任务板页的面板才计时和拉取，后台面板不发起请求。

### GitHub Issues 后端

- 通过本机 `gh` CLI 读取当前仓库或选定仓库的 Issues、评论与时间线。
- 支持按标签/状态筛选、按新到旧查询、加载已关闭票页、查看地图与子票阻塞关系。
-- GitHub 数据超过 2 小时标记为过期；底部 `刷新` 执行全量重拉并更新缓存，且忽略失败冷却。
- `加载更多` 只追加已关闭票页，不推进数据时刻与共享缓存时刻；`降序` / `升序` 位于筛选栏，只改变当前视野的渲染顺序，不改变查询方向与分页游标。

### 本地 `.scratch` 后端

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

- 技能：只读本机技能包，不安装、不删除、不升级。
- 任务板：GitHub 与本地 `.scratch` 都只读；本地票只打开文档视图。
- 提示词：同步到 `~/.omp/agent/commands/<name>.md`，且只删除插件命令清单中记录过的派生文件，不触碰用户手写的其他命令文件。
- 术语：永不写命令文件，永不绑定 `omp` 命令。
- 凭证：插件不保存 GitHub Token；GitHub 访问由本机 `gh` CLI 完成。
- 本地数据：提示词/术语库、任务板缓存、动作通道与组件状态保存在 Tern 的插件数据目录（Windows 通常为 `%LOCALAPPDATA%/Tern/plugin-data/tern-workbench-panel/kv.json`，由 Tern 按平台管理）。
- 插件自身不发送遥测，也不直接发起网络请求。

更多领域术语见 [GLOSSARY.md](GLOSSARY.md)，架构决策见 [docs/adr/](docs/adr/)。

## 仓库结构

```text
host.luau                 # 宿主半边：状态、数据获取、视图节点树与事件路由
window.luau               # 窗口半边：命令、动作通道、底部组件与通知
src/lib/
  board/autorefresh.luau  # 任务板自动刷新间隔与计时判定
  board/ui.luau           # 任务板三视图与详情
  common/                 # 公共 UI/文本/工作区/浮层工具
  knowledge/              # 提示词与术语库、过滤、同步、迁移与命令文件
  skills/                 # 技能与技能包发现、泳道视图与浮层
  tracker/                # GitHub/本地 tracker、分页、筛选与纯状态模块
presets/                  # 随插件分发的提示词与术语
styles.css                # 插件样式（Tern CSS 子集）
plugin.toml               # 插件清单
tern.d.luau               # Tern 插件 API 类型声明（自动生成，不手改）
test/                     # 单元测试、宿主一致性测试、冒烟与 e2e
docs/                     # ADR、领域词汇与开发文档
```

关键文档：

- [docs/agents/tern-dev.md](docs/agents/tern-dev.md)：受控窗口、`ctl` 探测、日志、检查命令与代码入口。
- [docs/agents/board-data.md](docs/agents/board-data.md)：任务板缓存、快照合并、查询方向与详情对账不变量。
- [docs/agents/domain.md](docs/agents/domain.md)：领域文档消费方式。

## 开发

### 环境

- Luau `0.744`（CI 固定版本，包含 `luau.exe`、`luau-compile.exe`、`luau-analyze.exe`）。
- Git Bash（脚本使用 Bash 与 `cygpath`；CI 运行在 `windows-latest`）。
- Python 3（测试辅助脚本）。
- 端到端测试需要本机 Tern 可用。

### 检查命令

```bash
bash test/build.sh /c/tools/luau/luau.exe          # 核心单测 + 预设
bash test/smoke.sh                                 # 编译、类型基线、CSS、任务板测试、可选受控窗口
python test/check_board_fail.py /c/tools/luau/luau.exe   # 任务板失败分支
python test/check_host_board.py /c/tools/luau/luau.exe   # 宿主任务板一致性
python test/check_types.py /c/tools/luau/luau-analyze.exe # 核心文件类型检查与基线
bash test/e2e-local.sh --launch --fixture /d/omp/wt/local-fixture  # 自起窗口跑本地 e2e
bash test/e2e.sh --launch                          # 自起窗口跑 GitHub e2e（需要 gh 与技能包）
```

- `test/smoke.sh` 在找不到 `tern` 时只跑静态与宿主模拟检查；本机有 `tern` 时会在独立受控会话中开窗、打开工作台并扫描运行时日志，退出时清理该会话。
- 类型检查为增量护栏：`test/typecheck_baseline.json` 按文件与诊断消息计数保存现有基线，新增诊断会使脚本失败；运行 `python test/check_types.py --update-baseline <luau-analyze>` 可下调基线。
- 修改 `tern.d.luau` API 声明来源时使用 `tern plugin types .` 重新生成 `tern.d.luau`。

CI 配置见 [.github/workflows/check.yml](.github/workflows/check.yml)，在 `windows-latest` 上运行 `build.sh` 与 `smoke.sh`。

## 许可证

本仓库尚未附带许可证文件。公开可见不代表授予复制、修改或分发许可；如需开源授权，请先添加 `LICENSE`。
