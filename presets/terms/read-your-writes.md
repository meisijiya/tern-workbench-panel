---
id: read-your-writes
name: 读己之写
nameEn: read-your-writes
aliases: 
labels: 一致性, 会话
category: 后端
summary: 同一会话内读到自己刚写入的结果。
source: https://jepsen.io/consistency/models/read-your-writes
related: linearizability
---
## 为什么重要
读己之写是一条会话级一致性保证：客户端写入成功后，同一会话的后续读一定能看到这次写入。它直接决定用户提交表单后刷新是否还看到旧数据。相比线性化，它只约束自己写过的数据，成本低得多，是在主从复制下最常被要求的最低保证。

## 怎么用
先明确会话边界：是同一连接、同一 cookie 会话，还是同一用户。实现上通常把刚写完的请求粘到主库读，或记录写入版本号并要求副本至少追到该版本。验收时构造「写后立即读」的用例，在存在复制延迟的环境里跑。

## 边界与反例
它不保证读到别人刚写的数据，也不保证不同会话之间顺序一致；把它当成全局强一致会出错。反例是负载均衡把写后读打到滞后副本，且没有版本门槛。另一个坑是跨设备：换标签页或换端后会话已变，承诺不再适用。

## 延伸阅读
https://jepsen.io/consistency/models/read-your-writes

