---
id: cache-stampede
name: 缓存击穿（惊群）
nameEn: cache stampede
aliases: 
labels: 缓存, 并发
category: 后端
summary: 热点缓存过期瞬间大量请求同时回源。
source: https://aws.amazon.com/builders-library/caching-challenges-and-strategies
related: retry-storm
---
## 为什么重要
热点键的缓存一旦过期，原本被缓存挡住的请求会在同一瞬间全部转向后端，形成远高于平时的并发峰值，可能把数据库或下游服务压垮。它与普通未命中不同：单个未命中是常态，集中失效才是问题。

## 怎么用
常见做法是让同一键只有一个请求去回源，其余请求等待或先拿旧值，例如按 key 加互斥锁、用单飞合并请求；或者给过期时间加随机抖动，错开失效时刻。也可以在过期前异步刷新，避免出现真正的空窗。

## 边界与反例
需要注意，给每个键加锁会把热点变成串行瓶颈，抖动过期时间也只是降低而非消除同时失效的可能。

## 延伸阅读
https://aws.amazon.com/builders-library/caching-challenges-and-strategies
