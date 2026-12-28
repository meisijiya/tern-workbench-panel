# 0004：插件内置 fork 技能与按需启用

## 决定

- 22 个适配技能（18 个来自 `cursor/plugins` 的 pstack 与 cursor-team-kit，4 个来自 oil 系列）随插件放在 `vendor/skills/<name>/`，`vendor/upstreams.json` 记录固定上游 repo、路径、ref、baseCommit、许可与 licensePath；每个技能目录带一份 MIT `LICENSE`。
- 运行时以 `vendor/skills/` 为唯一权威。技能面板始终展示这 22 个技能，但默认不启用；运行时读 vendor manifest 与本地文件，不读取用户本机副本，也不回退本机副本。
- 启用是用户显式动作：把 `~/.omp/agent/skills/<name>` 设为指向 `vendor/skills/<name>` 的技能链接（Windows junction / POSIX symlink）。停用只删除经类型与目标二次验证的托管链接；真实目录、文件、断链与指向他处的链接一律视为同名冲突，不覆盖、不删除、不自动清理用户副本。
- 插件加载、升级与刷新都不联网、不自动更新、不自动重连或创建链接。`scripts/sync_skills.py` 只供维护者更新 `vendor/` 副本：`--check` 离线校验，`--sync` 解析 ref、浅取上游并做三方合并；冲突时写 `pendingCommit` 并在 `--check` 与再次 `--sync` 中要求先消除冲突标记。
- 4 个单技能包（`answer-me-with-html`、`find-skills`、`taste-skill`、`vibehub`）继续只探测本机安装，不进入 vendor。
- 配置边界：目标仓库 `AGENTS.md` 中标题含 `oil-dev` 的小节只服务 oil 系列自带脚本（`oil-explore` 的 `repo_map.py`、`oil-refactor` 的 `refactor_check.py`、`oil-govern` 的 `audit_repo.py`）；Matt 技能仍用 `docs/agents/`、`GLOSSARY.md`、`docs/adr/`。`~/.oil-dev/preferences.md` 只由 `oil-explore` 读取，不是整个 oil 系列共用；两套配置并存、不互抄；`oil-skill-creator` 不读这两套配置。

## 收录与重叠结论

全部 22 个技能保留，不新增收录：

| 技能 | 结论与理由 |
| --- | --- |
| `thermo-nuclear-code-quality-review` | 保留。手动触发的严格结构维护性审计，可与 `code-review`（规范+规格双轴）和 `oil-refactor`（实际做等价重构）串联，不替代二者。 |
| `pr-review-canvas` | 保留。产出可交互 HTML PR 走查页，不是 `code-review` 的结论也不是 `get-pr-comments` 的意见清单。 |
| `make-pr-easy-to-review` | 保留。整理历史、PR 描述与审阅入口，发生在评审前，不是 `pr` 的创建动作或 `code-review`。 |
| `deslop` / `unslop` | 均保留：前者清代码 diff 的 AI 痕迹，后者清文章 AI 腔。 |
| `fix-ci` / `loop-on-ci` | 均保留：前者定位并修复失败检查，后者持续盯 PR 检查到通过。 |

未收录技能引用已映射到已收录或已安装技能：`oil-research` → `research`，`oil-plan` → `grilling` + `to-spec`（收尾合入衔接 `pr`），`oil-bug-fix` → `diagnosing-bugs`，`oil-code-review` → `code-review`，`arena` 去掉技能名改写成多模型合并回答，`blast-radius` 只保留 `why`。

## 理由

技能视图原先依赖用户机器的 `~/.agents/skills`、`~/.omp/agent/skills`、`~/.claude/skills` 与其他安装目录，跨技能引用、许可证与配置边界散落在用户环境里。vendor 副本让插件自身可复现、可审计；默认不启用避免替用户改变 agent 可见能力；显式链接暴露把启用/停用的写边界收敛到 `~/.omp/agent/skills/<name>` 这一个暴露点。

## 后果

- 插件安装包必须随插件目录带入 `vendor/`；用户启用前技能不进入 agent 技能列表。
- 若用户已在 `~/.omp/agent/skills/<name>` 放了同名副本，面板显示同名冲突并且不覆盖；需用户自行处理。
- 上游更新不会自动发生：维护者修改 `vendor/upstreams.json` 的 `ref` 后运行 `scripts/sync_skills.py --sync`，解决冲突并再次同步，把 `pendingCommit` 提升为 `baseCommit`。
- Windows 启用/停用依赖系统 `powershell.exe`；缺失时保持原状态并报告，不改用受路径引号影响的拼接命令。
