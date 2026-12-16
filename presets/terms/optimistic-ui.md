---
id: optimistic-ui
name: 乐观 UI
nameEn: optimistic UI
aliases: 
labels: 状态, 交互, 网络
category: 前端
summary: 先按成功更新界面，失败再回滚。
source: https://react.dev/reference/react/useOptimistic
related: perceived-latency
---
## 为什么重要
乐观 UI 假设写操作会成功，先在本地把界面更新成成功后的样子，再异步发出请求，失败时回滚并提示。它把等待从用户的感知里去掉，让点赞、勾选、发送这类高频操作显得即时，代价是必须处理回滚、临时数据和并发覆盖。

## 怎么用
为每次操作保存可撤销的前置状态和一个临时 id，请求返回后用服务端结果替换临时数据，失败则恢复快照并给出可重试的提示。对可能冲突的操作做串行化或版本校验，避免两个乐观更新互相覆盖；只对失败概率低、回滚代价小的操作采用。

## 边界与反例
乐观 UI 不适用于不可逆或高价值操作，比如支付和删除账户：一旦失败，用户已经按成功的结果行动了。回滚本身也可能失败或造成闪烁，服务端返回的 id、时间戳与本地临时值不一致时，列表顺序和引用会错乱。网络极慢时它只是把等待藏起来，并未减少总耗时。

## 延伸阅读
https://react.dev/reference/react/useOptimistic
