---
id: reduced-motion
name: 减少动态
nameEn: reduced motion
aliases: 
labels: 可访问性, 动效
category: 前端
summary: 尊重系统“减少动态效果”偏好的适配。
source: https://developer.mozilla.org/en-US/docs/Web/CSS/@media/prefers-reduced-motion
related: 
---
## 为什么重要
减少动态是响应系统级 `prefers-reduced-motion` 偏好的适配。部分用户因前庭功能障碍，视差、缩放、大幅位移会引发眩晕或恶心，这个偏好就是他们表达「别动」的方式。忽略它不会报错，却会把一部分用户直接挡在门外。

## 怎么用
用媒体查询包住大幅动画，把位移、缩放、视差替换为淡入或瞬时切换；必要的状态变化保留，只去掉运动过程。可以集中写一条降级规则，也可以给关键组件提供无动画变体。测试时在系统设置里实际打开该偏好，走一遍主流程。

## 边界与反例
它不是「所有动画一律删掉」：加载指示、焦点提示仍需要可感知的变化，全删反而伤可用性。反例是只在首页加了查询，弹层和转场照旧大幅运动。系统偏好也不能代表每个用户的具体需求，必要时仍要提供应用内开关。

## 延伸阅读
https://developer.mozilla.org/en-US/docs/Web/CSS/@media/prefers-reduced-motion

