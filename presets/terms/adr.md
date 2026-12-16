---
id: adr
name: 架构决策记录
nameEn: architecture decision record (ADR)
aliases: 
labels: 决策记录, 设计, 追溯
category: 文书
summary: 用短文记录一项架构决策的背景、选项与后果，随代码入库。
source: https://martinfowler.com/bliki/ArchitectureDecisionRecord.html
related: chestertons-fence
---
## 为什么重要
架构决策的背景会随时间散失，只留下代码结果；把选项、取舍和后果写成短文并与代码放在一起，后来的人才能理解当时为什么这样选择。可追溯性还能在准备推翻某个决定时，找回当年的约束条件。没有 ADR 的仓库并非没有决策，只是这些决策散落在聊天记录和个人记忆里。

## 怎么用
每做一项影响结构、依赖或运维方式的选择，就新建一个 ADR 文件放在仓库里，标题用编号加短名，正文写清问题、考虑过的选项、选定方案以及它带来的代价。一条 ADR 只讲一个决定，写完不再改写；被新决定取代时保留原文，并新增一条指向它。文件与代码一起评审和提交，决策才会跟随版本演进。

## 边界与反例
ADR 记录的是决策，不是设计文档或需求说明，把实现细节全部塞进去会让它难以扫描；反过来，只写一句“采用 X”而不写选项和后果，等于没有记录。事后补写的条目要标明是补记，不能伪装成当时就有的判断。

## 延伸阅读
https://martinfowler.com/bliki/ArchitectureDecisionRecord.html
