---
id: graceful-degradation
name: 优雅降级
nameEn: graceful degradation
aliases: 
labels: 容错, 降级
category: 前端
summary: 先做完整体验，旧环境下降级仍可用。
source: https://developer.mozilla.org/en-US/docs/Glossary/Graceful_degradation
related: progressive-enhancement
---
## 为什么重要
优雅降级指完整功能在受限环境中仍能以可用的简化形式运行，而不是直接坏掉。它把“支持旧环境、弱网络或缺失能力”从一次性兼容补丁变成设计约束：核心任务始终可以完成，增强效果按环境能力叠加。MDN 的术语条目把它与渐进增强对照，强调先保证基础可用性。

## 怎么用
先确定不可牺牲的核心路径——表单能提交、内容能读、导航能用——再决定哪些效果属于增强层。用能力检测而不是浏览器嗅探来决定是否启用增强，降级逻辑才不会随环境名单过时。降级路径要单独测试，否则它会在发布后第一次真正被用到时才暴露问题。

## 边界与反例
优雅降级不承诺功能永远可用：依赖彻底失效时，正确的做法可能是明确的错误提示，而不是假装成功。把所有兼容成本都塞进运行时的条件判断，会让代码难以维护；有时明确的“不支持”比半残的降级体验更诚实。它也不能替代可访问性要求，读屏和键盘路径在完整版本里就得成立。

## 延伸阅读
https://developer.mozilla.org/en-US/docs/Glossary/Graceful_degradation
