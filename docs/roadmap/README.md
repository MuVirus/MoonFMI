# 路线图

把设计拆成可验收的阶段。顺序是建议，退出标准是硬条件：不满足就不进入下一阶段。

| 文件 | 内容 |
| --- | --- |
| [`roadmap.md`](roadmap.md) | P0–P8 的目标、交付物、退出标准 |
| [`backlog.md`](backlog.md) | 可执行任务、优先级、依赖 |
| [`risks.md`](risks.md) | 风险、触发条件、缓解与关闭依据 |
| [`release-checklist.md`](release-checklist.md) | 发布前逐项检查 |
| [`moonfig-gaps.md`](moonfig-gaps.md) | moonfig 能力缺口与上游建议 |

## 阶段顺序

P0 基础设施与工具链验证 → P1 解析与校验 → P2 native FMI 2 CS → P3 FMI 2 ME → P4 FMI 3 → P5 CLI/诊断/打包 → P6 源码导出 → P7 WASM → P8 硬化。

关键判断：

- P0 不通过不写导入器：C shim、动态加载、XML/ZIP 能力必须先验证。
- P2 是 MVP：跑通一个真实 FMI 2 CS FMU 比「支持所有版本」重要。
- P6/P7 是增量，不阻塞 P2–P5 的可用性。
- 安全与 fuzz 语料从 P1 开始积累，不留到 P8。

## 完成定义

一个任务算完成，必须：代码 + 测试 + 文档；`moon fmt` / `moon info` / `moon test` 通过；`.mbti` 变更已审查；错误路径有诊断或测试；涉及标准字段的链到规则编号；涉及平台的至少在一个真实平台验证；新增依赖已记录；backlog 与风险已更新。

阶段完成还需满足 [`roadmap.md`](roadmap.md) 中该阶段的退出标准。

## 优先级

| 级别 | 含义 |
| --- | --- |
| P0 | 阻塞后续 |
| P1 | MVP 必需 |
| P2 | 重要但不阻塞 MVP |
| P3 | 探索、生态、优化 |
