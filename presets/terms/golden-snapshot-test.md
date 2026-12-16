---
id: golden-snapshot-test
name: 黄金/快照测试
nameEn: golden/snapshot test
aliases: golden test, snapshot test, 黄金测试, 快照测试
labels: 回归/稳定性, 测试预言
category: 测试
summary: 将输出与已批准的基准快照比对，防止非预期变化。
source: https://jestjs.io/docs/snapshot-testing
related: regression-testing
---
## 为什么重要
黄金/快照测试把一次被认可的输出保存为基准，之后每次运行都与基准比对，出现差异就让测试失败。它用很低的编写成本锁住大块输出——序列化结果、渲染树、生成的配置——从而在重构时发现非预期变化。Jest 的文档把它定位为一种防止界面或输出意外改变的回归手段。

## 怎么用
首次生成快照时要逐段审阅，确认它确实是期望结果，而不是把当前行为照抄下来。之后每次快照变化都要当作一次变更来读 diff，确认为本次修改的预期结果后再更新。快照要提交进仓库，保证本地和 CI 比较的是同一份基准。

## 边界与反例
快照测试只告诉你“输出变了”，不告诉你“输出错了”；把错误行为拍成快照，等于把 bug 固化下来。输出里带时间戳、随机 id 或环境相关字段时，快照会无意义地频繁失败。快照过大也会让人不再逐行审阅，退化成盲目点击更新。

## 延伸阅读
https://jestjs.io/docs/snapshot-testing
