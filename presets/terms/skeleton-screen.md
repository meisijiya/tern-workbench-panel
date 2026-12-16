---
id: skeleton-screen
name: 骨架屏
nameEn: skeleton screen
aliases: 
labels: 加载, 感知性能
category: 前端
summary: 用内容形状占位替代空白等待。
source: https://www.nngroup.com/articles/skeleton-screens/
related: perceived-latency
---
## 为什么重要
骨架屏是在内容加载期间用与最终布局相近的灰色形状占位，替代空白或转圈。它让用户提前看到页面结构，把等待感知为「正在成形」而不是「卡住了」，同时避免内容到达时的布局跳动。对首屏依赖数据的界面，这是低成本的感知性能优化。

## 怎么用
按真实内容的结构画占位块：标题行、列表行、图片区域保持相同尺寸和间距。只在确实会加载的区域使用，加载完成后平滑替换为真实内容，并保证尺寸一致以避免跳动。加载时间很短时可以先不上骨架屏，直接渲染反而更快。

## 边界与反例
骨架屏不缩短真实加载时间，数据迟迟不来时它只会延长「假结构」的暴露。反例是占位形状和真实布局不一致，内容一到就整页重排。另一个坑是给骨架屏加脉冲动画却忽略减少动态偏好。

## 延伸阅读
https://www.nngroup.com/articles/skeleton-screens/
