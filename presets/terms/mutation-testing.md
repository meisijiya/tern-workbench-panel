---
id: mutation-testing
name: 变异测试
nameEn: mutation testing
aliases: 
labels: 变异/故障, 覆盖率
category: 测试
summary: 向代码注入小变异，检验测试能否将其杀死以评估测试有效性。
source: https://martinfowler.com/bliki/MutationTesting.html
related: fault-injection, branch-coverage
---
## 为什么重要
变异测试不问测试有多少，而问测试是否真的能发现问题：工具对源码做小改动，比如翻转比较符、替换常量、删除语句，每个改动产生一个变异体；若测试套件仍然全绿，该变异“存活”，意味着断言或输入存在缺口。被杀死的变异体占多数的比例就是变异分数，用来衡量测试的有效性而非数量。

## 怎么用
先让测试跑在被测代码上，再运行变异工具，重点看存活的变异体而不是只看分数。逐个判断存活原因：是测试没覆盖、断言太弱，还是等价变异；为真实缺口补断言或用例，对确认为等价的变异显式忽略。适合放在关键模块或改动频繁的代码上，按增量运行以控制耗时。

## 边界与反例
变异分数不是越高越好，为了 100% 去杀等价变异只会写出无意义的测试。变异体只模拟工具定义的那几类小错误，杀不死真实的设计缺陷；成本随代码量和变异算子增长，全量运行往往不现实。测试本身不稳定时，存活判定也不可信。

## 延伸阅读
https://martinfowler.com/bliki/MutationTesting.html
