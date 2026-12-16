---
id: chestertons-fence
name: 切斯特顿栅栏
nameEn: Chesterton's fence
aliases: Chesterton's Fence
labels: 重构, 决策, 保守
category: 其他
summary: 拆掉一道栅栏前，先弄清它为什么被立起来。
source: https://hackerlaws.dev/chestertons-fence
related: adr
---
## 为什么重要
现有实现里那些看似古怪的约束，往往对应着某个真实发生过的问题，只是原因没有写在代码旁边。在弄清楚这道栅栏挡住什么之前就拆除，等于让历史故障重新变得可能。

## 怎么用
遇到看起来多余的分支、限制或配置时，先查提交历史、工单和相关讨论，确认它当初解决的是什么问题；找不到记录时，先补测试或观测手段再动手。把调查结论写进提交信息或 ADR，让下一个人不必重复同样的考古。

## 边界与反例
这条原则不是反对重构：如果栅栏对应的风险已经消失，比如旧依赖被移除或平台缺陷已修复，拆除就是正确做法，前提是能说明理由。把它当作“祖传代码不可动”的借口，只会让真正的技术债一直留着。

## 延伸阅读
https://hackerlaws.dev/chestertons-fence
