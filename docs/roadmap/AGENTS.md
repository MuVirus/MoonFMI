# docs/roadmap

现在能做什么、还差什么、哪里可能翻车。

| 文件 | 内容 |
| --- | --- |
| [`roadmap.md`](roadmap.md) | 按功能域组织的现状、缺口与取舍（常驻） |
| [`risks.md`](risks.md) | 风险登记与缓解（常驻） |
| [`release-checklist.md`](release-checklist.md) | 发布前逐项核对（常驻，重复使用） |
| [`moonfig-gaps.md`](moonfig-gaps.md) | 上游库能力缺口台账（常驻） |

## 规则

- `roadmap.md` 按功能域写，不写阶段、编号里程碑或版本排期；状态只有 ✅ / ◐ / ⬜。
- 缺口要能验收：写清判定方式与证据位置，不写「实现 X」。
- 临时计划单独建文件，文件名带主题，执行完删除；结论进 `contract/decisions.md` 或 `reports/`。
- 已完成的工作只改状态与缺口描述，不追加日期流水账。
- 状态必须与实现一致；发现漂移时同一次提交改代码或改文档。
