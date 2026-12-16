---
id: debounce
name: 防抖
nameEn: debounce
aliases: 
labels: 事件, 性能
category: 前端
summary: 等事件静默一段时间后只执行一次。
source: https://css-tricks.com/debouncing-throttling-explained-examples/
related: throttle
---
## 为什么重要
输入框每敲一个字符就发一次请求，既浪费带宽，也会让后到的响应覆盖先到的结果。防抖把连续触发的事件合并：每次事件到来都重置计时器，只有静默了设定时长才真正执行一次。它把高频事件流变成“用户停下来之后的单次动作”。

## 怎么用
典型场景是搜索联想、窗口尺寸调整结束后的重算、表单自动保存。实现上保存一个定时器句柄，触发时先 `clearTimeout` 再 `setTimeout`；需要立即响应的场景可以用 leading 模式先执行一拍。时长要大于用户连续输入的间隔，又短到不让人感到迟滞。

## 边界与反例
如果事件以小于窗口的间隔持续到来，防抖函数可能永远不执行，表现为“功能没反应”。它也不适合需要周期性反馈的场景，比如滚动进度或拖拽中的实时更新，那里应该用节流。把防抖当成限流会出错：它不保证单位时间内最多执行几次，只保证最后一次。

## 延伸阅读
https://css-tricks.com/debouncing-throttling-explained-examples/
