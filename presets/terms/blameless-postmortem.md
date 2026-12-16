---
id: blameless-postmortem
name: 无责事故复盘
nameEn: blameless postmortem
aliases: 
labels: 复盘, 事故, 文化
category: 文书
summary: 复盘事故时聚焦系统与流程缺陷，不追责个人。
source: https://sre.google/sre-book/postmortem-culture/
related: adr
---
## 为什么重要
如果复盘会带来惩罚，参与者就会隐藏细节，而隐藏的细节恰恰是还原故障链条所必需的。把焦点放在系统与流程上，才能拿到完整的时间线和真实操作，进而找到可修改的结构性原因。无责的前提是信息完整，而不是让人免责了事。

## 怎么用
故障结束后尽快写复盘：按时间顺序记录发生了什么、当时掌握的信息、以及为什么那个操作在当时看起来合理，再列出哪些默认配置或流程缺口助长了错误。改进项要落到可验证的改动上，并写明负责人和期限。

## 边界与反例
无责不等于无后果：故意违规、隐瞒信息或反复忽视同一风险，仍应按制度处理，这属于管理问题，不靠复盘文档解决。另一种反例是把复盘写成事故经过的流水账，既没有分析，也没有可执行的改进项。

## 延伸阅读
https://sre.google/sre-book/postmortem-culture/
