---
id: feature-flag
name: 功能开关
nameEn: feature flag
aliases: 
labels: 发布, 开关, 灰度
category: 文书
summary: 用配置在运行时打开或关闭功能，解耦部署与发布。
source: https://martinfowler.com/articles/feature-toggles.html
related: graceful-degradation
---
## 为什么重要
功能开关把“部署代码”和“发布功能”拆成两个动作：代码可以先上线，功能由配置决定是否对用户打开。这让灰度发布、快速回滚和按用户群做实验成为可能，而不必为每次发布重走一遍部署流程。它把发布从一次性事件变成了可以逐步放大的过程。

## 怎么用
为每个开关写清它属于哪一类：发布开关在功能全量后应删除，实验开关只在实验期存在，权限类开关则可能长期保留。开关的判断要集中在一处，避免同一功能散落多处判断导致行为不一致。上线时先对小范围用户打开，观察指标后再扩大；出问题时关闭开关通常比回滚部署更快。

## 边界与反例
开关会长期留在代码里形成负担，组合越来越多也会让测试矩阵膨胀。一个已经全量打开很久却没人删除的开关，不再是发布工具，而是死代码。开关也不等于权限系统，不适合承载需要审计的业务规则。

## 延伸阅读
https://martinfowler.com/articles/feature-toggles.html
