# docs/design

系统怎么组成、数据怎么流动、边界在哪里。给人看，图优先。

| 文件 | 内容 |
| --- | --- |
| [`architecture.md`](architecture.md) | 包分层、依赖方向、公共 API 边界 |
| [`importer.md`](importer.md) | FMU 打开、平台选择、符号绑定、实例生命周期 |
| [`master-algorithm.md`](master-algorithm.md) | CS/ME/SE 主循环与事件 |
| [`coupling.md`](coupling.md) | 多 FMU 耦合与代数环 |
| [`exporter.md`](exporter.md) | 源码/WASM FMU 导出 |
| [`wasm-strategy.md`](wasm-strategy.md) | LS-WASM component 与浏览器 |
| [`xsd-and-validation.md`](xsd-and-validation.md) | 解析与校验流水线 |
| [`ffi-and-abi.md`](ffi-and-abi.md) | C ABI 边界与 shim |
| [`packaging.md`](packaging.md) | FMU 布局与可复现打包 |
| [`cli-and-testing.md`](cli-and-testing.md) | 命令行结构与测试金字塔 |
| [`config-layer.md`](config-layer.md) | 配置来源与优先级 |
| [`security.md`](security.md) | 威胁模型与防线位置 |
| [`performance.md`](performance.md) | 性能模型、热点与预算 |
| [`compatibility.md`](compatibility.md) | 与 FMPy / OMSimulator 等实现的差异处理 |

## 规则

- 每篇正文以 mermaid 图为主：结构图或时序图至少一张，读图即可理解主干。
- 除 mermaid 外不放代码块。需要人看实现的地方，链接到 `src/` 的具体文件与行。
- 只写不变量、约束、取舍和被否决的方案；不列字段、枚举、命令矩阵。
- 写当前设计：不写目标、非目标、阶段计划或优先级；规划进 [`../roadmap/`](../roadmap/README.md)。
- 承诺性内容（码、退出码、上限）链接 [`../contract/`](../contract/README.md)，不复制。
- 与实现不一致时，先确认是哪边错：改代码或改文档，同一提交完成。
