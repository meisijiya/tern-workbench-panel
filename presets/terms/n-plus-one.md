---
id: n-plus-one
name: N+1 查询
nameEn: N+1 query
aliases: 
labels: 数据库, 性能
category: 后端
summary: 查 N 条记录后又逐条补查关联，查询放大。
source: https://learn.microsoft.com/en-us/ef/core/performance/efficient-querying
related: tail-latency
---
## 为什么重要
N+1 查询指先查出 N 条主记录，再对每条记录单独发一次查询取关联数据，总查询数变成 1+N。单次查询都很快，但在列表页或嵌套序列化时会被放大成数百次往返，延迟随数据量增长，是最常见的 ORM 性能陷阱之一。

## 怎么用
把“逐条取关联”改成批量取：一次查出全部主记录，再用一条（或少数几条）带 `IN` 的查询按外键取回关联数据，在内存里按 id 组装。开发时打开 SQL 日志，或在测试里统计单次请求的查询次数，为列表接口设一个上限，比只看响应时间更早暴露问题。

## 边界与反例
查询次数多不必然是 N+1：少量记录上的逐条查询可能比一次大 `IN` 更快，缓存命中时也无需合并。反过来，一次性 `JOIN` 可能因结果集行数膨胀而更慢，批量取回还要留意内存占用。该衡量的是往返次数与数据量的乘积，而非查询条数本身。

## 延伸阅读
https://learn.microsoft.com/en-us/ef/core/performance/efficient-querying
