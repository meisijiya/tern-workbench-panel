# 0001：一个插件、一个块

## 决定

合并后的插件只有一个 block：`workbench`，KIND 为 `tern-workbench-panel.workbench`。

## 理由

两个 block 会带来两套 action bus、agent 绑定、dock 与状态面；面板通常只占半窗口，顶部再分两套导航会挤压内容。单块让工作区标签成为唯一导航。

## 后果

旧 `tern-matt-panel` 与 `tern-prompt-panel` 的 pane 保存状态无法迁移；只迁移 prompt 库数据。旧插件应停用。
