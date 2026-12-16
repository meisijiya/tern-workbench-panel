---
id: flaky-test
name: 不稳定测试
nameEn: flaky test
aliases: 
labels: 回归/稳定性, 可复现
category: 测试
summary: 同一代码版本下多次运行结果时通过时失败的测试。
source: https://testing.googleblog.com/2016/05/flaky-tests-at-google-and-how-we.html
related: hermetic-test, test-fixture
---
## 为什么重要
不稳定测试指同一代码版本、同一测试多次运行时，结果却时通过时失败。危害不止是浪费一次重跑：团队会慢慢学会“失败就再跑一次”，真实回归被当成噪声忽略，整个测试套件的信号都在贬值。Google 的测试实践文章把这类测试列为需要专门治理的持续性问题。

## 怎么用
先确认失败是否可复现：固定随机种子、时钟与时区，隔离网络和文件系统，再重复运行看结果是否稳定。定位时重点检查共享状态、执行顺序依赖、异步等待和超时阈值——这些是结果随运行时刻变化的主要来源。修复后要在多次运行中验证稳定，而不是一次通过就宣布解决。

## 边界与反例
偶尔失败也可能暴露真实的并发或资源缺陷，不能一律当成“测试写得不好”，靠加长超时或自动重试掩盖。重试会让不稳定测试在报表上消失，却把误判风险留给了下游。反过来，完全确定性的测试也可能因为环境过于单调，而覆盖不到时序相关的问题。

## 延伸阅读
https://testing.googleblog.com/2016/05/flaky-tests-at-google-and-how-we.html
