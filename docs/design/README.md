# 设计

系统怎么组成、数据怎么流动、边界划在哪里。每篇以图为主，正文只写读图需要知道的不变量与取舍；对外承诺见 [`../contract/`](../contract/README.md)，实测数据见 [`../reports/`](../reports/README.md)。

## 设计原则

1. 标准优先：以 FMI 2.0.4 / 3.0.2 的正文、XSD 与头文件为准，不以某个工具的行为为准。
2. 分层清晰：解析、绑定、主算法、导出、命令行分包，核心包不依赖平台。
3. native 优先：WASM 是独立后端，不污染核心。
4. 显式错误：不吞错、不静默回退，错误带分类、上下文与规则编号。
5. 可测试：每包可单独测试，语料包含真实 FMU 与自造边界。
6. 安全默认：解压与 XML 解析默认防穿越、XXE、压缩炸弹。
7. 可演进：FMI 2/3 版本分派；分层标准作为可选扩展。

## 文档

| 文件 | 回答什么 |
| --- | --- |
| [`architecture.md`](architecture.md) | 包分层、依赖方向、实例生命周期、值模型 |
| [`importer.md`](importer.md) | FMU 怎么打开：ZIP、平台选择、加载、符号绑定 |
| [`master-algorithm.md`](master-algorithm.md) | CS/ME/SE 主循环与事件处理 |
| [`coupling.md`](coupling.md) | 多 FMU 耦合、拓扑序与代数环 |
| [`exporter.md`](exporter.md) | 源码与 WASM FMU 导出 |
| [`wasm-strategy.md`](wasm-strategy.md) | LS-WASM component 与浏览器路径 |
| [`xsd-and-validation.md`](xsd-and-validation.md) | 解析与校验流水线 |
| [`ffi-and-abi.md`](ffi-and-abi.md) | C ABI 边界、shim 与类型映射 |
| [`packaging.md`](packaging.md) | FMU 布局与可复现打包 |
| [`cli-and-testing.md`](cli-and-testing.md) | 命令行结构与测试金字塔 |
| [`config-layer.md`](config-layer.md) | 配置来源与优先级 |
| [`security.md`](security.md) | 威胁模型与防线位置 |
| [`performance.md`](performance.md) | 性能模型、热点与门槛 |
| [`compatibility.md`](compatibility.md) | 与其它实现的差异处理 |

## 阅读顺序

- 改导入器：[`architecture.md`](architecture.md) → [`importer.md`](importer.md) → [`ffi-and-abi.md`](ffi-and-abi.md)。
- 改主算法：[`master-algorithm.md`](master-algorithm.md) → [`coupling.md`](coupling.md)。
- 改导出或 WASM：[`exporter.md`](exporter.md) → [`packaging.md`](packaging.md) → [`wasm-strategy.md`](wasm-strategy.md)。
- 加规则或诊断：[`xsd-and-validation.md`](xsd-and-validation.md) → [`../contract/diagnostics.md`](../contract/diagnostics.md)。

## 决策摘要

关键决定的「选择 / 否决方案 / 理由」集中在 [`../contract/decisions.md`](../contract/decisions.md)；每篇设计文档只解释与它相关的部分，不重复整张表。

## 评审清单

改动设计时至少回答：是否符合 FMI 2.0.4 / 3.0.2？是否影响两个后端？有没有对应语料？错误能否定位到变量或字段？是否引入新的平台依赖？公开 API 与 `.mbti` 是否变化？是否有性能或安全风险？替代方案是否记录？文档与路线图是否同步？
