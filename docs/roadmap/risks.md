# 风险清单

> 风险不是“可能出问题”的清单，而是需要**触发条件、缓解措施、应急方案**的登记表。状态变化时更新。

---

## 1. 评级

| 等级 | 可能性 | 影响 |
| --- | --- | --- |
| 高 | 很可能发生 | 阻塞里程碑/需要改架构 |
| 中 | 可能发生 | 延期/增加工作量 |
| 低 | 不太可能 | 局部影响 |

---

## 2. 技术风险

### R-01 · MoonBit 不能直接导出 native 动态库

| 项目 | 内容 |
| --- | --- |
| 可能性 | 高（当前已知限制） |
| 影响 | 高：阻塞 native 二进制 FMU 导出 |
| 触发 | 尝试把 MoonBit 包构建为 `.dll/.so` 失败 |
| 缓解 | 源码 FMU 优先；生成纯 C 代码，不依赖 MoonBit 运行时 |
| 应急 | native 二进制导出降级为“实验性”；只提供源码/WASM |
| 关联 | [`../design/exporter.md`](../design/exporter.md) |

### R-02 · C shim 无法与 MoonBit native 可执行文件链接

| 项目 | 内容 |
| --- | --- |
| 可能性 | 低（已验证） |
| 影响 | 高：结构体/回调/`size_t` 绑定受阻 |
| 触发 | MoonBit 构建系统不支持外部 C 静态库/目标文件 |
| 现状 | 早期验证：`native-stub` 直接编入，Windows（MSVC）和 Linux（cc）都通，不需要额外编译/链接参数；静态库和独立 shim DLL 两条退路未使用但保留 |
| 缓解 | 已用 `native-stub`；缩小中间层范围；需要链接第三方 C 库时再评估静态库 |
| 应急 | 只对可变参数/结构体使用独立 shim DLL；其余直接 FFI |
| 关联 | [`../design/ffi-and-abi.md`](../design/ffi-and-abi.md)、[`../contract/decisions.md`](../contract/decisions.md) |

### R-03 · ABI 假设错误（布尔/枚举/`size_t`/对齐）

| 项目 | 内容 |
| --- | --- |
| 可能性 | 中 |
| 影响 | 高：崩溃/静默错误，难调试 |
| 触发 | FMI 2/3 布尔混用；32 位 `size_t`；枚举宽度不同；结构体偏移错误 |
| 现状 | Windows/Linux 的 `sizeof`/`offsetof`/枚举值基线已提交，自动检查逐字段比较；shim 另有 4 条编译期断言。32 位与 aarch64 未覆盖 |
| 缓解 | 编译期 `sizeof`/`offsetof` 断言；每个平台 ABI 测试；官方头文件编译 shim |
| 应急 | 回退到 C shim 全量转换；限制支持平台 |
| 关联 | [`../design/ffi-and-abi.md`](../design/ffi-and-abi.md) §8.3、§10.2、[`../../tests/abi/README.md`](../../tests/abi/README.md) |

### R-04 · 回调/可变参数/重入问题

| 项目 | 内容 |
| --- | --- |
| 可能性 | 中 |
| 影响 | 中–高：日志丢失、死锁、崩溃 |
| 触发 | FMI 2 logger 可变参数；FMU 内部线程回调；回调中调用 MoonBit 复杂逻辑 |
| 现状 | 截断/编码/5 万条消息内存/释放后无迟到回调/FMU 线程日志均有测试。日志可变参数不做格式化（避免执行 FMU 的格式串），多线程同时回调同一实例未验证；投递是同步的，没有队列和锁 |
| 缓解 | C 侧复制 + UTF-8 安全截断；不在回调中做重活；生命周期测试；C 调用 MoonBit 的参数是借用的，C 侧必须 `moonbit_decref`（已由内存测试发现并修正） |
| 应急 | 回调只入队，主线程轮询；异步 CS 后置 |
| 关联 | [`../design/ffi-and-abi.md`](../design/ffi-and-abi.md)、[`../contract/limits.md`](../contract/limits.md) |

### R-05 · XML/ZIP 库不成熟或不可移植

| 项目 | 内容 |
| --- | --- |
| 可能性 | 中 |
| 影响 | 中：基础能力受阻 |
| 触发 | 第三方库 API 不稳定；wasm/native 行为不一致；无安全限制；解析吞吐不足 |
| 现状 | `Milky2018/xml@0.6.1` 读 1.08 MB 说明书约 144 ms（目标 100 ms），封装层只占约 4 ms；`fzip` 不暴露符号链接属性，`unzip_list` 不返回 CRC |
| 缓解 | 优先用 `Milky2018/xml` / `fzip` 加薄封装；CRC 归因自己读中央目录；落盘前补符号链接检查；性能不够时先减事件、再评估自研子集解析器 |
| 应急 | 引入经过审计的 C 库并通过 shim；限制输入 |
| 附带 | 门禁里的 1 MB 纯解析测试(`fmu_wbtest.mbt`)在 release 下的预算是 **1000 ms**(`tests/integration/perf_budget_release.mbt`)，debug 4000 ms。旧阈值 250 ms 只有约 100 ms 余量，机器有并发负载时会超时；2026-12-04 在**未改动**的代码上实测复现（266 / 992 / 381 / 294 ms，空载 78 ms），当时的实现用 `abort()` 报超时，Windows 上表现为进程退出码 `0xc0000409`，把另外 95 条测试结果一起带走。2026-12-07 已把阈值抬到约 7 倍余量，并改成带消息的断言失败（可读的测试失败，不再杀进程）。注意细粒度回归靠 [`../reports/perf-baseline.md`](../reports/perf-baseline.md) 的 median 对比（G-03，20% 告警），硬门只抓超线性。 |
| 关联 | [`../design/xsd-and-validation.md`](../design/xsd-and-validation.md)、[`../reports/perf-baseline.md`](../reports/perf-baseline.md)、[`../contract/limits.md`](../contract/limits.md) |

### R-06 · XSD 覆盖不足/规范与 XSD 冲突

| 项目 | 内容 |
| --- | --- |
| 可能性 | 高 |
| 影响 | 中：误报/漏报 |
| 触发 | 语义规则无法用 XSD 表达；工具生成不合 XSD 的 FMU；规范正文与 XSD 不一致 |
| 缓解 | 手写语义校验；XSD 仅作 CI 外部对照，不实现 XSD 引擎；规则编号/正反例；样品对比 |
| 应急 | 以规范正文为准，记录差异；提供 `--lenient`（不默认） |
| 关联 | [`../standards/model-description.md`](../standards/model-description.md) |

### R-07 · 测试语料不可用/许可证/体积

| 项目 | 内容 |
| --- | --- |
| 可能性 | 中 |
| 影响 | 中：集成测试缺失 |
| 触发 | 无法下载 Reference-FMUs；许可证限制；仓库过大 |
| 缓解 | 固定 commit/校验和；按需下载缓存；只提交小型自造 FMU |
| 应急 | 用生成器造最小 FMU；CI 分阶段拉取 |
| 关联 | [`../design/cli-and-testing.md`](../design/cli-and-testing.md) |

### R-08 · LS-WASM 草案变更/工具链不成熟

| 项目 | 内容 |
| --- | --- |
| 可能性 | 高 |
| 影响 | 中–高：WASM 返工 |
| 触发 | WIT world 改名；manifest 变更；`wit-bindgen` 无 MoonBit 后端；canonical ABI 不支持 resource |
| 现状 | 早期验证：`wit-bindgen 0.63.0` 的 MoonBit 后端可用；G1–G6 已通过（最小组件、resource drop、string/list/record、CS 全生命周期、Chromium 自动化、回调），G7 只有调用开销初测；LS-WASM 草案 world 按 `7ee00c5` 固定，CS/ME/SE 三个接口的 WIT 函数全部接通，但第三方 ME/SE 组件仍未接入 |
| 缓解 | 隔离 `backend/wasm`；固定草案 commit/工具版本；LS-WASM 保持实验性承诺，直到第三方 ME/SE 组件互通验证完成 |
| 应急 | WASM 保持实验性；先做自定义 core wasm 试验；不阻塞本机版本 |
| 关联 | [`../design/wasm-strategy.md`](../design/wasm-strategy.md)、[`../../tests/spikes/wasm-component/README.md`](../../tests/spikes/wasm-component/README.md) |

### R-09 · wasmtime 无法给 component 调用加执行上限

| 项目 | 内容 |
| --- | --- |
| 可能性 | 高（已复现） |
| 影响 | 中：不可信 component 可让宿主编译期正常、运行期死循环 |
| 触发 | 在 `wasmtime 50.0.1` 的 component 宿主里启用 `consume_fuel`、`epoch_interruption` 或 `store_limiter` 后，实例化阶段即 panic `object used with the wrong store` |
| 现状 | 三条路径分别在 config 和 store 上试过，都会 panic，所以进程内上限放弃；`--backend wasm` 改为总是经沙箱子进程运行，父进程持 watchdog（默认 30 s，`MOONFMI_WASM_WATCHDOG_SEC` 可调），超时按退出码 6 结束，宿主编译期与其余 FMU 不受影响 |
| 缓解 | 进程级兜底已落地；若上游修好，可改回 `wasmtime_store_epoch_deadline_callback` 以获得单次调用粒度的中断；子进程继承宿主用户权限，仍不是权限沙箱 |
| 应急 | 只运行自建/已签名 component；文档与 CLI 明确 WASM 后端为实验性 |
| 关联 | [`../design/wasm-strategy.md`](../design/wasm-strategy.md)、`src/backend/wasmtime/wasmtime_shim.c` |

### R-09 · MoonBit wasm 运行时与 component 不兼容

| 项目 | 内容 |
| --- | --- |
| 可能性 | 中 |
| 影响 | 高：WASM 导出不可行 |
| 触发 | GC/内存初始化失败；WASI p2 adapter 不匹配；字符串/数组边界错误 |
| 现状 | 早期验证：core wasm → component 链路可用；GC 初始化、`cabi_realloc`、UTF-16 字符串、`list<u8>`、resource dtor 都已在 wasmtime 与 jco/Node 上验证；没有测试 WASI import、浏览器和线程 |
| 缓解 | 最小可行性试验先行；记录产物；保留本机路径 |
| 应急 | 用 C/Rust 写 guest，MoonBit 只做宿主/工具 |
| 关联 | [`../research/wasm-fmi.md`](../research/wasm-fmi.md)、[`../../tests/spikes/wasm-component/`](../../tests/spikes/wasm-component/README.md) |

### R-10 · 性能不达标

| 项目 | 内容 |
| --- | --- |
| 可能性 | 中 |
| 影响 | 中：大模型不可用 |
| 触发 | 每步多次跨 ABI；字符串/Map 查找；WASM 边界复制 |
| 缓解 | 批量 get/set；缓存 VR；预分配；基准测试 |
| 应急 | 限制模型规模；native 优化；C 热点下沉 |
| 关联 | [`../design/master-algorithm.md`](../design/master-algorithm.md) |

### R-11 · 加载不可信 native FMU 的代码执行风险

| 项目 | 内容 |
| --- | --- |
| 可能性 | 高（如果运行不可信 FMU） |
| 影响 | 高：任意代码执行 |
| 触发 | 用户加载来源不明 FMU |
| 缓解 | 默认只 validate；文档警告；`--sandbox` 子进程；WASM 长期方案 |
| 应急 | 禁用 native 加载/仅允许白名单；隔离环境运行 |
| 关联 | [`../design/importer.md`](../design/importer.md) |

### R-12 · Windows DLL 依赖/搜索路径问题

| 项目 | 内容 |
| --- | --- |
| 可能性 | 中 |
| 影响 | 中：FMU 加载失败 |
| 触发 | 同目录依赖 DLL；MSVC 运行库缺失；路径劫持 |
| 缓解 | 绝对路径；受限搜索目录；诊断缺失依赖；测试真实 FMU |
| 应急 | 提供依赖扫描/安装说明；用户显式配置搜索路径 |
| 关联 | [`../design/importer.md`](../design/importer.md) |

### R-13 · ME 求解器范围被高估

| 项目 | 内容 |
| --- | --- |
| 可能性 | 高 |
| 影响 | 中：用户期望落空 |
| 触发 | 刚性/DAE/大量事件模型 |
| 缓解 | 文档明确“非通用求解器”；先 Euler/RK4；外部求解器接口 |
| 应急 | 只支持教学/轻量模型；导出到成熟工具 |
| 关联 | [`../design/master-algorithm.md`](../design/master-algorithm.md) |

### R-14 · FMI 3 SE 时钟/抢占语义复杂

| 项目 | 内容 |
| --- | --- |
| 可能性 | 高 |
| 影响 | 中：调度语义偏差 |
| 触发 | 多速率/触发时钟；线程/抢占；调度顺序 |
| 缓解 | 已交付区间、触发与倒计时时钟及优先级排序，见 [`../design/master-algorithm.md`](../design/master-algorithm.md)；不实现 guest 线程或抢占，SE 组件按宿主调度执行 |
| 应急 | 时钟触发由宿主策略驱动，CLI 不暴露脚本化触发 |
| 关联 | [`../design/master-algorithm.md`](../design/master-algorithm.md) |

### R-15 · 事件震荡/零步长/死循环

| 项目 | 内容 |
| --- | --- |
| 可能性 | 中 |
| 影响 | 中：仿真卡死 |
| 触发 | 事件迭代不收敛；Discard 重试；输入突变 |
| 缓解 | 事件迭代上限；最大步数；超时；诊断 |
| 应急 | 终止并输出部分结果/事件日志 |
| 关联 | [`../design/master-algorithm.md`](../design/master-algorithm.md) |

### R-16 · 打包不可复现

| 项目 | 内容 |
| --- | --- |
| 可能性 | 中 |
| 影响 | 低–中：供应链/CI 差异 |
| 触发 | ZIP 时间戳/顺序/权限；绝对路径；工具版本 |
| 缓解 | 确定性 ZIP；固定时间戳/排序；哈希测试 |
| 应急 | 提供“可复现模式”文档；CI 固定环境 |
| 关联 | [`../design/packaging.md`](../design/packaging.md) |

### R-17 · 工具链版本漂移

| 项目 | 内容 |
| --- | --- |
| 可能性 | 高 |
| 影响 | 中：构建/ABI 变化 |
| 触发 | MoonBit/wasm-tools/wit-bindgen/jco 升级 |
| 缓解 | 固定版本；CI 记录版本；升级单独 PR |
| 应急 | 回退版本；隔离实验分支 |
| 关联 | [`../research/moonbit-ecosystem.md`](../research/moonbit-ecosystem.md) |

### R-18 · 文档与实现漂移

| 项目 | 内容 |
| --- | --- |
| 可能性 | 高 |
| 影响 | 中：误导贡献者 |
| 触发 | 设计变更未更新文档；示例失效 |
| 缓解 | DoD 包含文档；链接检查；示例 CI |
| 应急 | 标记过时章节；版本化文档 |
| 关联 | [`../AGENTS.md`](../AGENTS.md) |

### R-19 · 测试不稳定（flaky）

| 项目 | 内容 |
| --- | --- |
| 可能性 | 中 |
| 影响 | 中：CI 不可信 |
| 触发 | 时间/浮点/并发/外部下载 |
| 缓解 | 固定种子/容差；离线缓存；重试仅用于已知外部因素 |
| 应急 | 隔离 flaky 测试；记录 issue |
| 关联 | [`../design/cli-and-testing.md`](../design/cli-and-testing.md) |

### R-20 · 规范歧义/工具实现差异

| 项目 | 内容 |
| --- | --- |
| 可能性 | 高 |
| 影响 | 中：兼容性争议 |
| 触发 | 默认值/事件/字符串/平台细节不一致 |
| 缓解 | 以官方头文件/规范正文为准；交叉检查；记录差异 |
| 应急 | 提供兼容开关；不静默“修好” |
| 关联 | [`../research/fmpy.md`](../research/fmpy.md) |

---

## 3. 项目风险

### R-21 · 范围蔓延

- 触发：同时做 FMI 1/2/3、SE、浏览器、导出、GUI；
- 缓解：MVP 定义；明确不做的边界；每个功能域单列缺口；
- 应急：优先保导入与 CS/ME 仿真，导出与 WASM 延后。

### R-22 · 单人/小团队 bus factor

- 触发：关键开发者离开；
- 缓解：文档、测试、代码评审、避免“只有一个人懂”的模块；
- 应急：优先保留核心解析/导入路径。

### R-23 · 依赖许可证不兼容

- 触发：引入 GPL/商业库；
- 缓解：依赖审计；优先 MIT/Apache/BSD；记录许可证；
- 应急：替换/自研；隔离动态依赖。

### R-24 · CI 未在托管环境首跑（已关闭）

- 现状：**已关闭（2026-11-17）**。GitHub Actions 对 `4443d7d` 跑通：
  `check (ubuntu-latest)` 与 `check (windows-latest)` 均 success
  （run [44003079369](https://github.com/MuVirus/MoonFMI/actions/runs/44003079369)，
  Ubuntu 约 1.5 分钟、Windows 约 2.7 分钟）。
- 首跑暴露并修复的问题：导出集成测试硬编码了 `win64/.dll` 与
  `x86_64-windows`，Linux 上生成的 FMU 找不到 `linux64` 二进制。测试改为按
  宿主平台推导平台目录、库扩展名和 clang 参数（`-shared` / `-dynamiclib` /
  `-shared -fPIC`），并在 WSL Ubuntu 22.04 复现验证。
- 遗留（2026-11-27 关闭）：工具链曾无法固定版本（上游只发布 `latest`），版本
  漂移由 "Show toolchain versions" 步骤观测；上游现在发布带版本号的构件
  （`binaries/<version>/…`、`cores/core-<version>…`），两个安装脚本都接受版本
  参数，CI 已锁定 `1.0.0-rc2+ca74ebe6d`，漂移不再是风险项（见
  [`../research/moonbit-ecosystem.md`](../research/moonbit-ecosystem.md) §13.4）。
- 关联：[`../../.github/workflows/ci.yml`](../../.github/workflows/ci.yml)、[`../../scripts/check.mbtx`](../../scripts/check.mbtx)。

---

## 4. 风险矩阵

| 影响 \ 可能性 | 低 | 中 | 高 |
| --- | --- | --- | --- |
| 高 | R-02, R-03 | R-09 | R-01, R-11 |
| 中 | R-16 | R-04, R-05, R-07, R-10, R-12, R-15, R-19, R-20 | R-06, R-08, R-13, R-14, R-17, R-18 |
| 低 | — | R-23 | R-21, R-22 |

---

## 5. 评审节奏

- 每次发布评审：确认高风险项有缓解计划；
- 风险消失时：更新可能性/影响并关闭；
- 工具链、ABI 或 WASM 目标变化前：专门评审对应风险；
- 发布前：安全、许可证、可复现性专项检查。

---

## 6. 相关文档

- 路线图：[`roadmap.md`](roadmap.md)
- 功能缺口：[`roadmap.md`](roadmap.md)
- 架构：[`../design/architecture.md`](../design/architecture.md)
- 工具链：[`../research/moonbit-ecosystem.md`](../research/moonbit-ecosystem.md)
