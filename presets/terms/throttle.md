---
id: throttle
name: 节流
nameEn: throttle
aliases: 
labels: 事件, 性能
category: 前端
summary: 固定时间窗内最多执行一次。
source: https://css-tricks.com/debouncing-throttling-explained-examples/
related: debounce
---
## 为什么重要
节流约束的是一段时间内的执行次数上限：无论事件触发多密集，固定窗口内最多执行一次。它常用于滚动、窗口缩放、鼠标移动这类高频事件，避免每来一次事件就算一次或渲染一次。

## 怎么用
先确定允许的最小间隔，再选择在窗口开头（leading）还是结尾（trailing）执行，必要时两者都要。需要即时反馈的交互用 leading，需要拿到最终值的用 trailing。与防抖的差别在于：节流会周期性执行，防抖只在事件停止后才执行。

## 边界与反例
固定窗口节流会让执行时刻与真实状态错位，例如滚动结束时的最后位置可能没被处理。它不减少真正的工作量，如果开销在渲染或请求本身，仍需合并与缓存。间隔设得太小等于没节流，设得太大又会让交互显得迟钝。

## 延伸阅读
https://css-tricks.com/debouncing-throttling-explained-examples/
