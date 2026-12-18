# docs/reports

可重复的实测结果：交叉检查、性能、覆盖率、POC。数字会过期，所以放在这里而不是 `contract/`。

| 文件 | 内容 |
| --- | --- |
| [`crosscheck.md`](crosscheck.md) / [`crosscheck.json`](crosscheck.json) | Reference-FMUs 逐项通过矩阵 |
| [`perf-baseline.md`](perf-baseline.md) | 性能基线与相位拆分 |
| [`field-coverage.md`](field-coverage.md) | 模型描述字段覆盖 |
| [`fmpy-comparison.md`](fmpy-comparison.md) | 与 FMPy 的结果对照 |
| [`browser-poc.md`](browser-poc.md) / [`browser-poc.png`](browser-poc.png) | 浏览器 WASM POC |
| [`security-review.md`](security-review.md) | 安全审查结论与残余风险 |
| [`fmi-cross-check-submission/`](fmi-cross-check-submission/README.md) | 提交给官方交叉检查的结果包 |

## 规则

- 一个数字必须带条件：机器、工具链版本、命令、样本规模；否则不写。
- 结论过期就标注日期并重测，不改历史数字。
- 结论转成承诺时移到 `contract/`（门槛值）或修正 `design/`，这里保留证据。
- 生成物（CSV/JSON）与报告同提交更新，避免报告与数据不一致。
