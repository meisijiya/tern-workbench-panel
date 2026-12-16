---
id: property-based-testing
name: 基于属性的测试
nameEn: property-based testing
aliases: PBT
labels: 生成式测试, 测试预言
category: 测试
summary: 用可执行属性描述输入应满足的约束，由工具生成大量输入验证。
source: https://hypothesis.readthedocs.io/en/latest/
related: test-oracle
---
## 为什么重要
基于属性的测试把「某几个输入得到某几个输出」换成「对所有合法输入都成立的关系」，让工具生成成百上千个输入去撞边界。它能命中人手工写用例时想不到的组合，失败后还能给出具体反例。对纯函数、编解码、序列化这类有清晰不变量的代码，投入产出比最高。

## 怎么用
先写策略（生成器）描述输入的合法范围，再写属性：往返编解码等价、排序后有序、加解密互逆。用 Hypothesis 之类的库跑，失败时读它收缩后的最小反例，把它固化成一条普通单元测试。属性本身仍要用少量例子测试来兜底。

## 边界与反例
属性写错时测试会一直绿——比如把「不崩」当成属性，等于没断言。生成器如果放过了非法输入，或依赖随机种子导致偶发失败，结论就不可信。它也不能替代针对具体业务规则的例子测试：属性只能验证你想到并写下来的关系。

## 延伸阅读
https://hypothesis.readthedocs.io/en/latest/

