---
id: backpressure
name: 背压
nameEn: backpressure
aliases: 
labels: 流控, 过载
category: 后端
summary: 消费端反向施压，迫使生产端降速。
source: https://github.com/reactive-streams/reactive-streams-jvm
related: retry-storm
---
## 为什么重要
生产速度长期高于消费速度时，请求会在一层层的队列里堆积，最终以内存耗尽或延迟暴涨的方式崩溃。背压把消费端的处理能力反馈给生产端，让流量在源头被限制，而不是在缓冲区里积压。没有背压的系统，过载的后果总是推迟出现，因而更难定位。

## 怎么用
在流式接口里显式定义“下游要多少、上游才发多少”的协议，例如 Reactive Streams 的 `request(n)` 语义；有界队列满时选择阻塞、丢弃或拒绝，并把这一信号暴露给调用方。验证是否真的有背压，要看压力能否一路传回最上游的生产者，而不是只看某一层是否设了队列上限。

## 边界与反例
无限缓冲不是背压，它只是把过载延后到内存耗尽的那一刻。上游无法被减速时，例如外部客户端持续推送，接收方只能靠丢弃、限流或降级保护自己，此时声称“有背压”名不副实。

## 延伸阅读
https://github.com/reactive-streams/reactive-streams-jvm
