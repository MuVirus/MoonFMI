# 文档目录树

`docs/` 是一棵树，不是一个堆。每个目录回答一个不同的问题，入口文件按读者分成两份。

## 目录分工

| 目录 | 回答什么 | 读者 |
| --- | --- | --- |
| `docs/` | 从哪开始读 | 所有人 |
| `docs/contract/` | 对外承诺什么 | 使用者、脚本作者 |
| `docs/design/` | 系统怎么组成、为什么 | 实现者 |
| `docs/standards/` | 规范怎么说 | 实现者 |
| `docs/research/` | 别人怎么做、为什么选这条路 | 选型与评审 |
| `docs/roadmap/` | 接下来做什么、风险在哪 | 维护者 |
| `docs/reports/` | 实测到了什么 | 维护者、评审 |
| `docs/guides/` | 我要做成 X，怎么一步步做 | 使用者 |
| `docs/references/` | 术语与外部链接 | 所有人 |

判断一份内容该放哪：它是**承诺**（contract）、**结构**（design）、**标准事实**（standards）、**依据**（research）、**计划**（roadmap）、**测量**（reports）、**步骤**（guides）还是**名词**（references）。都不是，就不要写。

## 每目录两份入口

- `README.md` 给人看：一段定位、文件表、与其他目录的边界。
- `AGENTS.md` 给代理看：文件表、本目录特有的三条以内规则、写作模板。
- 两者都不复制上层内容：上层只有目录表和分工，具体文件只在本目录登记。
- 新增目录：先在 `docs/README.md` 的目录表与 `docs/AGENTS.md` 的子目录表各加一行，再建两份入口。

## 命名

- 文件名用英文小写加连字符，一望即知主题：`master-algorithm.md`、`release-checklist.md`。
- 不按日期命名，不建 `misc/`、`notes/`、`tmp/`。
- 报告与生成物保留原始名字（CSV、PNG、上游 `README.md`）。

## 检查

`moon run scripts/check-docs.mbtx --target native`：目录是否都有两份入口、相对链接是否可解析、代码块是否带语言标记、`design/` 是否只用 mermaid、mermaid 图的类型与引号是否合法。
