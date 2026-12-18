# 导入器

导入器把磁盘上的 `.fmu` 变成可调用的 FMI 实例：读取 ZIP、解析并校验模型描述、选择平台、解压、加载动态库、绑定符号、创建实例。主算法、输入插值和结果记录不在本模块，见 [`master-algorithm.md`](master-algorithm.md)。

## 打开流水线

```mermaid
flowchart TB
  a["open_fmu"] --> b["检查文件与 ZIP 中央目录"]
  b --> c["定位并读取 modelDescription.xml"]
  c --> d["按 fmiVersion 解析 FMI 2 或 FMI 3 模型"]
  d --> e["语义校验并收集诊断"]
  e --> f["选择接口与平台"]
  f --> g["安全解压到私有临时目录"]
  g --> h["按绝对路径加载动态库"]
  h --> i["绑定符号并探测版本"]
  i --> j["创建实例"]
```

约束：

1. `modelDescription.xml` 只接受 ZIP 根目录的精确名称，不接受嵌套路径或大小写变体。
2. `validate` 和 `info` 只走解析与校验，不需要二进制；默认不要求二进制，`simulate` 才要求。
3. 接口未指定时按 CS → ME → SE 偏好选择，并在结果中报告实际选择。
4. 平台目录与版本严格对应，不做模糊匹配；`platform_override` 只接受精确匹配。
5. `modelIdentifier` 直接参与文件名拼接，校验失败即拒绝，绝不“修复后继续”。
6. 任何一步失败都清理临时目录和已加载的库。

## 平台与加载

FMI 2 使用 `win64`、`linux64`、`darwin64` 一类目录；FMI 3 使用 `x86_64-windows`、`x86_64-linux`、`aarch64-darwin` 一类目录，扩展名随 OS 固定。完整映射以规范为准，代码在 [`platform.mbt`](../../src/fmi/platform.mbt)。

动态库按绝对路径加载，POSIX 使用 `RTLD_NOW | RTLD_LOCAL`；Windows 用安全搜索标志，只把所选 `binaries/<platform>/` 加入本次加载的搜索范围，不修改全局 `PATH`，也不从工作目录加载同名库。加载实现见 [`dynamic_library.mbt`](../../src/backend/native/dynamic_library.mbt) 与 [`dl.c`](../../src/backend/native/dl.c)。

符号名固定为 `fmi2*` / `fmi3*`，不带 `modelIdentifier` 前缀。必需符号缺失即 `Symbol` 错误；可选符号按能力标志延迟绑定。加载后立即探测版本，与模型描述不一致时按 `Abi` / `Unsupported` 终止，不进入实例化。符号绑定入口见 [`fmu_loader.mbt`](../../src/backend/native/fmu_loader.mbt)。

## 实例生命周期

```mermaid
flowchart LR
  a["Fmu 持有模型描述与库句柄"] --> b["Instance"]
  b --> c["初始化模式"]
  c --> d["步进或事件循环"]
  d --> e["Terminate"]
  e --> f["FreeInstance"]
  f --> g["close_fmu 卸载库并清理临时目录"]
```

不变量：

- `Instance` 释放前不得关闭 `Fmu`；模型描述不可变，可被多个实例共享。
- 同一 `Fmu` 可创建多个实例，除非模型声明 `canBeInstantiatedOnlyOncePerProcess`；动态库句柄共享并引用计数。
- 实例默认非线程安全，主算法串行调用；导入器不加全局锁。异步 CS 的回调只做线程安全入队。
- FMI 2 CS 没有主算法可见的事件模式，事件由 FMU 内部处理；`EnterEventMode` / `NewDiscreteStates` 只属于 ME。FMI 3 的 CS、ME、SE 使用各自的实例化函数与状态机，不能混用。
- `instanceName` 非空，默认取 FMU 文件名去掉扩展名。FMI 2 的 `fmuResourceLocation` 是转义后的 `file://` URI；FMI 3 的 `resourcePath` 是原生绝对路径且结尾带分隔符，不能复用 URI 构造函数。资源目录必须位于解压根内；`NULL` 只在确实没有资源时出现。
- `visible` 默认 `false`；日志回调始终提供，避免 FMU 在错误路径解引用空指针。
- 状态保存与序列化按能力标志启用；状态句柄绑定实例，不能跨实例；不支持时返回 `Unsupported`，由主算法决定重放。

## 类型化访问

输入只写 `causality="input"` 或可调参数，输出只读 `causality="output"`；参数在初始化模式或可调窗口内写入。批量读写按类型分组，`nValueReferences` 与 `nValues` 必须匹配，数组按维度展开。

字符串在边界立即复制：读取时 FMU 返回的指针只在调用期间有效，写入时编码为 UTF-8 并追加 NUL。二进制是指针加长度，`size = 0` 允许 `NULL`，不按 NUL 结尾处理。布尔与整数在边界按版本转换，不做静默截断；`Bool` 数组不能直接重解释为 `int` 数组。值模型与句柄规则见 [`architecture.md`](architecture.md)。

## 失败模式

- 实例化失败常只返回 `NULL`，原因在日志回调：先安装回调，保留最近日志，失败时附加到错误上下文，且不打印到 stdout 以免污染 JSON。
- `Warning` 记录后继续；`Discard` 抛可恢复错误并保留 `lastSuccessfulTime`；`Error` 后实例不可继续；`Fatal` 建议销毁实例。状态码与诊断见 [`../contract/diagnostics.md`](../contract/diagnostics.md)。
- 解压是不可信输入边界：拒绝绝对路径、盘符、UNC、`..`、NUL、非法 UTF-8、符号链接与超限条目；Windows 还要处理大小写覆盖、保留设备名、尾随空格与点。资源上限见 [`../contract/limits.md`](../contract/limits.md)。
- 加载 native FMU 等于执行任意本机代码。导入器只能防路径穿越、符号混淆和意外崩溃，不能把不可信 FMU 变成安全输入；CLI 默认只加载显式指定的 FMU，并提供只解析不执行的路径。

## 取舍

| 决策 | 选择 | 否决的方案 | 理由 |
| --- | --- | --- | --- |
| 解压策略 | 全部解压并限制大小 | 按需解压 | 实现简单，`resources/` 也必须可读 |
| 动态库封装 | 自研薄封装 | 依赖 `tonyfettes/dl` | 该库当前工具链装不上 |
| 谁的 `dlopen` | MoonBit 侧持有句柄 | shim 自己加载并持有 | 否则 shim 变成完整跨平台加载器 |
| 打开与实例化 | 分离 | 打开即实例化 | `validate` / `info` 不应需要二进制 |

## 相关

[`master-algorithm.md`](master-algorithm.md) · [`ffi-and-abi.md`](ffi-and-abi.md) · [`xsd-and-validation.md`](xsd-and-validation.md) · [`wasm-strategy.md`](wasm-strategy.md) · [`../contract/diagnostics.md`](../contract/diagnostics.md) · [`../contract/limits.md`](../contract/limits.md)
