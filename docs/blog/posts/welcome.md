---
date: 2026-12-17
categories:
  - 随笔
---

# 开篇

站点改用 MaterialX 自带的 blog 插件。之后的文章放在 `docs/blog/posts/` 下，列表、归档和分类会自动生成，不用再手工维护索引。

<!-- more -->

## 写一篇新文章

1. 在 `docs/blog/posts/` 下新建一个 `.md` 文件
2. 文件开头写 front matter，至少包含 `date` 和 `categories`
3. 正文写完后，在合适位置插入 more 标记（HTML 注释形式），它之前的内容会成为列表页摘要

保存后本地预览自动刷新，推送到 GitHub 后自动部署。

## 可用的 front matter

| 字段 | 作用 |
| --- | --- |
| `date` | 文章日期，决定归档与排序 |
| `categories` | 分类，生成分类索引页 |
| `draft: true` | 草稿，列表页标红且不输出 |
| `pin: true` | 置顶到列表最前 |
| `slug` | 自定义 URL 路径 |
