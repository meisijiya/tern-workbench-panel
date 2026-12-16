---
id: retry-storm
name: 重试风暴
nameEn: retry storm
aliases: 
labels: 故障, 重试
category: 后端
summary: 失败重试自我放大，压垮依赖服务。
source: https://learn.microsoft.com/en-us/azure/architecture/antipatterns/retry-storm/
related: circuit-breaker, backpressure
---
## 为什么重要
重试风暴是失败重试自我放大的反模式：依赖变慢后，客户端纷纷重试，把本已过载的服务压得更慢，进而触发更多重试。它常出现在故障初期——系统不是被第一波流量打垮，而是被第二波重试打垮。

## 怎么用
把重试当作有预算的资源：指数退避加随机抖动，限制最大次数和总时长，并在服务端统一收口。对非幂等操作先做幂等键再谈重试；对 4xx 这类确定性失败直接放弃。用熔断器在失败率超阈值时快速失败，给下游留恢复窗口。

## 边界与反例
不是所有错误都值得重试：参数错误、鉴权失败重试多少次都一样。反例是客户端和服务端各配一层重试，次数相乘；或所有请求共用同一退避间隔，重试本身变成同步脉冲。没有抖动的固定退避会把流量重新聚成尖峰。

## 延伸阅读
https://learn.microsoft.com/en-us/azure/architecture/antipatterns/retry-storm/

