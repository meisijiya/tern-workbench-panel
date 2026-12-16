---
id: focus-trap
name: 焦点陷阱
nameEn: focus trap
aliases: 
labels: 可访问性, 弹层
category: 前端
summary: 把键盘焦点限制在弹层内直至关闭。
source: https://www.w3.org/WAI/ARIA/apg/patterns/dialog-modal/
related: progressive-disclosure
---
## 为什么重要
焦点陷阱把键盘焦点限制在打开的弹层内部，直到弹层关闭才归还给页面。没有它，键盘和读屏用户按 Tab 会跑进弹层背后的内容，既看不到也操作不了当前对话框。W3C 的模态对话框模式把焦点管理列为弹层可访问性的核心要求之一。

## 怎么用
打开弹层时把焦点移到弹层内的第一个可交互元素或标题，关闭时恢复到打开之前的位置。Tab 走到最后一个可聚焦元素后回到第一个，Shift+Tab 反向循环，Escape 关闭是常见约定。弹层内如果没有可聚焦元素，焦点应落在弹层容器本身，而不是放任它逃到页面其他位置。

## 边界与反例
焦点陷阱只适用于真正的模态弹层；对非模态浮层或下拉菜单强行困住焦点，会让用户无法继续操作页面。它也不能替代可见的焦点样式、正确的语义角色和关闭按钮。实现时只拦截 Tab 而不处理 Shift+Tab 或程序化聚焦，焦点仍然会泄漏。

## 延伸阅读
https://www.w3.org/WAI/ARIA/apg/patterns/dialog-modal/
