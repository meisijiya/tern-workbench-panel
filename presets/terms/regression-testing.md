---
id: regression-testing
name: 回归测试
nameEn: regression testing
aliases: 
labels: 回归/稳定性, 基础概念
category: 测试
summary: 变更后重跑测试，确认未引入新缺陷或破坏原有功能。
source: https://glossary.istqb.org/en_US/term/regression-testing
related: golden-snapshot-test
---
## 为什么重要
回归测试是在改动之后重跑既有测试，确认没有破坏原本正常的行为。它保护的是「已经对的东西」，与验证新功能的测试目的不同。没有它，重构和小改动会悄悄积累缺陷，直到某次发布才暴露。

## 怎么用
维护一套可重复执行的测试集，按改动影响面挑选范围；核心路径每次全跑，边缘模块按依赖关系选跑。CI 里把它固定成合并门槛，失败时先定位是代码回归还是用例过时。修好一个缺陷后，补一条能复现它的用例进回归集。

## 边界与反例
回归集全绿只说明「测到的部分没坏」，没覆盖到的路径照样可能回归。反例是把不稳定测试反复重跑直到通过，掩盖真实回归。另一个误区是只增不删：用例长期失效却仍计入通过率，会给出虚假的安全感。

## 延伸阅读
https://glossary.istqb.org/en_US/term/regression-testing

