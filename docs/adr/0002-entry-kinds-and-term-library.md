# 0002：Entry 上层，Prompt / Term 两种 kind

## 决定

知识库共用 `library`、`catalog`、`filter`，但分类按 kind 作用域；Prompt 独有命令绑定，Term 独有别名、定义、来源与相关术语。

## 理由

两种条目的列表、搜索、排序、屏蔽与弹出详情高度相似；分类集合与命令语义不同。把差异留在 kind 层，避免复制整套 UI。

## 后果

术语永不写命令文件、永不绑定 omp 命令；Prompt 的同步逻辑只处理 `kinds.prompt`。
