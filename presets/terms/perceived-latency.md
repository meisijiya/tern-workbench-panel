---
id: perceived-latency
name: 感知延迟
nameEn: perceived latency
aliases: 
labels: 性能, 感知
category: 前端
summary: 用户主观感到的等待时长，常短于实际耗时。
source: https://www.nngroup.com/articles/response-times-3-important-limits/
related: optimistic-ui
---
## 为什么重要
感知延迟是用户主观感到的等待时长，由反馈、进度和内容出现的节奏决定，而不只由服务端耗时决定。同样的实际耗时，先出现骨架或即时状态变化会让等待显得更短，无反馈的空白则让人高估时长。因此优化感知延迟与优化真实性能是两条不同的路径。

## 怎么用
把等待切成可感知的段：点击后立即给出状态变化，长任务显示进度或分阶段结果，先渲染首屏可用内容再补全次要部分。用真实网络条件下的可用性测试观察用户何时开始怀疑卡死，而不是只看性能面板上的毫秒数。对超过预期的等待，提前给出预计时间或可取消的操作。

## 边界与反例
感知延迟短不等于系统快：用动画掩盖真实卡顿，会让操作在关键时刻失败。反过来，用户已感到即时反馈时，毫秒级的真实优化收益有限。只在实验室低延迟网络下评估会得出失真结论；感知延迟也不能替代对超时、错误和重试路径的设计。

## 延伸阅读
https://www.nngroup.com/articles/response-times-3-important-limits/
