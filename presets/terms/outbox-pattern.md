---
id: outbox-pattern
name: 发件箱模式
nameEn: outbox pattern
aliases: 
labels: 事务, 消息
category: 后端
summary: 业务事务同写 outbox 表，再由中继投递消息。
source: https://microservices.io/patterns/data/transactional-outbox.html
related: idempotency
---
## 为什么重要
在同一个事务里既改业务数据又发消息会遇到双写问题：事务提交后发消息可能失败，消息发出后事务又可能回滚。发件箱模式把待发消息先写进同库的 `outbox` 表，与业务变更同事务提交，再由独立中继读取该表投递，使“数据已改”和“消息已排队”原子地一起发生。

## 怎么用
在业务事务内插入一条 outbox 记录，写入负载、目标与状态，事务提交即视为消息已排队。中继进程轮询该表或订阅变更日志，按顺序投递，成功后标记已发送；失败要能重试并保持顺序，已发送记录定期清理。消费端必须幂等，因为中继通常只保证至少一次投递。

## 边界与反例
它保证消息不丢，不保证只投一次，也不保证消费端处理成功，所以仍需幂等与重试。中继轮询会带来空转和端到端延迟，订阅变更日志则绑定具体数据库能力。若 outbox 与业务数据不在同一事务边界（比如跨库），原子性假设就不成立；表只增不删也会拖慢写入。

## 延伸阅读
https://microservices.io/patterns/data/transactional-outbox.html
