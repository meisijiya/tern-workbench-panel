---
id: progressive-enhancement
name: 渐进增强
nameEn: progressive enhancement
aliases: 
labels: 兼容, 降级
category: 前端
summary: 先交付可用基线，再按能力增强体验。
source: https://developer.mozilla.org/en-US/docs/Glossary/Progressive_Enhancement
related: graceful-degradation
---
## 为什么重要
渐进增强把「内容能用」和「体验更好」拆成两层：先用语义化 HTML 或基础交互把核心流程跑通，再按浏览器能力叠加样式与脚本。它的价值在于失败是渐进的——脚本加载失败时用户仍能完成任务，而不是看到空白页。对需要长期维护的产品，这个约定也降低了重写界面的风险。

## 怎么用
先确定不依赖脚本也成立的最小路径：链接可点、表单可提交、内容可读。然后在此基础上加增强层，并把增强逻辑放在「能力检测通过」的分支里。评审时问一句：把 JS 关掉，这个流程还剩下什么？

## 边界与反例
它不等于为旧浏览器做两套实现，也不是推迟新功能的借口。反例是「基线」本身依赖框架挂载点——容器里没有内容，脚本一失败就全空。另一个常见误用是只在登录页做降级，核心流程仍单点依赖增强层。

## 延伸阅读
https://developer.mozilla.org/en-US/docs/Glossary/Progressive_Enhancement

