---
id: combinatorial-testing
name: 组合测试（成对测试）
nameEn: combinatorial testing / pairwise testing
aliases: pairwise testing, 成对测试
labels: 测试设计, 覆盖率
category: 测试
summary: 覆盖参数取值的 t 元组合（常用 t=2），以少量用例发现交互缺陷。
source: https://csrc.nist.gov/projects/automated-combinatorial-testing-for-software
related: boundary-value-analysis
---
## 为什么重要
很多缺陷只在两个参数的特定取值同时出现时才暴露，逐个参数测试覆盖不到这种交互。组合测试把参数和取值列成表，要求每 t 个参数的取值组合至少出现一次，常用 t=2 即成对测试。用例数因此增长得远比全组合慢，却仍能命中大部分参数间的交互缺陷。

## 怎么用
先列出影响行为的参数和每个参数的取值，比如分辨率、浏览器、权限、语言、输入长度，再生成覆盖全部二元组合的用例集。每条生成的用例要配上断言或检查点，否则覆盖了组合却没有判断依据。取值数量差异很大时，可以对高风险参数提高组合强度到 t=3。

## 边界与反例
组合测试不覆盖三个及以上参数的联合交互，除非把 t 提到 3 以上。它也不处理取值间的约束，例如某权限下某字段不可编辑，这类非法组合要在建模阶段排除，否则会生成跑不通的用例。覆盖了组合不等于验证了行为，断言缺失时它只是一组被执行过的输入。

## 延伸阅读
https://csrc.nist.gov/projects/automated-combinatorial-testing-for-software
