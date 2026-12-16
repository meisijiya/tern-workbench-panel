---
id: equivalence-partitioning
name: 等价类划分
nameEn: equivalence partitioning
aliases: 
labels: 测试设计, 基础概念
category: 测试
summary: 将输入域划为若干等价类，每类取代表值设计测试。
source: https://glossary.istqb.org/en_US/term/equivalence-partitioning
related: boundary-value-analysis
---
## 为什么重要
输入域通常是无限的，逐值测试不可能。等价类划分假设同一类输入会走同一条处理路径、得到同一类结果，因此每类只取一个代表值，就能获得与遍历该类相同的信心。它把“测哪些值”的问题变成“输入空间分成哪几块”。

## 怎么用
从规格出发列出有效类和无效类：区间内、区间外、空值、格式非法、越界、权限不足等，每个类取一个代表值。无效类要单独设计用例，避免一个非法输入掩盖另一个。划分完成后通常再对每个类的边界补边界值，两者是互补的。

## 边界与反例
等价类必须来自规格而不是实现，否则实现里的错误分类会被原样复制进测试。它假设类内行为一致，若某分支对同类的不同值有不同处理，这个划分就是错的。只看代表值会漏掉边界上的错误，这正是需要边界值分析补位的原因。

## 延伸阅读
https://glossary.istqb.org/en_US/term/equivalence-partitioning
