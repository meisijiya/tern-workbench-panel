---
id: hydration-mismatch
name: 水合不一致
nameEn: hydration mismatch
aliases: 
labels: SSR, 渲染, 调试
category: 前端
summary: 服务端与客户端首渲结果不一致。
source: https://react.dev/reference/react-dom/client/hydrateRoot
related: cls
---
## 为什么重要
水合不一致发生在服务端已经输出 HTML、客户端再用同一份组件树接管时：两边首次渲染出的结果对不上，React 无法直接复用现有 DOM。结果是这一段界面被丢弃并在客户端重新渲染，首屏复用带来的性能收益消失，交互也可能出现闪烁。

## 怎么用
排查时先在开发模式下看控制台报出的不一致位置，再检查那段渲染是否依赖了只有一端才有的值：当前时间、随机数、`window`、`localStorage` 等浏览器对象，以及随请求变化的语言或时区。常见修法是把这类值放到 `useEffect` 里在挂载后读取，或者让服务端与客户端读取同一份可序列化的数据。修复后重新对比两端输出，确认标记可以真正被复用。

## 边界与反例
只有真正在客户端执行水合的页面才会遇到这个问题；纯客户端渲染的应用没有服务端标记可比。差异出现在无关紧要的属性上时，界面可能看起来正常，但复用已经失败，不能据此认为没有不一致。修掉报错不等于修好原因：用随机 key 强制重新渲染只是绕开了复用，并没有让两端结果一致。

## 延伸阅读
https://react.dev/reference/react-dom/client/hydrateRoot
