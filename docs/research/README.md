# 研究与选型

回答三个问题：别人怎么做的、MoonBit 生态有什么、最现实的路径是哪条。结论落到 [`../design/`](../design/README.md)，这里保留依据。

| 对象 | 重点 | 文档 |
| --- | --- | --- |
| FMPy | 导入、主算法、校验、CLI、源码构建 | [`fmpy.md`](fmpy.md) |
| fmi-rs | crate 分层、类型化 schema、测试语料 | [`fmi-rs.md`](fmi-rs.md) |
| FMI-LS-WASM | component 映射、FMU 布局、浏览器 | [`wasm-fmi.md`](wasm-fmi.md) |
| MoonBit 生态 | XML/ZIP/FFI/动态加载/WASM、依赖版本 | [`moonbit-ecosystem.md`](moonbit-ecosystem.md) |
| 其他工具 | 测试语料、交叉检查、SSP、SDK | [`other-tools.md`](other-tools.md) |

## 仍然成立的结论

- 分层按交付物（解析、绑定、主算法、导出、打包），不做大一统 FMI 抽象；FMPy 与 fmi-rs 都是这样。
- 运行时不做 XSD 校验：手写类型化解析 + 语义校验；XSD 只在 CI 做独立对照，用来分清样品问题与解析器问题。
- native 与 wasm 是两条技术栈，共享上层模型与主算法，不共享加载器。
- MoonBit 的短板集中在系统边界：UTF-8/UTF-16、Bool 宽度、`size_t` 随平台、不能直接导出动态库；这些由 C shim 和按 target 的类型映射解决。
- 语料比自造 FMU 重要：Reference-FMUs 覆盖语义，fmi-cross-check 暴露兼容性；只测自己导出的 FMU 会得到「自洽但不互通」的假象。

## 研究问题状态

| 编号 | 问题 | 结论 |
| --- | --- | --- |
| R-01 | FMI 2/3 的 C ABI 差异 | 见 [`../standards/fmi2-api.md`](../standards/fmi2-api.md)、[`fmi3-api.md`](../standards/fmi3-api.md) |
| R-02 | `modelDescription.xml` 的完整字段 | 见 [`../standards/model-description.md`](../standards/model-description.md) |
| R-03 | XSD 是否够做运行时校验 | 不够，需语义校验 |
| R-06 | MoonBit 的 XML/ZIP 能力 | 用 `Milky2018/xml`、`hustcer/fzip` 包一层，已实测 |
| R-07 | MoonBit 的动态加载 | 自声明平台函数 + C shim，已实测 |
| R-08 | MoonBit 能否导出 native 动态库 | 不能直接导出，需 C 包装 |
| R-09 | WASM 目标与组件模型 | 可产出 wasm；component 化与浏览器路径已 POC |
| R-14 | SSP 是否在范围内 | 不在，暂不评估 |

## 依赖评估

新增或升级依赖前，先把评估写进 [`moonbit-ecosystem.md`](moonbit-ecosystem.md) §13，并告知维护者。评估项：为什么需要、候选版本与是否最新、许可证、维护状态、替代方案、不引入的后果。
