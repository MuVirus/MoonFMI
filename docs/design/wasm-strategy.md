# WASM 策略

WASM 不是 native 导入器的替代品，而是第二个后端：native 加载动态库，WASM 加载 component。标准路径是 FMI-LS-WASM；自定义 JS ABI 只用于内部 POC，不对外。

```mermaid
flowchart TB
  sim["sim 主算法"] --> fmi["fmi Instance 抽象"]
  fmi --> native["backend/native"]
  fmi --> wasm["backend/wasm"]
  native --> nfmu["native FMU"]
  wasm --> wfmu["LS-WASM FMU"]
```

```mermaid
sequenceDiagram
  participant S as "MoonBit 源码"
  participant C as "core wasm"
  participant T as "wasm-tools"
  participant H as "宿主"
  S->>C: moon build --target wasm
  C->>T: component embed 与 new
  T->>H: 可加载 component
  H->>H: 实例化 resource 并步进
```

## 结论

先做宿主再做 guest：如果 MoonBit 作为宿主更容易，可以先跑通 wasmtime 加载第三方 component，再反推导出 guest 需求。宿主实现覆盖 CS、ME 与 SE：SE 由宿主按时钟调度驱动，不依赖 guest 线程或抢占模型。工具链风险隔离在 `backend/wasm` 一个包，导出侧的 WIT 生成留在 `export`。

## 产物与工具链

MoonBit 的直接产物是 core wasm，不是 component。正式路径是 core module → `wit-bindgen` 生成 guest 绑定 → `wasm-tools component embed/new` → component → 放入 `binaries/wasm32-wasip2/`。关键问题不是能否编译成 wasm，而是运行时能否在 component 中初始化、canonical ABI 是否支持字符串/列表/资源/可选值、WIT 与 WASI 适配是否匹配、生成的 component 是否保留 GC 与内存管理。

工具链变化快，项目固定 MoonBit、`wasm-tools`、`wit-bindgen`、`jco`/wasmtime 与 LS-WASM 草案 commit；来源记录在 [`../references/links.md`](../references/links.md)，CI 输出版本。G1–G3 的实际版本与命令见 [`../../tests/spikes/wasm-component/README.md`](../../tests/spikes/wasm-component/README.md)。

## FMU 布局

平台目录固定为 `wasm32-wasip2`；`.wasm` 必须是 Component Model component，不是 core module；文件名等于接口的 `modelIdentifier`；manifest 放在 `extra/org.modelica.fmi-ls-wasm/` 并通过 FMI 3 分层标准 manifest 的 XSD；`modelDescription.xml` 仍是 FMI 3。一个 FMU 可以同时含 native 与 wasm 二进制，导入器按配置选择。

## World 与资源

| FMU 类型 | World | 实例资源 |
| --- | --- | --- |
| ME | `fmi:fmi3/world.model-exchange-fmu` | `model-exchange-instance` |
| CS | `fmi:fmi3/world.co-simulation-fmu` | `co-simulation-instance` |
| SE | `fmi:fmi3/world.scheduled-execution-fmu` | `scheduled-execution-instance` |

world 选择放在导出器，由接口种类决定。`fmi3Instance` 不暴露为整数句柄；resource 的 `drop` 自动释放实例，宿主持有的类型就是具体接口类型，因此不可能在 CS 实例上误调 ME 方法。

| FMU 类型 | guest 导出 | guest 导入 |
| --- | --- | --- |
| ME | `common`、`model-exchange` | `callbacks` |
| CS | `common`、`co-simulation` | `callbacks`，可选 `intermediate-update-callbacks` |
| SE | `common`、`scheduled-execution` | `callbacks` |
| 主算法 | `callbacks`、`intermediate-update-callbacks` | 各接口 world |

host 与 guest 的角色在 world 上对称：FMU 导出仿真接口、导入回调；主算法反过来导出回调、导入仿真接口。这样同一套 WIT 既能描述 FMU，也能描述驱动它的宿主。

## 类型映射

FMI 3 的基础类型映射到 WIT 的定宽整数与浮点，`fmi3String` 映射 `string` 并以 UTF-8 为边界，`fmi3Binary` 与 `fmi3FMUState` 映射字节列表，`fmi3Clock` 映射布尔。并行数组 `vrs[]` 与 `values[]` 合成记录，避免长度不一致；`toleranceDefined + tolerance` 合成可选值；多输出参数合成记录。

`fmi3Boolean` 在 native 头文件与 WIT 中都是布尔，不按整数处理。字符串不做 NUL 结尾，WIT 用长度前缀，MoonBit 侧注意 UTF-16 到 UTF-8 的转换。

## 回调

日志、时钟更新、抢占锁与解锁、中间更新分别映射为 WIT import。`fmi3InstanceEnvironment` 在 component 中由资源与闭包语义取代，不传递裸指针。宿主把回调注册为 host function，并负责字符串与数组的 canonical ABI 复制。

## 导入与校验

`Fmu::open` 先解析模型描述；用户指定 wasm 后端时要求对应 component 存在；自动选择时优先 native，回退 wasm；两者都没有则报错并列出可用后端。不能只凭扩展名判断，必须校验 component 结构与 manifest。校验包括 `wasm-tools validate`、`component wit` 对照 LS-WASM world、manifest XSD、`modelIdentifier` 与文件名一致、FMI 版本为 3.0.x，以及组件导入的 WASI 接口是否在宿主能力范围内。实现见 [`src/fmi/wasm_manifest.mbt`](../../src/fmi/wasm_manifest.mbt)、[`src/backend/wasm/wasm.mbt`](../../src/backend/wasm/wasm.mbt) 与 [`src/backend/wasmtime/`](../../src/backend/wasmtime/wasmtime.mbt)（运行时解析 wasmtime C API 的宿主驱动）。

## 宿主实现

native 宿主走 wasmtime component API，注册回调 host function，处理资源生命周期，把 trap 转成 `FmiError`，并限制内存与执行时间。当前实现见 [`src/backend/wasmtime/`](../../src/backend/wasmtime/wasmtime.mbt)：运行时解析 wasmtime（`MOONFMI_WASMTIME_DLL`），驱动 LS-WASM 的 CS、ME 与 SE 三个接口（common / co-simulation / model-exchange / scheduled-execution / callbacks），变量与时钟通道按 WIT 的 `list<>` 形状同时提供单值与批量接口，并通过 `WasmCsInstance`、`WasmMeInstance`、`WasmSeInstance` 接入主算法与 `simulate --backend wasm`；三个接口都支持 `get/set-fmu-state`，可作回滚点；缺运行时时按加载失败退出 1。浏览器宿主走 `jco` 转译成 JS 加 core wasm，配合 WASI shim；纯浏览器没有文件系统，`resourcePath` 按规范传空，`resources/` 由预打开目录或虚拟文件系统提供。

CS、ME、SE 三个驱动共用同一组 C helper：单值通道走 `mw_g_val_list`、`mw_g_str`、`mw_g_int`，列表形状的通道与导数走 `mw_g_batch_set`、`mw_g_batch_read`、`mw_g_derivative`，时钟小数与分数另有 `mw_g_decimal_batch_read` 与 `mw_g_fraction_batch_set/read`，调试日志分类走 `mw_g_debug_logging`；差异只在 handle 类型与 discovery 字段名。读操作要么写进调用方缓冲区，要么暂存在 handle 的 `last_*` 槽位。

大数组避免频繁跨边界复制，重计算放进 Web Worker，不支持同步阻塞文件 I/O。`sim` 只依赖 `fmi` 的 `Instance`，因此 native CS 主算法可直接驱动 wasm CS 实例，结果记录、输入源与事件循环无需重写。

## 导出 LS-WASM

流程是 IR → 生成 guest 源码 → 编译 wasm → 生成或嵌入 WIT → component 化 → 生成 manifest → 复用模型描述 → 打包 → 校验。每个接口生成 `common`、`co-simulation` 或 `model-exchange`、以及 `callbacks`。生成代码不依赖文件系统与线程，数组长度来自模型描述，越界返回错误，资源释放时清空内存，MoonBit 异常转成状态码而不让 trap 穿越边界。实现见 [`src/export/wasm_codegen.mbt`](../../src/export/wasm_codegen.mbt) 与 [`src/export/wasm_export.mbt`](../../src/export/wasm_export.mbt)。

manifest 至少包含标准版本与实现版本、world 名称、组件入口、能力声明与 WASI 依赖。WASM FMU 不声明 native-only 能力，模型标识与 `.wasm` 文件名一致。

## 安全模型

组件只能访问宿主显式提供的 imports；文件访问通过 WASI 能力授予，默认不给任意路径；限制内存与执行时间；不把宿主回调暴露成任意文件或网络访问；第三方 component 仍需签名与校验和。LS-WASM 草案本身不定义权限模型，需要宿主补充。与 native 相比，WASM 更适合运行不可信 FMU。

## POC 验证状态

G1 component 化、G2 resource、G3 字符串与列表已通过；G4 最小 CS、G5 浏览器、G6 回调、G7 性能尚未全部完成，其中 G5 只到 `jco` 加 Node，G7 只有调用开销初测、没有 native 对照。探针在 [`../../tests/spikes/wasm-component/`](../../tests/spikes/wasm-component/README.md)，宿主侧用例在 [`../../tests/fmu-wasm/host/`](../../tests/fmu-wasm/host/)。这些未完成项是 WASM 导出保持实验状态的原因，不阻塞 native 路线。

## 备选与降级

标准路径是 LS-WASM component；内部 POC 可以用自定义 core wasm ABI；有源码的 FMU 可以 Emscripten 转译；教学演示可以 JS 重实现。降级原则是不把非标准 ABI 伪装成 FMI；使用自定义 ABI 时必须在 FMU 中明确标注扩展，导入器默认拒绝。

| 决策 | 选择 | 否决 |
| --- | --- | --- |
| WASM 标准 | LS-WASM | 自定义 ABI |
| 首期接口 | CS/ME | 全接口 |
| 组件化工具 | `wasm-tools` 与 `wit-bindgen` | 手写 canonical ABI |
| 浏览器 | `jco` | 自研 JS glue |
| native 宿主 | wasmtime | wasmer |
| 后端隔离 | 独立 `backend/wasm` 包 | 条件编译混在一起 |

MoonBit 没有 feature flag，只能靠包级 target 隔离，所以后端独立成包；代价是 wasm-only 包没有 `.mbti` 契约检查。这些取舍的依据见 [`../research/wasm-fmi.md`](../research/wasm-fmi.md) 与 [`../research/moonbit-ecosystem.md`](../research/moonbit-ecosystem.md)。

## 相关

[`exporter.md`](exporter.md) · [`architecture.md`](architecture.md) · [`packaging.md`](packaging.md) · [`../research/wasm-fmi.md`](../research/wasm-fmi.md) · [`../reports/browser-poc.md`](../reports/browser-poc.md)
