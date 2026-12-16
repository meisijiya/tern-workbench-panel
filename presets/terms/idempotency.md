---
id: idempotency
name: 幂等
nameEn: idempotency
aliases: 
labels: 重试, API
category: 后端
summary: 同一请求执行多次与一次效果相同。
source: https://developer.mozilla.org/en-US/docs/Glossary/Idempotent
related: retry-storm
---
## 为什么重要
幂等描述的是同一请求执行一次和执行多次，对服务器状态产生相同的效果。它是重试的前提：客户端在超时后不确定请求是否已经到达，只有幂等的操作才能安全重发。HTTP 中 `GET`、`PUT`、`DELETE` 被定义为幂等，`POST` 不是，这个区别直接决定了哪些接口可以自动重试。

## 怎么用
设计写接口时，先问"重复提交会发生什么"：创建类操作可以用客户端生成的请求 ID 去重，更新类操作用整体覆盖代替增量累加。让操作基于目标状态而不是"再加一次"，例如把余额设为某个值，而不是加一笔金额。测试时连续发送同一请求两次，比较服务器状态而不是响应内容。

## 边界与反例
幂等不等于每次返回相同响应：第一次可能返回新建成功，重复请求返回已存在，状态却一致。它也不保证并发安全——两个不同的幂等请求交错执行，仍可能互相覆盖。带自增计数、追加日志或发送通知的操作天然不幂等，需要额外去重才能用于重试。

## 延伸阅读
https://developer.mozilla.org/en-US/docs/Glossary/Idempotent
