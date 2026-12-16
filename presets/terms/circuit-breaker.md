---
id: circuit-breaker
name: 熔断器
nameEn: circuit breaker
aliases: 
labels: 容错, 降级
category: 后端
summary: 失败率超阈值即快速失败，半开后探测恢复。
source: https://martinfowler.com/bliki/CircuitBreaker.html
related: retry-storm
---
## 为什么重要
依赖持续失败时，逐个发出的请求会耗尽调用方的线程和连接，同时把压力继续压向已经过载的下游。熔断器在失败率达到阈值后直接返回失败，既让调用方快速得到结果，也给下游留出恢复的时间。

## 怎么用
为每个远程依赖设定失败阈值、统计窗口和打开时长；打开期间不发起真实调用，时间到了进入半开状态，只放少量探测请求通过，成功则关闭，失败则重新打开。打开状态下返回的错误要能和业务失败区分开，避免调用方误判。

## 边界与反例
阈值过于敏感会让偶发抖动触发熔断，反而降低可用性；只统计错误而不区分慢调用，也会漏掉延迟型故障。熔断器不修复根因，它只是止损，还需配合超时、重试预算和容量规划。

## 延伸阅读
https://martinfowler.com/bliki/CircuitBreaker.html
