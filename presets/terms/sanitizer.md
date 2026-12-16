---
id: sanitizer
name: 消毒器
nameEn: sanitizer
aliases: ASan, UBSan
labels: 安全, 调试/归约
category: 测试
summary: 编译期插桩加运行时库，检测越界、释放后使用等内存错误。
source: https://clang.llvm.org/docs/AddressSanitizer.html
related: fuzzing
---
## 为什么重要
消毒器是编译期插桩加运行时库的组合，用来在程序运行中抓内存错误：越界访问、释放后使用、重复释放等。它把「结果看起来正常、其实已破坏内存」的隐性问题变成一次明确的报错。对 C/C++ 这类没有内存安全的语言，它是发现真实缺陷最直接的手段之一。

## 怎么用
在测试或模糊测试构建里同时打开 AddressSanitizer 的编译选项和链接选项，用带插桩的二进制跑用例；报错会给出访问点、分配点和释放点的调用栈。配合模糊测试持续跑，让输入不断触发新路径。不要把它带进生产构建，开销和内存占用都不合适。

## 边界与反例
ASan、UBSan、TSan 各查一类问题，不能互相替代：ASan 主要抓内存访问，UBSan 抓未定义行为，TSan 抓数据竞争。反例是只在本地偶尔跑一次，缺陷藏在没被执行的分支里。插桩也会改变时序，可能掩盖部分竞争问题，需要换工具复核。

## 延伸阅读
https://clang.llvm.org/docs/AddressSanitizer.html

