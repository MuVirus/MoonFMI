# MoonFMI 文档

MoonFMI 用 MoonBit 实现 FMI 2.0.4 / 3.0.2 工具链：打开 FMU、解析与校验模型描述、跑 CS/ME/SE 仿真、导出 FMU，并提供 `moonfmi` 命令行。

本目录回答「为什么这么设计、承诺了什么、怎么验证过」。代码怎么用见仓库根目录的 README 与 [`../examples/`](../examples/README.md)。

## 目录

| 目录 | 回答什么问题 |
| --- | --- |
| [`contract/`](contract/README.md) | 对外承诺什么：诊断码、CLI 与 JSON、版本兼容政策 |
| [`design/`](design/README.md) | 系统怎么组成、数据怎么流动、为什么这样分层 |
| [`standards/`](standards/README.md) | FMI 规范怎么读：API、模型描述、随附 XSD 与头文件 |
| [`research/`](research/README.md) | 选型依据：竞品实现、MoonBit 生态能力 |
| [`roadmap/`](roadmap/README.md) | 接下来做什么、风险在哪 |
| [`reports/`](reports/README.md) | 实测结果：交叉检查、性能、覆盖率 |
| [`guides/`](guides/README.md) | 我要做成某件事，按什么步骤做 |
| [`references/`](references/README.md) | 术语表和外部链接 |

## 从哪读起

- 第一次接触：本文件 → [`standards/fmi-overview.md`](standards/fmi-overview.md) → [`design/architecture.md`](design/architecture.md)。
- 要用或要评估：根目录 README → [`contract/`](contract/README.md) → [`guides/quick-start.md`](guides/quick-start.md)。
- 要改代码：对应 [`design/`](design/README.md) 一篇 → [`contract/`](contract/README.md) 的相关条款 → [`roadmap/backlog.md`](roadmap/backlog.md) 的开放项。

## 约定

- 每个事实只有一个权威位置，其它文档用链接指过去。
- 文档里不复制代码：设计文档给图和约束，代码链接到源文件。
- 目录结构、写作规则和模板见 [`AGENTS.md`](AGENTS.md)。
