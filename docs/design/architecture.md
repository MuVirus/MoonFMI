# 总体架构

MoonFMI 用一组按交付物划分的包实现 FMI 2.0.4 / 3.0.2：解析与校验、打开 FMU、绑定后端、主算法、导出、命令行。核心包不感知平台，平台差异只在后端包里。

## 现状与边界

当前交付的能力：模型描述的解析与语义校验独立可用，不加载动态库；native FMU 导入与 CS/ME 仿真可用，错误定位到文件、字段、变量与规则编号；同一套主算法驱动 native 与 wasm 后端；源码 FMU 导出可用，WASM 导出处于实验状态。

边界由实现决定：没有 Modelica 编译器和符号求解器，模型编译交给 FMPy、OpenModelica 一类上游工具；不支持 FMI 1.0；对第三方 FMU 只保证不合规行为有明确诊断，不保证其可执行；运行时不做 XSD 校验。

## 分层与依赖方向

```mermaid
flowchart TB
  cli["cli 组合根"] --> sim["sim 主算法"]
  cli --> export["export 导出"]
  cli --> be_native["backend/native"]
  cli --> be_wasm["backend/wasm"]
  sim --> fmi["fmi 打开/实例抽象"]
  be_native --> fmi
  be_wasm --> fmi
  export --> schema
  export --> zip
  fmi --> schema["schema 类型模型+校验"]
  fmi --> zip["zip 容器"]
  schema --> xml["xml 读取层"]
```

依赖只能向下。`backend/native` 与 `backend/wasm` 互不依赖，只由 `cli` 选择；`sim` 只见 `fmi` 的抽象，因此换后端不动主算法。

## 包与依赖规则

| 包 | 职责 | 允许依赖 |
| --- | --- | --- |
| `zip` | 只读 ZIP、安全解压，导入导出共用 | 标准库 |
| `xml` | pull parser 封装与安全限制 | 标准库 |
| `schema` | FMI 2/3 类型化模型、索引、语义校验 | `xml` |
| `fmi` | 打开 FMU、平台选择、`Fmu`/`Instance` 抽象、值模型、错误 | `zip`、`schema` |
| `backend/native` | 动态库加载与 C shim，仅 native | `fmi` |
| `backend/wasm` | LS-WASM component 绑定，仅 wasm | `fmi` |
| `sim` | CS/ME/SE 主算法与结果记录 | `fmi`、`schema` |
| `export` | IR、代码生成、打包 | `schema`、`zip` |
| `cli` | 参数解析、选择后端、调用 `sim`/`export` | 全部上层包 |

新增包的门槛：被两个以上上层复用、有独立的目标约束、或能显著减少编译依赖。都不满足就先放进现有包。

## 实例生命周期

```mermaid
flowchart LR
  a["open_fmu\n解压+解析+校验"] --> b["instantiate\n加载后端+建实例"]
  b --> c["set/get + do_step\n主算法驱动"]
  c --> d["terminate / free"]
  d --> e["close_fmu\n卸载库+清理临时目录"]
  b -.->|"只做 info/validate 时不进入"| f["model_description / capabilities"]
```

约束：

1. 打开与实例化分离：`validate`、`info` 只走前一步，不需要动态库。
2. `Instance` 释放前不得关闭 `Fmu`；`Fmu` 持有解压目录与库句柄，模型描述不可变、可被多个实例共享。
3. `Instance` 不是线程安全的，主算法串行调用，符合 FMI 对实例的约定。
4. 临时解压目录在 `close` 与异常路径上都要清理。

## 平台支持矩阵

| 能力 | native | wasm core | wasip2 component | js |
| --- | --- | --- | --- | --- |
| 解析 / 校验 / 导出源码 | ✅ | ✅ | ✅ | ✅ |
| native FMU 导入 | ✅ | ❌ | ❌ | ❌ |
| LS-WASM FMU 运行 | ❌ | 未实现 | 实验性 | 由宿主执行 |
| CS/ME 主算法 | ✅ | ✅ | ✅ | ✅ |
| native 二进制 FMU 导出 | 需 C 工具链 | ❌ | ❌ | ❌ |
| WASM FMU 导出 | ❌ | POC | 实验性 | ❌ |

模块的规范后端是 `native`（`.mbti` 按它生成）：生产路径在 native，wasm-only 包没有接口文件。代价是实验路径的接口不受 CI 检查，换成生产路径受检查——一个模块只能有一个规范后端。

## 值模型与句柄

- 值用统一枚举承载 FMI 2/3 的所有标量类型；`Integer` 在 FMI 2 是 32 位，在 FMI 3 按声明宽度，写入前必须做范围检查。
- `Boolean` 在 FMI 2 是 C `int`、FMI 3 是 C `bool`；内部统一，转换在后端边界。
- `String` 以 UTF-8 为边界，UTF-16 与 UTF-8 的转换集中在后端；`Binary` 带长度，不用 NUL 结尾。
- `valueReference` 是运行时句柄，不是下标：解析后建立索引，FMI 2 允许重复，索引保留列表。访问默认按名，批量按 `valueReference`。
- 维度信息只用于边界检查，不假设内存布局。

## 错误模型

错误带 `kind`（IO / ZIP / XML / Schema / Semantic / Platform / Symbol / FmiCall / Abi / Config / Unsupported）、面向用户的消息、面向调试的上下文（FMU 路径、平台目录、变量名、函数名、调用阶段）、原始 FMI 状态码和规则编号。

- FMI 的 `Discard` 不等于普通失败：主算法要用 `lastSuccessfulTime` 回滚，所以状态码要保留给上层判断。
- 不把 `dlopen` 错误码直接外泄，映射后再附原始系统消息。
- 公开错误类型不依赖具体后端。码表见 [`../contract/diagnostics.md`](../contract/diagnostics.md)。

## 关键取舍

| 决策 | 选择 | 否决的方案 | 理由 |
| --- | --- | --- | --- |
| FMI 2/3 API | 统一值模型 + 版本专用实例 trait | 完全分离两套 API | 避免万能接口，同时保留类型安全 |
| 解析器 | 现成 pull parser 加安全封装 | 自研 XML 解析 | 位置信息与安全限制在封装层补齐即可 |
| ZIP | 现成解压 + 自写目录与大小策略 | 全自研 | deflate 不值得重写，风险在策略不在算法 |
| XSD | CI 外部对照 | 运行时 XSD 引擎 | MoonBit 无通用 XSD 校验器 |
| 结构体传参 | C shim | MoonBit 直接映射 | 布局与对齐在 C 侧才可靠 |
| WASM 路径 | LS-WASM component | 自定义 JS ABI | 标准化才能互操作 |
| 导出产物 | 源码 FMU 可用，WASM 实验性，native 二进制需外部 C 工具链 | 直接由 MoonBit 导出动态库 | 工具链尚不支持

替代方案的依据见 [`../research/`](../research/README.md)；跨实现差异见 [`compatibility.md`](compatibility.md)。

## 相关

[`importer.md`](importer.md) · [`master-algorithm.md`](master-algorithm.md) · [`ffi-and-abi.md`](ffi-and-abi.md) · [`xsd-and-validation.md`](xsd-and-validation.md) · [`../roadmap/roadmap.md`](../roadmap/roadmap.md)
