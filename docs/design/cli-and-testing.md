# CLI 与测试

命令行是可脚本化的验证与仿真入口，不是 GUI：输出必须稳定、可解析、可回归。`validate` 只做静态检查，不加载动态库；只有 `simulate`、`couple` 等运行路径才执行 FMU。具体旗标、参数取值、退出码与 JSON 字段是契约，见 [`../contract/cli.md`](../contract/cli.md)，本文不复述。

```mermaid
flowchart TB
  argv["argv"] --> parse["命令行解析"]
  parse --> cfg["配置层合并"]
  cfg --> pick{"命令"}
  pick -->|"validate 与 info"| static["只读 FMU 与模型描述"]
  pick -->|"simulate 与 couple"| run["加载后端并仿真"]
  pick -->|"export 与 package 与 wasm"| build["生成与打包"]
  pick -->|"doctor"| env["检查环境"]
  static --> out["stdout 数据与 stderr 诊断"]
  run --> out
  build --> out
  env --> out
```

## 命令面

命令集覆盖校验、信息、单 FMU 仿真、多 FMU 耦合、源码导出、打包、WASM 检查与运行、交叉检查、环境诊断。

- `validate` 检查 ZIP 布局与路径安全、XML 良构与编码、类型化模型、语义规则以及可选的二进制存在性，不加载动态库。
- `info` 输出 FMI 版本、接口、能力、变量分布、单位与类型定义、平台二进制、警告与校验和。
- `simulate` 与 `couple` 共用配置层，支持命令行、环境变量与配置文件。
- `validate`、`info`、`package`、`doctor` 仍是纯命令行，配置细节见 [`config-layer.md`](config-layer.md)。

## CLI 原则

1. 默认安全：静态命令不执行 FMU。
2. 机器可读：所有命令支持 `--json`，stdout 只输出数据，诊断走 stderr。
3. 稳定退出码：CI 按退出码分支，不解析自然语言。
4. 可复现：相同输入与参数得到相同输出，除时间戳、路径等显式元数据。
5. 不静默降级：后端、平台、接口选择都打印或写入 JSON。
6. 明确失败：错误包含阶段、文件、变量与规则编号。

JSON 字段名稳定并带 schema 版本，不输出颜色控制字符，路径统一用 `/`，浮点非有限值用字符串或 null 并注明。退出码与诊断码分别以 [`../contract/cli.md`](../contract/cli.md) 和 [`../contract/diagnostics.md`](../contract/diagnostics.md) 为准。

## 测试金字塔

```mermaid
flowchart TB
  unit["单元测试 大量且快"] --> golden["golden 与快照"]
  golden --> abi["ABI 与后端契约"]
  abi --> integration["真实 FMU 集成"]
  integration --> cross["跨工具与浏览器 少量且慢"]
```

### 单元

- XML 词法、结构与限制。
- ZIP 路径、大小与 CRC。
- 模型字段、默认值与版本。
- 每条语义规则的正反例。
- 值类型、单位与平台选择。
- 时间网格、事件与错误策略。
- 生成器输出。

### 快照

快照覆盖诊断 JSON、生成的模型描述、C 代码、manifest 与打包清单。用 `moon test --update` 更新，更新必须人工审查 diff。

### ABI 与集成

ABI 契约测试检查每个平台的 `sizeof` 与 `offsetof`、布尔与整数转换、字符串与二进制转换、回调结构体、动态库符号，以及 C shim 与 MoonBit 的边界。

集成测试使用 Reference-FMUs、fmi-cross-check 语料、FMPy 与 fmi-rs 的测试数据、自造的最小与恶意 FMU。每个用例记录来源、版本、许可证、平台、预期接口与结果、是否需要外部工具。

示例目录是可运行文档：每个子目录一个可执行包，只依赖 `src/` 的公开 API。示例不另起测试框架，`scripts/check.mbtx` 的 examples 步骤逐个执行，因此改公开 API 后必须同步示例。

## 交叉检查与模糊测试

与 FMPy、OpenModelica、fmi-rs 和浏览器对同一模型、输入与通信步长比较：

- 时间点对齐。
- 数值在绝对与相对容差内。
- 事件时间与次数接近。
- 字符串与布尔精确。
- 失败记录首个偏差、时间、变量与双方值。

默认容差是绝对 `1e-9`、相对 `1e-6`、事件 `1e-6`；刚性或混沌系统应记录模型特定容差，不用统一严格值。fmi-cross-check 的目录约定是工具、版本、平台、模型分层。

模糊测试覆盖 XML 与 ZIP 解析、模型字段变异、路径与文件名、WASM component 校验；CI 中使用固定种子加时间预算，不跑无限 fuzz。

## CI 与发布

基础任务包括格式检查、接口检查、单元测试、WASM 目标测试、XSD 与 MoonFMI 双层校验、C shim 编译与冒烟、真实 FMU 集成、WASM POC，以及可选的定时交叉检查。

依赖固定 MoonBit 版本、C 编译器、`xmllint` 或 Python `lxml`、`wasm-tools`、`wit-bindgen`、`jco`；测试 FMU 使用固定 commit 或校验和并缓存下载。

- 不在每个 PR 跑完整 fmi-cross-check。
- 不依赖网络上浮动的最新 FMU。
- 不把工具缺失静默跳过；应标记 skipped 并在报告中可见。

发布前要求格式、接口与测试全绿，审查接口 diff，双层校验通过，Windows 与 Linux 至少各跑一个真实 FMU，CLI 退出码与 JSON schema 未破坏，新增规则有编号、文档与测试，打包产物哈希稳定，依赖与工具版本有记录，已知限制写入 release notes。清单见 [`../roadmap/release-checklist.md`](../roadmap/release-checklist.md)。

## 性能与覆盖率

性能测试关注打开与解析时间、实例化时间、CS 每步开销、ME 导数调用开销、内存峰值、WASM 启动与跨边界开销、打包时间与大小。

方法固定语料、迭代次数与预热，输出中位数与 P95，与基线比较，回归超过阈值报警；共享 CI 只做趋势，不做绝对性能断言。

覆盖率用 `moon coverage analyze` 查看，优先补安全与错误路径：每条规则至少一个正例与反例，平台选择分支、ABI 转换、打包失败路径都要覆盖。覆盖率不是目标本身。

## 相关

[`architecture.md`](architecture.md) · [`xsd-and-validation.md`](xsd-and-validation.md) · [`importer.md`](importer.md) · [`master-algorithm.md`](master-algorithm.md) · [`config-layer.md`](config-layer.md) · [`packaging.md`](packaging.md) · [`../contract/cli.md`](../contract/cli.md) · [`../contract/diagnostics.md`](../contract/diagnostics.md)
