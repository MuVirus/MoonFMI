# 导出器

导出器把 MoonFMI 的模型 IR 变成符合 FMI 的 FMU。它不是 Modelica 编译器，只负责「模型 IR → 标准 FMU」的最后一公里。产物分三种：源码 FMU、WASM FMU、native 二进制 FMU，各自独立打包，不混成一个步骤。

```mermaid
flowchart LR
  ir["模型 IR"] --> check["语义校验"]
  check --> source["源码 FMU"]
  check --> wasm["WASM FMU"]
  source --> native["native 二进制 FMU"]
```

```mermaid
flowchart TB
  ir["模型 IR"] --> xml["modelDescription.xml"]
  ir --> c["模型 C 与 FMI 入口"]
  ir --> manifest["LS-WASM manifest"]
  c --> build["外部 C 编译器"]
  xml --> pack["打包 ZIP"]
  build --> pack
  manifest --> pack
```

## 边界

导出器只接受显式声明的受限模型：连续状态及其导数、代数输出、参数/常量/输入、简单离散状态与事件，以及 FMI 2/3 的 CS/ME；SE 未实现。版本与接口承诺见 [`../contract/versioning.md`](../contract/versioning.md)。

它不处理一般 DAE 指标约简、复杂事件迭代的自动求解、任意 Modelica 语法、自动生成高效稀疏 Jacobian。这些由上游建模工具完成，导出器只消费已经整理好的 IR。

IR 在导出前复用 `schema` 的语义校验，不把非法模型带进代码生成；规则编号见 [`../contract/diagnostics.md`](../contract/diagnostics.md)。实现入口在 [`src/export/export.mbt`](../../src/export/export.mbt) 与 [`src/export/ir.mbt`](../../src/export/ir.mbt)。

## 三种产物

| 产物 | 内容 | 依赖 | 状态 |
| --- | --- | --- | --- |
| 源码 FMU | `sources/` + 模型描述 + 构建脚本 | 外部 C 编译器 | 可用 |
| WASM FMU | `binaries/wasm32-wasip2/*.wasm` + manifest | MoonBit 与 wasm 工具链 | 实验性 |
| native 二进制 FMU | `binaries/<platform>/` 下的动态库 | C 工具链 + 生成的 C | 可用（纯 C 路径） |

源码 FMU 不要求 MoonBit 能导出动态库：生成自包含 C，由外部编译器构建。WASM FMU 依赖 MoonBit 的 wasm 目标与 component model，互通子集仍受限。native 二进制走纯 C 路径时与源码 FMU 共用代码；MoonBit 直接导出动态库的方案仍是实验性的路径 B。

## 模型 IR

IR 与 FMI 版本解耦，保持变量顺序稳定以便生成可复现 XML，不包含平台相关路径，并在导出前完成语义校验。变量、方程、单位、注解都在 IR 内声明，代码生成只读 IR。

方程只接受显式形式：导数等于右侧函数，输出等于右侧函数。表达式是受限 AST，覆盖常量、变量、四则运算、常用数学函数、条件与比较；不支持隐式方程、事件优先级与状态选择。上游工具必须先把这些形态转换掉。

数组维度只用于边界检查；FMI 3 的 `Dimension` 在生成时展开为固定长度，FMI 2 遇到数组直接拒绝。

## 源码 FMU

源码 FMU 的布局是 `modelDescription.xml`、`sources/`、`documentation/`，FMI 3 另带 `buildDescription.xml`；FMI 2 没有标准构建描述，用 `CMakeLists.txt` 与 README 说明构建方式。布局细节见 [`packaging.md`](packaging.md)。

生成内容包括：模型描述、模型实现 C、FMI 入口 C、构建脚本、文档与许可。入口按版本分开，见 [`src/export/fmi2_entry.mbt`](../../src/export/fmi2_entry.mbt) 与 [`src/export/fmi3_entry.mbt`](../../src/export/fmi3_entry.mbt)；模型代码生成在 [`src/export/codegen.mbt`](../../src/export/codegen.mbt)。

C 代码原则：可读可调试的 C99，不用宏魔法；变量一律用 `ValueReference` 常量，不靠运行时字符串；状态数组长度编译期确定；浮点显式 `double`/`float`；错误路径返回标准状态码并调用日志回调；尽量不动态分配；文件头写 DO NOT EDIT 与源 IR 哈希。

导出器自身不调用编译器；`--build` 可以可选地触发外部构建，但构建失败与导出失败分开报告。构建产物再用 `validate` 与导入器回读验证。

## native 二进制

路径 A 是纯 C 生成：IR → C 源码 → 外部 C 编译器 → `binaries/<platform>/` → 打包。它与源码 FMU 共用同一套代码，只是多一步编译，不依赖 MoonBit 导出动态库。

路径 B 是 MoonBit 静态库加 C shim，需要先验证 MoonBit native 后端能否产出可链接的静态库或目标文件、运行时初始化与 GC 如何嵌入、符号可见性与调用约定、Windows DLL 导出表、许可证与运行时分发。这些问题解决前，路径 B 标为实验性。

路径 C 让 C shim 调用外部进程，只作演示：延迟高、状态同步复杂、不符合典型 FMU 使用方式。

## WASM FMU

导出器侧要生成 guest 源码、编译为 `wasm32-wasip2` component、实现 LS-WASM 规定的 world、生成 manifest、按布局放入 `binaries/wasm32-wasip2/`，并保留与实现一致的 `modelDescription.xml`。细节见 [`wasm-strategy.md`](wasm-strategy.md)。

实现分布在 [`src/export/wasm_codegen.mbt`](../../src/export/wasm_codegen.mbt) 与 [`src/export/wasm_export.mbt`](../../src/export/wasm_export.mbt)。导出器不生成「只有 wasm 没有 manifest」的半成品；导入器应拒绝这种 FMU 并给出明确诊断。

## 模型描述

模型描述用模板加结构化写入，不拼接字符串：XML 转义、属性双引号、元素顺序遵守 XSD 的 `xs:sequence`、布尔写 `true`/`false`、浮点用可往返的最短表示。写入层在 [`src/export/xml.mbt`](../../src/export/xml.mbt)。

`fmiVersion` 只写 `2.0` 或 `3.0`，不写工具内部版本。`guid` / `instantiationToken` 由 IR 内容哈希派生，同一 IR 与版本得到同一值；`valueReference` 稳定分配，不因排序变化而漂移。

能力只声明实际实现的项。虚报能力比不声明更危险：导入器与主算法会按声明调用，运行时才失败。

FMI 2 与 FMI 3 的模型描述差异集中在少数位置：

| 项目 | FMI 2 | FMI 3 |
| --- | --- | --- |
| 根标识 | `guid` | `instantiationToken` |
| 接口 | `CoSimulation` / `ModelExchange` | 增加 `ScheduledExecution` |
| 变量 | `ScalarVariable` 加基础类型 | `Float32/Float64/Int8/...` |
| 数组 | 无 | `Dimension` |
| 时钟 | 无 | `Clock` |
| 结构 | `ModelStructure/Outputs` | `ContinuousStateDerivative` 等 |
| 构建 | 无标准描述 | `buildDescription.xml` |

## 导出 API

对外入口是 `export_model`，输入 IR 与导出选项，返回输出路径、文件清单、校验报告、IR 哈希与工具版本，以及未实现能力的警告。选项覆盖产物类型、FMI 版本、输出目录、模型标识、是否嵌入源码、是否确定性、许可证。产物类型枚举区分 `Source`、`Native(platform)`、`Wasm`。三种产物共享 IR 与模型描述生成，差异只在代码后端与打包布局，新增产物不复制校验逻辑。

## 可复现

固定文件顺序、固定 ZIP 时间戳、不写绝对路径/用户名/临时目录、生成代码注释不含当前时间、`guid` 来自内容哈希、换行统一 `\n`。同一输入在 Windows 与 Linux 上生成的 XML 与 C 应逐字节一致；打包实现见 [`src/zip/writer.mbt`](../../src/zip/writer.mbt)。

## 验证

导出后必须做四件事：CI 里用 XSD 校验模型描述；用 MoonFMI 自己的解析器与语义校验回读；生成二进制时用导入器加载并跑最小仿真；与手写参考 FMU 对比输出。导出到重解析的差分 fuzz 见 [`src/export/reparse_fuzz_wbtest.mbt`](../../src/export/reparse_fuzz_wbtest.mbt)。

| 能力 | 已验证方式 |
| --- | --- |
| IR 与 XML 生成 | 合法 FMI 2 CS 模型描述通过 XSD |
| 源码 FMU 与 C 代码生成 | 外部编译后可被 FMPy 与 MoonFMI 加载 |
| FMI 3 源码 FMU | 数组与新类型最小模型 |
| native 纯 C 路径 | Windows 与 Linux 各一个可加载库 |
| WASM POC | 浏览器或 Wasmtime 能实例化并步进 |
| WASM FMU 导出 | Float64 标量子集、布局与轨迹验证 |

WASM 导出的互通子集仍受限，因此保持实验状态；前提与门槛见 [`wasm-strategy.md`](wasm-strategy.md)。

## 相关

[`wasm-strategy.md`](wasm-strategy.md) · [`packaging.md`](packaging.md) · [`ffi-and-abi.md`](ffi-and-abi.md) · [`../standards/model-description.md`](../standards/model-description.md) · [`../contract/versioning.md`](../contract/versioning.md)
