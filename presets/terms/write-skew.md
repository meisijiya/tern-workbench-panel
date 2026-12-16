---
id: write-skew
name: 写偏斜
nameEn: write skew
aliases: 
labels: 并发, 隔离
category: 后端
summary: 并发事务各读旧快照写不同行，破坏不变量。
source: https://www.postgresql.org/docs/current/transaction-iso.html
related: linearizability
---
## 为什么重要
写偏斜发生在两个并发事务各自基于旧快照做判断、却分别写入不同行的时候：单看每个事务都满足约束，合起来却破坏了跨行的不变量。它说明行级锁加快照读并不足以保证业务层面的正确性。

## 怎么用
先找出业务约束跨越了哪些行或记录，再确认当前隔离级别是否真的能阻止这类交叉写入。需要严格保证时使用可串行化隔离，并准备好处理序列化失败后的重试。也可以把检查改成显式加锁或唯一约束，让冲突在数据库层暴露出来。

## 边界与反例
在可重复读或快照隔离下写偏斜仍可能出现，即使每个事务单独运行都正确，因此“测试里没报错”不能证明隔离级别够用。并非所有并发异常都叫写偏斜，丢失更新和幻读的成因与修复方式不同。单纯加行锁只在两个事务写同一行时才起作用，而写偏斜的写入恰好是分开的。

## 延伸阅读
https://www.postgresql.org/docs/current/transaction-iso.html
