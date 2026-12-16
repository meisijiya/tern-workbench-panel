---
id: test-fixture
name: 测试夹具
nameEn: test fixture
aliases: 
labels: 可复现, 基础概念
category: 测试
summary: 测试前准备、测试后清理的固定数据与环境。
source: https://glossary.istqb.org/en_US/term/test-fixture
related: test-double, flaky-test
---
## 为什么重要
测试夹具把用例需要的初始状态固定下来：几行预置记录、一个临时目录、一份配置、一个已启动的服务。没有统一的准备与清理，用例之间会互相污染，失败也难以复现。

## 怎么用
在用例开始前准备最小够用的数据，结束后清理或回滚，让每个用例都从已知状态出发。夹具尽量靠近用例声明，一眼就能看出它依赖哪些数据。共享夹具应当只读，需要改动时改为每个用例独立创建。

## 边界与反例
夹具过大或与其他用例共享可变状态时，结果会依赖执行顺序，表现为随机失败。夹具数据过于理想化也会掩盖缺陷，因为真实数据根本长不成那样。夹具是被测逻辑的前置条件，不宜在其中写业务断言或分支。

## 延伸阅读
https://glossary.istqb.org/en_US/term/test-fixture
