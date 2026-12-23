# 功能路线图

常驻文档：按功能域记录 MoonFMI 现在有什么、缺什么、往哪走。不是阶段计划，也不记录已完成任务的流水账——临时计划另建文件，执行完即删。

## 怎么读

- 状态：✅ 已交付且有测试或报告；◐ 部分可用；⬜ 未实现。
- 缺口按优先级标注：**P2** 重要但不阻塞当前可用性，**P3** 优化、探索或生态。
- 设计写进 [`../design/`](../design/README.md)，承诺写进 [`../contract/`](../contract/README.md)，实测证据在 [`../reports/`](../reports/README.md)。这里只做索引和取舍判断。

| 功能域 | 状态 | 主要缺口 |
| --- | --- | --- |
| 解析与校验 | ◐ | FMI 3 `InitialUnknown` 依赖类型限制 |
| 导入与平台选择 | ✅ | 32 位 Windows、aarch64 未验证 |
| 仿真主算法 | ✅ | 刚性求解器不在范围 |
| 多 FMU 耦合 | ◐ | 非 Real 连接未进结果记录 |
| 导出 | ◐ | native 依赖外部 C 工具链，WASM 子集 |
| WASM 后端与浏览器 | ◐ | 第三方 ME/SE 组件互通、Firefox 自动化 |
| CLI、配置与诊断 | ✅ | 无已知缺口 |
| 测试与交叉检查 | ◐ | 全量 fmi-cross-check harness |
| 安全与性能 | ◐ | 多线程日志、二进制可复现 |
| 文档与生态 | ✅ | 依赖准入持续评估 |

---

## 1. 解析与校验

不执行 FMU 也能判断它是否合规：`zip` 解开容器，`xml` 做安全解析，`schema` 建立 FMI 2/3 类型化模型、索引与语义规则，`validate` / `info` 只走这一层。

### 现状

- 规则码 MD-001…MD-063 覆盖根元素、变量组合、数组与时钟、模型结构、单位、安全；每条有正例和反例，矩阵在 `tests/integration/rule_samples_wbtest.mbt`。
- XSD 只在 CI 对照，不参与运行时校验；字段覆盖 FMI 2 92/92、FMI 3 model-description 144/144，见 [`../reports/field-coverage.md`](../reports/field-coverage.md)。
- 解析上限（大小、深度、实体、属性数）在自有代码里实现，见 [`../contract/limits.md`](../contract/limits.md)。

### 缺口

- ⬜ **P3** FMI 3 `InitialUnknown` 的 `dependenciesKind` 只允许 `dependent`、`constant`，其它列表还允许 `fixed`/`tunable`/`discrete`；当前按同一集合校验。
- ◐ 全 FMI 3 XSD 口径 150/195：剩余项属于 `buildDescription`、terminals 等别的标准文件，按使用频率逐项补。
- 不做：运行时 XSD 校验、自动修复非法 FMU。

---

## 2. 导入与平台选择

打开 FMU、选平台、加载动态库、建立实例；模型描述不可变，实例可多开。

### 现状

- 解压带路径穿越、压缩炸弹、条目名二次校验；平台选择按目录匹配，缺失时列出可用目录。
- native 后端用 `dlopen` 加 C shim，FMI 2/3 资源路径按版本分流；Windows x64 与 Linux x64 都有真实 FMU 实测，见 [`../reports/crosscheck.md`](../reports/crosscheck.md)。

### 缺口

- ⬜ **P2** 32 位 Windows 未验证：shim 的类型转换已按 32 位写，但没有跑过。
- ⬜ **P3** aarch64 未进 CI 矩阵。
- 不做：浏览器直接加载 native FMU。

---

## 3. 仿真主算法

`sim` 只依赖 `fmi` 的实例抽象，同一套主算法驱动 CS、ME、SE。

### 现状

- CS：通信点、事件处理、`Discard` 回滚与步长减半重试、早退、中间更新、时钟调度。
- ME：Euler、经典 RK4、RKF45 自适应、事件检测与 `completedIntegratorStep`、标称值变化。
- SE：`constant`/`countdown`/`triggered` 输入时钟、priority 排序、输出时钟级联，参考时间线用 `Clocks.fmu` 验证。
- 结果记录覆盖 Real、Integer、Boolean 与 FMI 3 String/Binary 通道。

### 缺口

- ◐ **P3** CLI 的 `--solver` 只暴露 `euler`/`rk4`，库层的自适应没开放。
- 不做：刚性求解器、通用 DAE、稀疏线性代数；边界写在 [`../design/master-algorithm.md`](../design/master-algorithm.md)。

---

## 4. 多 FMU 耦合

多个参与者按连接组合成一个 co-simulation，按拓扑序步进。

### 现状

- 类型化连接（Real/Integer/Boolean/String/Clock）、跨 FMU 时钟连线、自连与代数环处理；端到端用导出的 Dahlquist 与 Gain 对照解析解，见 [`../design/coupling.md`](../design/coupling.md)。

### 缺口

- ◐ **P3** 耦合结果的 JSON 只记录 Real 连接，Integer 与 Boolean 连接取值未进结果。
- ◐ 高阶外推未实现；当前常量外推是明确取舍，不是欠账。

---

## 5. 导出

把受限模型 IR 变成标准 FMU：源码、native 二进制、WASM 三种产物共用 IR 与模型描述生成。

### 现状

- 源码 FMU：FMI 2/3，C99 模型实现与入口、CMake、FMI 3 `buildDescription.xml`。
- native 二进制：纯 C 路径，外部 C 工具链编译后打包。
- 导出前复用 `schema` 语义校验；导出后 XSD 校验、回读、最小仿真、解析解对照与重解析 fuzz。
- 打包确定性：固定顺序、固定时间戳、`guid` 来自内容哈希。

### 缺口

- ◐ **P2** native 二进制依赖外部 C 编译器；MoonBit 直接导出动态库的路径仍是实验性的。
- ◐ **P2** WASM 导出只覆盖 Float64 标量子集与固定 world。
- 不做：Modelica 语法、DAE 指标约简、稀疏 Jacobian。

---

## 6. WASM 后端与浏览器

WASM 是第二后端：native 加载动态库，WASM 加载 LS-WASM component。

### 现状

- component 化、resource 生命周期、字符串与列表往返、Adder CS 全生命周期、wasmtime 宿主回调。
- 浏览器：`jco` 加 Node 打通，Chromium 自动化实测，见 [`../reports/browser-poc.md`](../reports/browser-poc.md)。
- WASM 导出器生成 guest、WIT、manifest 与布局，导入器拒绝缺 manifest 的半成品。
- 宿主驱动 `src/backend/wasmtime` 运行时解析 wasmtime C API，按 LS-WASM 的 `fmi:fmi3/common`、`co-simulation`、`callbacks` 接口完成编译、实例化、回调与 resource 生命周期；`simulate --backend wasm` 可驱动 CS、ME 与 SE 组件，缺 wasmtime 运行时报加载失败（退出 1）。
- CS、ME、SE 三个驱动的变量通道（Boolean、8/16/32/64 位有符号与无符号整数、Float32/64、String、Binary、Clock）按 WIT 的 `list<>` 形状同时提供单值与批量接口；时钟间隔与偏移（十进制与分数）、FMU 状态、依赖计数/依赖表、方向与伴随导数、调试日志（含分类列表）与配置/事件模式都已打通，ME/CS 另有输出导数。`read_real_values` 用 Float64 批量读取，数组输出不再重复首元素。宿主测试各自覆盖一条真实调用链。

### 缺口

- ⬜ **P2** 第三方 ME/SE 组件互通：语料里只有 CS（Reference-FMUs Feedthrough），ME 与 SE 驱动只在仓库内自建的 guest 上验证；接入真实第三方组件后需重跑 `wasm_{cs,me,se}_wbtest` 与 `tests/integration/wasm_*`。
- ⬜ **P3** Firefox 只有手工步骤，没有自动化。
- ◐ **P3** 性能只有调用开销初测，缺 native 对照。
- 不做：把自定义 JS ABI 对外，或把非标准 ABI 伪装成 FMI。

---

## 7. CLI、配置与诊断

命令行是组合根：解析参数、选后端、调 `sim`/`export`，输出文本或 JSON。

### 现状

- 子命令：`validate`、`info`、`simulate`、`couple`、`package`、`export`、`doctor`，全部有 `--help` 与示例。
- `--json` 输出带 `schema` 版本，退出码 0–7，契约见 [`../contract/cli.md`](../contract/cli.md)。
- `--sha256` 预校验摘要，`--sandbox` 崩溃隔离加看门狗，`--timeout`、`--set`、`--backend` 可用。
- 配置三层：CLI 覆盖环境变量，环境变量覆盖文件；键名与 moonfig 版本见 [`../design/config-layer.md`](../design/config-layer.md)。

### 缺口

- 无已知代码缺口。上游库的能力缺口记在 [`moonfig-gaps.md`](moonfig-gaps.md)，不在这里重复。
- 不做：shell completion（可选功能，未排期）。

---

## 8. 测试与交叉检查

### 现状

- 单元、白盒、黑盒与集成测试共 280 条，`scripts/check.mbtx` 串起格式、接口、依赖方向、ABI、语料与示例。
- 规则矩阵断言每个样品的码、顺序、数量与级别；fuzz 固定种子回归。
- 交叉检查覆盖 12 个 Reference-FMUs、23 个接口组合；FMPy 对照见 [`../reports/fmpy-comparison.md`](../reports/fmpy-comparison.md)。
- 性能基线加预算门，见 [`../reports/perf-baseline.md`](../reports/perf-baseline.md)。

### 缺口

- ⬜ **P2** 全量 fmi-cross-check harness 未接入：现在是语料子集加提交树生成，不是官方全套矩阵。
- ◐ **P3** 13 个语料样品只有 5 个进黑盒集成测试，其余靠接口矩阵覆盖。
- ⬜ **P3** 平台矩阵缺 32 位与 aarch64（见「导入与平台选择」）。

---

## 9. 安全与性能

### 现状

- 威胁模型与防线位置见 [`../design/security.md`](../design/security.md)，残余风险 R1–R7 在 [`../reports/security-review.md`](../reports/security-review.md)。
- ZIP/XML 双层校验、XXE 与压缩炸弹防护、加载失败隔离、沙箱与超时。
- 性能模型按相位拆解，预算是回归报警线而不是绝对指标；CI 用同会话 A/B 判定回归。

### 缺口

- ⬜ **P3** 同一实例的多线程日志回调未验证：投递同步加锁，但没有并发用例。
- ⬜ **P3** CLI 二进制不是逐字节可复现：FMU 已确定性，可执行文件还差链接器 `SOURCE_DATE_EPOCH` 支持；发布以 sha256 为准。
- 不做：权限沙箱；`--sandbox` 只做崩溃隔离与看门狗。

---

## 10. 文档与生态

### 现状

- `docs/` 每个目录都有 `README.md` 与 `AGENTS.md`；`design/` 图优先，`contract/` 承载承诺，`reports/` 存证据；`scripts/check-docs.mbtx` 进 CI。
- 依赖准入有记录与评估，见 [`../research/moonbit-ecosystem.md`](../research/moonbit-ecosystem.md)；发布附 SBOM 与校验和，见 [`release-checklist.md`](release-checklist.md)。

### 缺口

- ◐ **P3** 依赖准入是持续工作：新版本先评估后升级，结论写进研究文档。
- ◐ **P3** `design/` 的 mermaid 只在结构层面检查，真实渲染验证依赖 Linux CI。
- 不做：云端服务与账号系统。

---

## 临时计划

一次性计划（例如某个版本的收尾清单）不属于本文：单独建文件，执行完删除，结论留在 [`../contract/decisions.md`](../contract/decisions.md) 或 [`../reports/`](../reports/README.md)。当前没有进行中的临时计划。
