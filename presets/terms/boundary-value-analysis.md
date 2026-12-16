---
id: boundary-value-analysis
name: 边界值分析
nameEn: boundary value analysis
aliases: 
labels: 测试设计, 基础概念
category: 测试
summary: 取等价类边界及其邻近值设计测试，边界最易出错。
source: https://glossary.istqb.org/en_US/term/boundary-value-analysis
related: equivalence-partitioning
---
## 为什么重要
大量缺陷集中在取值范围的两端：刚好等于上限、比上限多一、空集合与单元素集合。只从区间内部取代表值，会漏掉这些最容易出错的比较和循环条件。边界值分析正是针对这类“差一”错误设计的取样方法。

## 怎么用
先做等价类划分，确定每个输入的有效与无效区间，再为每条边界取三个点：边界本身、边界内侧一个值、边界外侧一个值。数值大小、字符串长度、集合容量、时间窗口都可以这样取点；输出范围和状态上限同样适用。

## 边界与反例
这种方法依赖边界被正确识别，如果规格只写了“合理范围”而没给出具体数值，应先补规格再设计用例。对没有大小关系的离散输入，例如枚举值或颜色名，取邻近值没有意义，应改用等价类划分。

## 延伸阅读
https://glossary.istqb.org/en_US/term/boundary-value-analysis
