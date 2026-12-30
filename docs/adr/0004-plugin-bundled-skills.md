# 0004：插件内置 fork 技能与按需启用

## 决定

- 22 个适配技能（18 个来自 `cursor/plugins` 的 pstack 与 cursor-team-kit，4 个来自 oil 系列）随插件放在 `vendor/skills/<name>/`，`vendor/upstreams.json` 记录固定上游 repo、路径、ref、baseCommit、`source` 源链接、许可与 licensePath；每个技能目录带一份 MIT `LICENSE`。
- 运行时以 `vendor/skills/` 为唯一权威。技能面板展示 manifest 中可用的内置技能（SKILL.md 缺失、无效或与 Matt 同名时告警并跳过），默认不启用；运行时读 vendor manifest 与本地文件，不读取用户本机副本，也不回退本机副本。
- 启用是用户显式动作：把 `~/.omp/agent/skills/<name>` 设为指向 `vendor/skills/<name>` 的技能链接（Windows junction / POSIX symlink）。停用只删除经类型与目标二次验证的托管链接；真实目录、文件、断链与指向他处的链接一律视为同名冲突，不自动覆盖或删除。状态探测同时覆盖其它 omp 用户级技能目录 `~/.agents/skills`、`~/.claude/skills`，任一路径存在同名副本即判冲突。冲突由用户显式处理：「卸载已安装」删除冲突副本（真实目录递归删除，链接只删链接本身），「卸载并启用」接管后创建托管链接；组级提供「接管冲突并启用」与「卸载冲突副本」。
- 插件加载、升级与刷新都不联网、不自动更新、不自动重连或创建链接。`scripts/sync_skills.py` 只供维护者更新 `vendor/` 副本：`--check` 离线校验，`--sync` 解析 ref、浅取上游并做三方合并；冲突时写 `pendingCommit`，二进制冲突同时记录 `pendingConflicts`（路径与未解决文件哈希），再次 `--sync` 要求先消除冲突标记或替换未解决的二进制文件。
- 4 个单技能包（`answer-me-with-html`、`find-skills`、`taste-skill`、`vibehub`）继续只探测本机安装，不进入 vendor；已安装且能定位到 `SKILL.md` 时，其技能进入技能页并在详情标注来源。
- 配置边界：Matt 负责项目级规范、issue tracker、分诊标签与领域文档（`docs/agents/`、`GLOSSARY.md`、`docs/adr/`）；`AGENTS.md`（没有时回退 `CLAUDE.md`）的 `oil-dev` 小节与 `~/.oil-dev/preferences.md` 只服务 oil 系列自带脚本（后者只由 `oil-explore` 读取）；两套配置并存、不互抄，读取方清单见 README。

## 收录与重叠结论

全部 22 个技能保留，不新增收录；保留理由、重叠候选结论与未收录技能引用映射见 README「内置技能与技能包」一节。

## 理由

技能视图原先依赖用户机器的 `~/.agents/skills`、`~/.omp/agent/skills`、`~/.claude/skills` 与其他安装目录，跨技能引用、许可证与配置边界散落在用户环境里。vendor 副本让插件自身可复现、可审计；默认不启用避免替用户改变 agent 可见能力；显式链接暴露把启用/停用的写边界收敛到 `~/.omp/agent/skills/<name>` 这一个暴露点。

## 后果

- 插件安装包必须随插件目录带入 `vendor/`；用户启用前技能不进入 agent 技能列表。
- 若用户已在 `~/.omp/agent/skills/<name>` 放了同名副本，面板显示同名冲突并且不覆盖；需用户自行处理。
- 上游更新不会自动发生：维护者修改 `vendor/upstreams.json` 的 `ref` 后运行 `scripts/sync_skills.py --sync`，解决冲突并再次同步，把 `pendingCommit` 提升为 `baseCommit`。
- Windows 启用/停用依赖系统 `powershell.exe`；缺失时保持原状态并报告，不改用受路径引号影响的拼接命令。
