# docs/roadmap

接下来做什么、为什么这个顺序、什么情况算做完、哪里可能翻车。

| 文件 | 内容 |
| --- | --- |
| [`roadmap.md`](roadmap.md) | P0–P8 阶段目标、交付物、退出标准 |
| [`backlog.md`](backlog.md) | 可执行任务与优先级 |
| [`risks.md`](risks.md) | 风险登记与缓解 |
| [`release-checklist.md`](release-checklist.md) | 发布前检查项 |
| [`moonfig-gaps.md`](moonfig-gaps.md) | 上游库能力缺口台账 |

## 规则

- 任务写成可验收的：完成标准要能观察（测试、指标、交叉检查），不写「实现 X」。
- 已完成的任务只留一行结论和证据链接，细节进 `reports/` 或 `contract/decisions.md`。
- 风险要有触发条件和缓解动作；已关闭的移入关闭区并写明关闭依据。
- 阶段顺序可以改，但改要写理由；不要默默重排。
