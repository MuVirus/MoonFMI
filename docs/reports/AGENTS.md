# docs/reports 代理入口

| 文件 | 内容 |
| --- | --- |
| [`README.md`](README.md) | 目录定位与规则 |
| [`crosscheck.md`](crosscheck.md) | 交叉检查矩阵（人读） |
| [`perf-baseline.md`](perf-baseline.md) | 性能基线、相位拆分、跨日期比较规则 |
| [`security-review.md`](security-review.md) | 安全审查与残余风险 |
| [`fmi-cross-check-submission/AGENTS.md`](fmi-cross-check-submission/AGENTS.md) | 提交包结构 |

## 规则

- 只有可复现的测量才写；写清命令、机器、工具链版本、样本。
- 不把报告里的数字复制进 `design/` 或 `contract/`——那边只写门槛和结论，链接到这里。
- 二进制与生成物（png/csv/json）保留原样，不改写格式。
