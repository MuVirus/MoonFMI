# docs/research

选型依据：别人怎么做的、MoonBit 生态有什么、为什么选这条路。

| 文件 | 内容 |
| --- | --- |
| [`fmpy.md`](fmpy.md) | Python 参考实现的模块划分与做法 |
| [`fmi-rs.md`](fmi-rs.md) | Rust 参考实现的 crate 分层 |
| [`wasm-fmi.md`](wasm-fmi.md) | FMI-LS-WASM 草案与浏览器执行路径 |
| [`moonbit-ecosystem.md`](moonbit-ecosystem.md) | MoonBit 能力、依赖清单与版本评估 |
| [`other-tools.md`](other-tools.md) | 测试语料与其它工具 |

## 规则

- 研究记录「事实 + 来源 + 日期」，写清哪条结论后来被推翻。
- 依赖准入与升级的评估写在 [`moonbit-ecosystem.md`](moonbit-ecosystem.md) §13：为什么需要、版本、许可证、维护状态、替代方案、不引入的后果。
- 定了的方案不留在研究里，移进 [`../design/`](../design/README.md) 并在这里只留依据。
- 外部资料会漂移：引用固定 tag/commit，不引用 `main`。
