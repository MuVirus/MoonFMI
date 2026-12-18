# docs/ 代理入口

本文件供 AI 代理和维护者使用：登记 `docs/` 的直接子目录、写作规则和模板。读者入口是 [`README.md`](README.md)。

工程约定（`moon fmt` / `moon info` / `moon test`、依赖准入、文档删除即定稿）在仓库根目录的 [`../AGENTS.md`](../AGENTS.md)。

## 子目录

| 目录 | 放什么 | 不放什么 |
| --- | --- | --- |
| [`contract/`](contract/AGENTS.md) | 对外承诺：诊断码、CLI/JSON/退出码、版本与兼容政策 | 实现细节、内部类型 |
| [`design/`](design/AGENTS.md) | 架构与流程：分层、数据流、不变量、取舍 | 代码清单、字段枚举、命令矩阵 |
| [`standards/`](standards/AGENTS.md) | FMI 规范的阅读结论，随附官方 XSD 与头文件 | 我们的设计选择 |
| [`research/`](research/AGENTS.md) | 竞品与生态调研、依赖评估 | 已定方案（放 `design/`） |
| [`roadmap/`](roadmap/AGENTS.md) | 阶段、backlog、风险、发布清单 | 已完成事项的细节 |
| [`reports/`](reports/AGENTS.md) | 可重复的实测结果与证据 | 承诺（会过期，放 `contract/`） |
| [`guides/`](guides/AGENTS.md) | 面向任务的操作步骤 | 设计取舍、API 全表 |
| [`references/`](references/AGENTS.md) | 术语表、外部链接 | 项目内事实 |

## 规则

1. 每个目录都有 `README.md`（给人看）与 `AGENTS.md`（给代理看，登记文件与目录内规则）。新增文件先登记，再写内容。
2. 每个事实只有一个权威位置。跨文档引用用相对链接，不复制段落、表格或代码。
3. `design/` 图优先：一张 mermaid 图说清结构或时序，正文只写读图需要知道的不变量和取舍。除 mermaid 外不放代码块；需要看实现的地方链接到 `src/` 的具体文件。
4. `contract/` 是承诺：改动前先改代码与测试，同一提交里三处一致；新增诊断码、CLI 字段、退出码必须先更新这里。
5. 不写流水账：谁在哪天改了哪个文件、`moon test` 通过，都不进文档。决定写进 `contract/decisions.md`，证据写进 `reports/`，待办写进 `roadmap/backlog.md`。
6. 不用方位词（「上面」「见第 3 节」），直接给链接和锚点。
7. 改完文档跑 `moon run scripts/check-docs.mbtx --target native`：检查目录是否都有 `README.md` / `AGENTS.md`、相对链接是否可解析、代码块是否带语言标记、`design/` 是否只用 mermaid、mermaid 图的类型与引号是否合法。它已并入 `scripts/check.mbtx`。

## 模板

目录 `AGENTS.md`：

```md
# docs/<目录>

<一句话：本目录回答什么问题，谁该读>

| 文件 | 内容 |
| --- | --- |
| [`a.md`](a.md) | … |

## 规则

- 只写 …；不写 …（本目录特有的约束，三条以内）
```

目录 `README.md`：

```md
# <名称>

<一段定位：给谁、解决什么问题>

| 文件 | 内容 |
| --- | --- |
| [`a.md`](a.md) | … |

## 边界

- 不写 …（与相邻目录的分工，两三条）
```

新增子目录时：在 [`README.md`](README.md) 的目录表和本文件子目录表各加一行，再建该目录的 `README.md` 与 `AGENTS.md`。
