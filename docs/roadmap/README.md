# 路线图

功能现状与方向、风险登记、上游能力缺口、发布检查。

| 文件 | 内容 | 生命周期 |
| --- | --- | --- |
| [`roadmap.md`](roadmap.md) | 按功能域的现状、缺口与取舍 | 常驻 |
| [`risks.md`](risks.md) | 风险登记、触发条件与缓解 | 常驻 |
| [`moonfig-gaps.md`](moonfig-gaps.md) | 上游库能力缺口与替代方案 | 常驻 |
| [`release-checklist.md`](release-checklist.md) | 每次发布逐项核对 | 常驻（重复使用） |

临时计划（某个版本或某次重构的一次性清单）不放在这里：写一个独立文件，执行完删除，结论进 [`../contract/decisions.md`](../contract/decisions.md) 或 [`../reports/`](../reports/README.md)。

## 怎么用

- 想知道「现在能做什么、还差什么」：读 [`roadmap.md`](roadmap.md)，按功能域找状态与缺口。
- 缺口标 **P2**（重要但不阻塞）或 **P3**（优化、探索、生态）；没有标注的是明确不做的边界。
- 动手前先确认设计（[`../design/`](../design/README.md)）与承诺（[`../contract/`](../contract/README.md)）；做完把结论写进对应文档，不在路线图里记流水账。

## 完成定义

代码 + 测试 + 文档；`moon fmt` / `moon info` / `moon test` 通过；`.mbti` 变更已审查；错误路径有诊断或测试；涉及标准字段的链到规则编号；涉及平台的至少在一个真实平台验证；新增依赖已评估；风险与路线图状态同步。
