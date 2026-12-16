---
id: test-double
name: 测试替身
nameEn: test double
aliases: mock, stub, fake, spy
labels: 测试替身, 基础概念
category: 测试
summary: 替代真实依赖以隔离被测对象的桩、假件、mock 等统称。
source: https://martinfowler.com/bliki/TestDouble.html
related: test-fixture
---
## 为什么重要
测试替身是在被测对象与真实依赖之间插入的可控替代品，让测试不必启动数据库、网络或第三方服务。它使测试跑得快、结果稳定，也让超时、异常返回这类难以触发的场景变得可构造。

## 怎么用
按需要控制的行为选类型：只返回固定值的桩（stub）、记录调用供断言的 spy、以期望交互来验证的 mock、有简化实现但可用的 fake。替身越简单越好，只在断言真正关心的边界上使用。如果替身开始复制真实依赖的逻辑，通常说明这段应该改成集成测试。

## 边界与反例
替身返回的是你写下的假设，真实依赖一旦与之不符，测试通过而线上失败。过量使用 mock 会让测试与实现细节耦合，重构时大量用例无谓地失败。它也无法替代对真实协议、事务和并发行为的验证，这些仍需真实依赖或专门的集成环境。

## 延伸阅读
https://martinfowler.com/bliki/TestDouble.html
