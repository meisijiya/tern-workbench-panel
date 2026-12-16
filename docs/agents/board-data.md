# 任务板数据与缓存不变量

任务板的原始数据是 `state.openIssues` 与 `state.closedIssues`，显示数据是 `state.tickets` 与 `state.maps`。修改 `host.luau` 的任务板状态、缓存键或动作路由时，按下列约束核对；纯计算逻辑在 `src/lib/tracker/boardstate.luau`。

## 缓存

- 共享缓存键为 `tern.kv` 的 `issues_cache`，单槽保存一个仓库的快照：`{ repo, issues, fetchedAtSec, startedAtSec }`。
- 只有携带完整 open 结果的整轮刷新写入共享缓存，写入前通过 `boardstate.cacheRecord` 比较 `fetchedAtSec` 与 `startedAtSec`，新快照不能回退旧快照。
- `加载更多` 与仅重拉已关页只更新当前窗口内存快照，不写共享缓存，不推进 `fetchedAtSec`。
- 缓存回退由 `boardstate.applyCache` 判断：仓库不匹配、缓存无时间或比当前状态旧时拒绝；应用后重建 `state.tickets` / `state.maps` 并对账打开的详情浮层。
- 数据超过 2 小时（`STALE_SEC`）由 `fetchedAtSec` 判定过期；原地排序、加载更多、仅重拉已关页都不更新 `fetchedAtSec`。

## 快照合并

- open 先拉、closed 后拉；`boardstate.mergeIssues` 对重叠编号采用已关快照。
- closed reset 失败时保留旧快照（或回退缓存），不把新 open 与旧 closed 混合；首次加载无任何快照时才显示刚拉到的 open 侧。
- 已关页合并、去重、无新增停止与 `CLOSED_CAP` 截断统一由 `boardstate.mergeClosedPage` 计算。

## 查询方向与视图排序

- GitHub 查询固定按新到旧（`boardstate.QUERY_NEWEST = true`）；`boardstate.closedPlan` 使用固定方向，`closedSortNewest` 记录已加载已关页的实际方向。
- 降序/升序是视图状态 `state.sortNewest`，只影响 `src/lib/board/ui.luau` 的本地渲染顺序；不得传入 GraphQL 查询方向、分页游标或缓存时间。
- 切换排序不改 `loading` / `closedLoading`，不递增 `boardGen`；在途刷新继续完成。
- `fetchClosedPage` 在请求发出时记录方向并用于成功后写回 `closedSortNewest`。

## 在途请求与详情

- 新拉取、换仓库通过递增 `boardGen` 丢弃旧回调；重拉失败保留当前仓库快照。
- 快照重建后调用 `reconcileBoardDetail`：打开的票/地图重新绑定到新对象；整轮刷新或缓存回退时作废旧票正文与时间线并重拉；对象不存在时关闭浮层。

## 验证

- 纯状态：`bash test/build.sh /c/tools/luau/luau.exe` 中的 `boardstate` 用例。
- 宿主状态机：`python test/check_host_board.py /c/tools/luau/luau.exe`（由 `test/smoke.sh` 调用）。
- 核心文件类型：`python test/check_types.py <luau-analyze>`。脚本先对探针文件确认分析器可用；基线 `test/typecheck_baseline.json` 按文件与诊断消息计数，诊断消息新增或出现次数增加都会失败，行号变化不影响基线。
- 提交前运行 `bash test/smoke.sh`；CI 的 `check` workflow 同时运行 `build.sh` 与 `smoke.sh`。
