---
id: branch-coverage
name: 分支覆盖率
nameEn: branch coverage
aliases: 
labels: 覆盖率, 基础概念
category: 测试
summary: 控制流图中已被执行分支占全部分支的比例。
source: https://glossary.istqb.org/en_US/term/branch-coverage
related: mutation-testing
---
## 为什么重要
语句覆盖率只说明某行被执行过，看不出判断条件是否只走了一个方向；分支覆盖率要求每个判定点的真、假两侧都被走到，因此能暴露只在单侧成立的逻辑错误。它衡量的是控制流的覆盖，而不是测试是否检查了结果。

## 怎么用
用带覆盖率统计的运行器跑测试，查看每个 `if`、循环和 `switch` 的每个出口是否被执行；列出未覆盖的分支，逐个判断是缺少用例还是存在不可达代码。把它和断言质量一起看，避免为了数字而补测试。

## 边界与反例
100% 分支覆盖率不代表逻辑正确：测试可以走遍两侧却不断言结果，短路求值还会让部分条件组合从未出现。反之，防御性分支和平台相关的不可达代码会让覆盖率永远到不了 100%，这时应显式排除并说明理由。

## 延伸阅读
https://glossary.istqb.org/en_US/term/branch-coverage
