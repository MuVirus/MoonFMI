# 解析与校验

本模块把 `modelDescription.xml` 的字节变成类型化模型和诊断：运行时用现成的 pull parser 加安全封装，类型化构建器与语义校验器自己写；XSD 只在 CI 中做独立对照，不进入运行时。背景见 [`../standards/xsd-inventory.md`](../standards/xsd-inventory.md)。

## 流水线

```mermaid
flowchart TB
  a["XML 字节"] --> b["编码与 BOM 检查"]
  b --> c["pull parser，禁 DTD，限制大小与深度"]
  c --> d["轻量 AST，保留行号列号"]
  d --> e["读取根属性 fmiVersion"]
  e --> f["分派 FMI 2 或 FMI 3 类型化构建器"]
  f --> g["ModelDescription"]
  g --> h["语义校验"]
  h --> i["Diagnostic 列表"]
```

为什么不用运行时 XSD：MoonBit 没有成熟的通用 XSD 引擎；XSD 错误通常只说明“元素不允许”，难以定位到变量与字段语义；大量规则是跨字段、跨引用，XSD 表达不了；携带全部 XSD 与引擎不划算；薄封装才能统一错误码、行列号与修复建议。

XSD 仍然有价值：它是字段、顺序、枚举与默认值的权威清单；CI 用它独立校验语料，区分“语料坏”与“解析器坏”；升级 FMI 版本时用它做差异审查。

## XML 层约束

词法与结构解析用 `Milky2018/xml`，安全与诊断约束由 [`xml.mbt`](../../src/xml/xml.mbt) 在它外面实现。默认必须：

- 拒绝 `<!DOCTYPE>`，不进入实体处理。
- 只允许预定义实体与数字字符引用，拒绝外部实体、参数实体和未定义实体。
- 限制输入字节数、元素深度、属性数、单属性长度与文本节点长度。
- 拒绝 NUL 与非法 XML 字符，不访问网络或文件系统。
- 接受 UTF-8 含 BOM；声明其他编码时明确报 `UnsupportedEncoding`，不做隐式转码。

元素名与属性名大小写敏感，重复属性、未闭合标签、错配标签都是错误。FMI 的 XSD 没有 target namespace，`modelDescription.xml` 通常也没有 `xmlns`，不强制要求命名空间；未知命名空间在注解区保留，在核心元素上报错。具体上限见 [`../contract/limits.md`](../contract/limits.md)。

## 类型化模型

先只解析根元素和 `fmiVersion`，按语义版本分派：`2.0` / `2.0.x` 与 `3.0` / `3.0.x` 接受，`3.1` 暂不支持。不要按字符串前缀盲判。

FMI 2 与 FMI 3 保留两套模型，不强行统一；共享层只放版本无关的只读查询，不把 FMI 3 的数组、Clock 和新类型塞进 FMI 2。解析入口见 [`fmi2_parser.mbt`](../../src/schema/fmi2_parser.mbt) 与 [`fmi3_parser.mbt`](../../src/schema/fmi3_parser.mbt)。

必须区分“用户显式写了”“用户没写而 XSD 有默认值”“语义层推导出的值”：可选属性用 `Option` 保存原始值，在语义层再填默认值，诊断时可以说明“使用了默认值”，避免把默认值误报成用户错误。

为错误定位与导出保留元素行列号、原始 `valueReference` 文本、未知属性与注解；注解子树不解析语义，只保存或跳过。

## 语义校验

阶段从 V0 容器、V1 XML、V2 结构、V3 索引、V4 语义、V5 跨文件到 V6 运行时能力。V0 到 V3 失败即停止；V4、V5 收集全部诊断；V6 按配置产生警告或错误。规则编号沿用 [`../standards/model-description.md`](../standards/model-description.md)，码表见 [`../contract/diagnostics.md`](../contract/diagnostics.md)。新增规则必须有稳定编号、正例反例、严重级别，并出现在 CLI 输出中。

几条规则的设计约束：

- `causality` / `variability` / `initial` 按版本矩阵检查，不能只查枚举值。`parameter` 通常要求 `fixed` 或 `tunable`，`input` 不能是 `constant`，`initial` 的默认值依赖前两者；FMI 3 的 `variability` 没有默认值，不能照搬 FMI 2。
- `derivative` 在 FMI 2 是变量索引且从 1 开始，在 FMI 3 是 `valueReference`；目标必须是连续状态，类型必须兼容，环检查可选。
- 数组 `Dimension` 的 `start` 与 `valueReference` 有且只有一个；`valueReference` 必须指向 `UInt64` 变量，且该变量是常数或结构参数——规范给的是两支，只认结构参数会误拒合法常数维度；初始维度必须为正整数，乘积不能溢出，变量声明维度与类型维度一致。
- 模型结构先建 `valueReference -> variable` 索引，再检查引用存在、列表顺序与去重、`dependenciesKind` 长度；FMI 2 的 `Outputs` 必须覆盖所有输出变量，FMI 3 的 `ContinuousStateDerivative` 只引用导数变量。
- 变量 `unit` 必须存在于 `UnitDefinitions`，`displayUnit` 必须存在且与 `unit` 兼容；缺失单位给警告，不阻断仿真。

实现入口见 [`validate.mbt`](../../src/schema/validate.mbt) 与 [`diagnostic.mbt`](../../src/schema/diagnostic.mbt)。

## 诊断

诊断按文档顺序稳定输出，同一位置同一规则只报一次；`path` 使用可读的 XPath 风格，索引从 1 开始；严重级别可配置，warning 可升级为 error。默认 error 失败、warning 不失败；`--strict` 让 warning 也失败；`--allow-warnings` 显式豁免；不提供“忽略所有错误”的开关，那会掩盖 FMU 问题。CLI 行为见 [`../contract/cli.md`](../contract/cli.md)。

## CI 中的 XSD

MoonFMI 不实现 XSD 引擎。CI 里用 `xmllint`、`lxml` 或其他命令行工具做独立对照：

```mermaid
flowchart LR
  a["fixture.fmu"] --> b["提取 modelDescription.xml"]
  b --> c["xmllint 或 lxml 的 XSD 结果"]
  b --> d["moonfmi validate 的结果"]
  c --> e["四类语料断言"]
  d --> e
```

断言四类语料：合法时两者都通过；XSD 非法时两者都失败；XSD 合法但语义非法时 XSD 通过而 MoonFMI 失败；恶意输入时两者都拒绝。CI 还校验 `buildDescription.xml`、分层标准 manifest 与 `terminalsAndIcons.xml` 对应的 XSD。字段覆盖脚本比较 XSD 与类型化模型，只在 CI 报告差异，不改代码。

## 失败模式

- 深层嵌套、超大输入、非法实体、非法 UTF-8 与未知编码必须报错，不能 panic、OOM 或无限循环；用固定种子做 fuzz 回归。
- 未知元素与未知属性要给出位置；注解区与核心区的处理不同。
- 数值上下溢、`INF`、`NaN`、负数维度与维度乘积溢出必须在语义层拦截。
- 重复名称、重复 `valueReference`、指向不存在变量的引用必须定位到具体路径。

## 相关

[`importer.md`](importer.md) · [`architecture.md`](architecture.md) · [`../standards/xsd-inventory.md`](../standards/xsd-inventory.md) · [`../standards/model-description.md`](../standards/model-description.md) · [`../contract/diagnostics.md`](../contract/diagnostics.md) · [`../contract/limits.md`](../contract/limits.md) · [`../contract/cli.md`](../contract/cli.md)
