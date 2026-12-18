# FFI 与 ABI

FMI 接口是 C ABI：函数指针、输出参数、结构体、可变参数日志、随版本变化的布尔与整数宽度、字符串与二进制指针生命周期、平台调用约定。MoonBit 的 `extern "c"` 能声明 C 函数，但不能假设 MoonBit 类型布局与 C 一致。

## 边界

```mermaid
flowchart LR
  mb["MoonBit 业务层"] -->|"固定宽度标量、指针、字节缓冲"| shim["C shim"]
  shim -->|"官方头文件类型"| fmu["FMU 动态库"]
  fmu -.->|"日志与状态回调"| shim
  shim -.->|"借用参数"| mb
```

原则：C 边界只传固定宽度、固定布局的数据；结构体、可变参数、布尔和 `size_t` 交给 shim。字符串与二进制指针的所有权停在边界，进入 MoonBit 前复制。

## 类型约束

FMI 2 的 `valueReference` 是 32 位，`Real` 是 `double`，`Integer` 是 `int`，`Boolean` 是 C `int` 而不是 1 字节。FMI 3 的 `Boolean` 是 C `bool`，`valueReference` 固定 4 字节，整数有 8/16/32/64 位有符号与无符号，`Binary` 是指针加 `size_t`。`Int8` 在 MoonBit 侧用 `Byte` 加符号解释。`size_t` 与枚举宽度由 shim 统一转换。

不要写一个“通用 Bool 数组”同时服务 FMI 2 和 FMI 3；不要假设枚举宽度是 4 字节；不要把 MoonBit 结构体直接重解释成 C 结构体。类型映射的完整清单属于实现细节，入口见 [`dl.c`](../../src/backend/native/dl.c) 与 [`fmi2_shim.c`](../../src/backend/native/fmi2_shim.c)。

## C shim

shim 负责：

1. 把固定宽度参数转换成官方头文件类型。
2. 构造和解析回调结构体、事件信息。
3. 包装函数指针调用，处理 `size_t` 与枚举宽度。
4. 处理可变参数日志与线程安全。
5. 在边界捕获错误，不让异常穿越。

函数指针由 [`dynamic_library.mbt`](../../src/backend/native/dynamic_library.mbt) 取地址，以 `void*` 传入 shim，由 shim 按官方头文件转换。不在 MoonBit 侧手写几十个函数指针签名。

shim 用官方头文件编译，头文件按相对路径引用，只有一份。`native-stub` 把 C 文件直接编进包，不需要额外链接参数，也不需要静态库。曾考虑复用 `tonyfettes/dl`，但它钉住的依赖在当前工具链装不上，改为自研；也否决了“shim 自己 `dlopen` 并持有句柄”，那会让 shim 变成完整加载器。

## 回调

FMI 2 的日志回调是可变参数函数，不能直接映射成 MoonBit 函数。C 侧 trampoline 复制实例名、类别和消息，按 UTF-8 边界截断，再调用固定签名的 MoonBit 回调。标准允许消息按 `printf` 格式携带额外参数，但当前实现直接使用原文、忽略 `...`，并登记为已知限制；不对任意 FMU 的格式串调用 `vsnprintf`。

`stepFinished` 只记录状态；`intermediateUpdate` 在 POC 后支持；`clockUpdate` 只计数，lock/unlock 为 no-op，因为调度是单线程确定性的。日志投递由 shim 内的进程级锁串行化，见 [`moonfmi_log_lock.h`](../../src/backend/native/moonfmi_log_lock.h)。回调必须快速返回，不抛异常，不长持锁。

实例释放前先关闭日志接收端，再调用 `FreeInstance`；释放后到达的消息丢弃。退休的实例上下文保留到库卸载，避免迟到的回调写已释放内存。`componentEnvironment` 指向 C 侧分配的上下文，不能指向可能被 GC 移动的对象，生命周期覆盖实例。

C 调用 MoonBit 闭包时，闭包以 `void*` 传入，经 `FuncRef` 适配函数调用。C 传给 MoonBit 的参数是借用的，shim 调用后必须自己 `moonbit_decref`；反向传给 C 的闭包由 C 持有，释放实例时再 decref。方向容易记反。

## 结构体与数组

回调结构体与事件信息由 shim 读写，字段顺序与偏移用官方头文件加编译期断言保证，断言失败是编译错误而不是运行期读错位置。FMI 2 的“数组”通常是多个标量变量，按 `valueReference` 批量调用；FMI 3 有真正的数组，分配输出缓冲区按 `nValues` 而不是 `nValueReferences`，维度乘积用 `UInt64` 并检查溢出。

## 调用约定与符号

FMI 头文件没有显式 `__stdcall`，按平台默认 C 调用约定，Windows 上通常是 `__cdecl`；MoonBit `extern "c"` 与之对应。32 位 Windows 未验证，当前只承诺 64 位。

导入用 `dlsym` / `GetProcAddress` 取符号，大小写敏感。导出 native FMU 时 Windows 需要 `.def` 或 `__declspec(dllexport)`，Linux 默认导出，macOS 注意 `install_name`。不导出 MoonBit 运行时内部符号，生成的 C 函数名必须是 `fmi2*` / `fmi3*`，不能加前缀。

## 所有权

- `fmi2Component` / `fmi3Instance` 由宿主持有，用 `FreeInstance` 释放。
- `fmi2FMUstate` / `fmi3FMUState` 归 FMU，用 `FreeFMUState` 释放。
- getter 返回的字符串与二进制归 FMU，不释放，立即复制。
- setter 传入的字符串与二进制归宿主，调用返回后由宿主释放。
- `fmi2CallbackFunctions` 结构体归宿主，由 shim 持有到实例释放。

## 构建与 ABI 基线

导入侧在 Windows 与 Linux 均由工具链自带 C 编译器编译 `native-stub`，CRT 由同一构建决定，不出现两套运行库。C 文件不导出 MoonBit 运行时内部符号，shim 符号统一加 `moonfmi_` 前缀。

一个已验证的坑：FMI 2 的 `fmi2SetupExperiment` 在规范正文与实现里返回 `void`，但官方头文件 typedef 写成 `fmi2Status`。shim 对返回 `void` 的函数不得读取返回值，固定返回成功；在 aarch64 上读返回寄存器会得到垃圾。其余包装函数确实返回状态。

类型尺寸与字段偏移由 [`probe.c`](../../tests/abi/probe.c) 打印，并与平台基线逐字段比较。FMI 3 的 shim 尚未实现，但尺寸基线已就位。

## 错误处理

shim 统一返回 `int32_t` 状态或错误码；不使用 C++ 异常，不把 MoonBit 异常抛过 C 边界；空指针、长度不匹配、未知枚举在入口检查。段错误与栈溢出无法在进程内捕获，需要时用子进程隔离。日志队列满时丢弃记录并设置溢出标志，诊断见 [`../contract/diagnostics.md`](../contract/diagnostics.md)。

## 取舍

| 决策 | 选择 | 否决的方案 | 理由 |
| --- | --- | --- | --- |
| 结构体传参 | C shim | MoonBit 直接映射 | 布局与对齐在 C 侧才可靠 |
| 函数指针 | 地址交给 shim 转换 | MoonBit 手写签名 | 枚举与结构体难处理，易错 |
| 动态库 | 自研薄封装 | 第三方 `dl` | 当前工具链装不上 |
| 导出 FMU | 纯 C 源码 | MoonBit 运行时 | ABI 风险最低 |
| 回调参数 | C 侧借用并 decref | 传值即转移 | 与 MoonBit 实际语义不符 |

## 相关

[`importer.md`](importer.md) · [`master-algorithm.md`](master-algorithm.md) · [`exporter.md`](exporter.md) · [`../standards/headers/README.md`](../standards/headers/README.md) · [`../contract/diagnostics.md`](../contract/diagnostics.md) · [`../contract/limits.md`](../contract/limits.md)
