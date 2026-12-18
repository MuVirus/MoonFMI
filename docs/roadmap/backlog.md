# 任务 Backlog

> 状态：提案。优先级 P0/P1/P2/P3；规模 S（≤1 天）、M（2–5 天）、L（1–2 周）、XL（>2 周）。依赖用任务 ID 表示。
> P0 阶段已收口，结论与证据见 [`../contract/decisions.md`](../contract/decisions.md) 与 [`../../tests/spikes/wasm-component/`](../../tests/spikes/wasm-component/README.md)。

---

## 1. 使用方式

- 每个任务应能独立验收；
- 完成任务时更新本表状态；
- 新增任务先判断是否属于现有 epic；
- 不在任务中隐藏“大重构”；大重构拆成可回滚的步骤。

状态：`todo` / `doing` / `done` / `blocked` / `dropped`。

---

## 2. Epic A · 基础设施

| ID | 任务 | 优先级 | 规模 | 依赖 | 验收 |
| --- | --- | --- | --- | --- | --- |
| A-01 | 建立 `zip`、`xml`、`schema`、`fmi`、`backend/*`、`sim`、`export`、`cli` 包骨架 | P0 | S | — | `moon check` 通过，依赖方向符合架构 |
| A-02 | CI：fmt/info/test + Windows/Linux | P0 | M | A-01 | PR 必须全绿 |
| A-03 | 测试语料清单与校验和 | P0 | S | — | `tests/data/README` 记录来源/许可 |
| A-04 ✅ | XSD 对照检查（可选，外部工具 xmllint/lxml） | P0 | S | A-03 | 四类样品预期结果写死；工具可用时能复现（`tests/data/validate-xsd.ps1`，CI Windows 步骤） |
| A-05 | Spike：`dl` 加载自建动态库 | P0 | S | — | Windows/Linux 调用成功 |
| A-06 | Spike：C shim 链接 MoonBit native | P0 | M | — | 明确可行/退路并记录 |
| A-07 | Spike：MoonBit wasm → component | P0 | M | — | wasmtime 调用成功 |
| A-08 ✅ | 基准测试脚手架 | P2 | S | A-02 | bench 测试打印 min/median/max(ms),基线见 docs/reports/perf-baseline.md |


---

## 3. Epic B · 解析与校验

| ID | 任务 | 优先级 | 规模 | 依赖 | 验收 |
| --- | --- | --- | --- | --- | --- |
| B-01 ✅ | XML 读取封装（`Milky2018/xml`） | P0 | M | A-01 | 事件流/行列号/错误 |
| B-02 ✅ | XML 安全限制（DTD/实体/大小/深度） | P0 | M | B-01 | 恶意样品被拒绝 |
| B-03 ✅ | ZIP 只读 + 条目枚举（`fzip`） | P0 | M | A-01 | 读取真实 FMU |
| B-04 ✅ | ZIP 路径穿越/炸弹防护 | P0 | M | B-03 | 负例测试 |
| B-05 ✅ | ZIP 确定性写入 | P2 | M | B-03 | 两次打包哈希一致 |
| B-06 ✅ | 公共值/类型/单位模型 | P0 | M | A-01 | 单元测试 |
| B-07 ✅ | FMI 2 类型化模型描述 | P0 | L | B-01 | 最小/完整 fixture |
| B-08 ✅ | FMI 3 类型化模型描述 | P0 | L | B-01 | 最小/完整 fixture |
| B-09 ✅ | 默认值与“显式提供”语义 | P0 | M | B-07/B-08 | 诊断可区分默认值 |
| B-10 ✅ | 索引构建（name/vr/type/unit） | P0 | M | B-07/B-08 | O(n) 测试 |
| B-11 ✅ | MD-001…007 根/接口规则 | P1 | S | B-10 | 正反例 |
| B-12 ✅ | MD-010…020 变量规则 | P1 | L | B-10 | 正反例 |
| B-13 ✅ | MD-030…036 数组/Clock | P1 | L | B-08 | FMI 3 正反例 |
| B-14 ✅ | MD-040…049 模型结构 | P1 | L | B-10 | FMI 2/3 正反例 |
| B-15 ✅ | MD-050…054 单位/类型 | P1 | M | B-10 | 正反例；MD-052（整数指数）于 0.8.1 补实现——0.7.0 收尾时该行误标完成 |
| B-16 ✅ | MD-060…063 安全规则 | P1 | M | B-03/B-04 | 恶意语料 |
| B-17 ✅ | 诊断对象/排序/去重 | P1 | M | B-11…B-16 | golden 快照 |
| B-18 ✅ | `moonfmi validate` 文本/JSON | P1 | M | B-17 | 退出码/JSON 稳定 |
| B-19 ✅ | 字段覆盖脚本（XSD vs 模型） | P2 | M | B-07/B-08 | `tools/field-coverage.mjs` + `docs/reports/field-coverage.md`（FMI 2 92/92、FMI 3 model-description 144/144；全 FMI 3 XSD 口径 150/195，超出部分归别的标准文件） |
| B-20 ✅ | fuzz 固定种子回归 | P2 | M | B-02/B-04 | 无 panic/OOM |

---

## 4. Epic C · native 运行时

| ID | 任务 | 优先级 | 规模 | 依赖 | 验收 |
| --- | --- | --- | --- | --- | --- |
| C-01 ✅ | `Backend`/`Instance` 抽象 | P0 | M | B-06 | 主算法可 mock |
| C-02 ✅ | 主机平台 → 目录映射 | P0 | S | — | 平台矩阵测试 |
| C-03 ✅ | FMU 安全解压 | P0 | M | B-04 | 私有临时目录/清理 |
| C-04 ✅ | 动态库加载（绝对路径/依赖） | P0 | M | A-05/C-03 | Windows/Linux |
| C-05 ✅ | 符号表绑定/可选符号 | P0 | M | C-04 ✅ | 缺失符号可定位 |
| C-06 ✅ | C shim：回调/结构体/日志 | P0 | L | A-06 | 日志测试 |
| C-07 ✅ | FMI 2 实例化/释放 | P1 | M | C-05/C-06 | 真实 FMU（P2 核心路径，2026-11-07） |
| C-08 ✅ | FMI 2 get/set/状态码 | P1 | L | C-07 | Real（P2）+ Integer/Boolean 数组/单值绑定（2026-11-18，Feedthrough 真实 FMU roundtrip）；String 通道绑定层已于 2026-11-18 完成（FMI 2/3 一致，shim 管 FMI 2 指针生命周期），0.7.0 经 `simulate --set` 与 Feedthrough 端到端验证 |
| C-09 ✅ | FMI 2 状态保存/序列化 | P2 | M | C-08 | 能力缺失报错（commit 21ebba1，Get/Set/Free/Serialize/Deserialize 全链路） |
| C-10 ✅ | CS 主算法 | P1 | L | C-08 | BouncingBall |
| C-11 ✅ | CS 事件/回滚/早退 | P1 | L | C-10 ✅ | Discard 回滚+步长减半重试(上限 5)+FMI 3 lastSuccessfulTime 续跑;FMI 3 早退收敛已存在于绑定层;见 master-algorithm.md §3.5 与 2026-11-18 记录 |
| C-12 ✅ | 结果记录 CSV/内存 | P1 | M | C-10 ✅ | 列稳定 |
| C-13 ✅ | ME 主算法（Euler/RK4） | P2 | L | C-08 | VanDerPol |
| C-14 ✅ | ME 事件检测 | P2 | L | C-13 | 事件时间测试 |
| C-15 ✅ | FMI 3 实例化（CS/ME） | P1 | L | C-06/B-08 | Reference-FMU |
| C-16 ✅ | FMI 3 新类型/数组 | P1 | L | C-15 | ABI/数组测试 |
| C-17 ✅ | FMI 3 CS | P1 | M | C-15/C-16 | 事件/早退 |
| C-18 ✅ | FMI 3 ME | P2 | M | C-15/C-16 | 参考轨迹 |
| C-19 ✅ | FMI 3 SE 实现 | P3 | L | C-15 | 调度器(constant/countdown/triggered + priority + 输出时钟);Clocks.fmu 参考时间线通过 |
| C-20 ✅ | 多 FMU 耦合 MVP | P3 | L | C-10 ✅ | 参与者+连接+拓扑序步进(常量外推,无滞后);代数环拒绝;端到端:导出 Dahlquist+Gain 耦合与解析解一致;见 design/coupling.md |

---

## 5. Epic D · CLI 与诊断

| ID | 任务 | 优先级 | 规模 | 依赖 | 验收 |
| --- | --- | --- | --- | --- | --- |
| D-01 ✅ | `simulate` 命令 | P1 | M | C-10 ✅ | 可跑 MVP |
| D-02 ✅ | `info` 命令 | P1 | S | B-17 | 摘要/JSON |
| D-03 ✅ | `doctor` 命令 | P2 | S | A-02 | 环境检查 |
| D-04 ✅ | JSON schema 文档/测试 | P1 | M | B-18/D-01 | 兼容性测试 |
| D-05 ✅ | 错误信息改进 | P1 | M | B-17 | 含路径/规则/建议 |
| D-06 ✅ | `package` 命令 | P2 | M | B-05 | 可被 FMPy 打开 |
| D-07 ✅ | shell completion | P3 | S | D-01 ✅ | bash/zsh/pwsh |

---

## 6. Epic E · 导出

| ID | 任务 | 优先级 | 规模 | 依赖 | 验收 |
| --- | --- | --- | --- | --- | --- |
| E-01 ✅ | 模型 IR | P2 | L | B-06 | `ModelIr` + EX-001..017 自检 |
| E-02 ✅ | `modelDescription.xml` 生成 | P2 | L | E-01 | 通过自有 parse_and_validate(合成 der(x)、单位、数组) |
| E-03 ✅ | C 模型/入口代码生成 | P2 | XL | E-02 | clang 编译通过(FMI 2/3 CS/ME) |
| E-04 ✅ | 源码 FMU 布局/CMake | P2 | M | E-03 | 导出目录布局 + CMakeLists.txt |
| E-05 ✅ | FMI 3 `buildDescription.xml` | P2 | M | E-04 | 随导出生成 |
| E-06 ✅ | 纯 C native FMU | P2 | M | E-04 | Windows 实测 + Linux CI 首跑通过(clang) |
| E-07 ✅ | 生成 FMU 回读/对比 | P2 | M | E-04 | CS/ME 与解析解一致;数组 roundtrip |
| E-08 ✅ | 可复现打包 | P3 | M | B-05/E-04 | 两次导出 sha256 相同 |
| E-09 ✅ | 导出器数组方程 | P3 | L | E-03 ✅ | FMI 3 元素级数组方程(DerivativeElement/OutputElement + IrExpr::Element);EX-018/019 校验;StateSpace 对角例子端到端 (0.9/0.8/0.7)^n 一致;见 2026-11-18 记录 |

---

## 7. Epic F · WASM

| ID | 任务 | 优先级 | 规模 | 依赖 | 验收 |
| --- | --- | --- | --- | --- | --- |
| F-01 | ✅ POC-1 core → component | P2 | M | A-07 | wasmtime 调用（P0 已完成） |
| F-02 ✅ | WIT 绑定（common） | P2 | L | F-01 | `get-version`(tests/fmu-wasm) |
| F-03 | ✅ resource 实例生命周期 | P2 | L | F-02 | 宿主 drop（P0 探针已完成） |
| F-04 ✅ | 最小 CS component | P2 | XL | F-03 | Adder 完整 CS 生命周期 |
| F-05 ✅ | wasmtime 宿主 + 回调 | P2 | L | F-04 | jco/Node 日志回调通道 |
| F-06 ✅ | `jco` 浏览器 POC | P3 | L | F-04 | Chromium 自动化实测通过(Firefox 手工步骤);见 docs/reports/browser-poc.md |
| F-07 ✅ | WASM FMU 打包/manifest | P2 | M | F-04 | LS-WASM 布局,MoonFMI 校验 |
| F-08 ✅ | WASM 导出器 | P3 | XL | F-04/E-01 | `export_wasm_fmu` 生成 wit/guest/build.mjs;e2e 构建+Dahlquist 轨迹验证 |

> F-01 / F-03 是 P0 第四周的探针，结论见 [`../../tests/spikes/wasm-component/`](../../tests/spikes/wasm-component/README.md)。F-02 起进入 P7。

---

## 8. Epic G · 硬化

| ID | 任务 | 优先级 | 规模 | 依赖 | 验收 |
| --- | --- | --- | --- | --- | --- |
| G-01 ✅ | XML/ZIP fuzz 扩展 | P2 | M | B-20 | FMI 3 语料 + 截断变异;ZIP 400 次固定种子 |
| G-02 ✅ | fmi-cross-check 集成 | P2 | L | C-10 ✅ | 语料×接口矩阵 + FMI2/3 轨迹对照(crosscheck.md/json);FMPy 外检(fmpy-comparison.md) |
| G-03 ✅ | 性能基线/回归 | P2 | M | A-08 | perf-baseline.md + 250ms 硬门 |
| G-04 ✅ | 安全审查/沙箱方案 | P2 | L | C-04 ✅ | security-review.md(残余风险 R1..R7) |
| G-05 ✅ | 文档/示例/迁移 | P1 | M | 全程 | 新用户可跑通 |
| G-06 ✅ | 发布检查/SBOM | P2 | M | 全部 | release-checklist.md + SBOM |
| G-07 ✅ | `examples/` 可运行示例目录 + `moonfmi` 命令行速查 | P1 | M | G-05 | 5 个示例（校验/CS/ME/耦合/导出）+ README；质量闸门逐步执行，示例不会腐烂（2026-11-23） |

---

## 9. 推荐首批任务（按顺序）

1. A-01、A-02：没有骨架和 CI，后面无法稳定推进。
2. B-01、B-03、B-04：解析/容器是所有功能的基础。
3. A-05、A-06：尽早确认 native 边界。
4. B-07、B-08、B-17：先把模型描述和诊断做对。
5. C-01…C-08：打通最小实例。
6. C-10：MVP 主算法。
7. A-07 + F-01：WASM 只做 POC，不阻塞 MVP。

---

## 10. 明确不做（首版）

- FMI 1.0；
- FMI 3 SE 的完整调度器；
- 通用 Modelica 编译器；
- 通用 DAE/刚性求解器；
- 浏览器加载任意 native FMU；
- 自动修复非法 FMU；
- 云端服务/账号系统。

---

## 10.1 0.7.0 增量（2026-11-19，全部完成）

| ID | 任务 | 优先级 | 规模 | 验收 |
| --- | --- | --- | --- | --- |
| H-01 ✅ | `simulate --set` 类型化输入通道 | P1 | M | 四类型 Feedthrough 端到端 + 拒绝用例（exit 1） |
| H-02 ✅ | couple CLI：信号类型推断/一致性校验/环求解旗标 | P1 | M | 跨类型拒绝 + Integer 连接 + 自连求解端到端 |
| H-03 ✅ | LS-WASM manifest 校验（validate/info） | P1 | M | wasm-only 缺 manifest 报错；混合归档免诊断（Reference-FMUs 实况）；结构/标识符负例 |
| H-04 ✅ | 导出器 2 维数组 + 稠密矩阵展开 | P2 | L | 2×2 矩阵状态空间编译→加载→解析解一致 |
| H-05 ✅ | FMI 2 VendorAnnotations/Tool | P3 | S | 正反例解析 + 导出写入；字段覆盖 92/92 |
| H-06 ✅ | R7 临时目录熵后缀 | P2 | S | simulate/couple/doctor 三处；熵缺失退化路径 |
| H-07 ✅ | R2 `--sha256` 归档校验 | P2 | S | 错误哈希 exit 1；正确哈希通过 |
| H-08 ✅ | R5 导出→重解析差分 fuzz | P2 | M | 固定种子 240 次；**发现并修复 FMI 2 `derivative` 索引缺陷** |
| H-09 ✅ | `--sandbox` 子进程隔离 | P2 | M | moonbitlang/async@0.22.9（准入记录见 ecosystem.md §13.1）；子进程转发/超时看门狗 |
| H-10 ✅ | aarch64 CI + 平台映射修复 | P2 | M | ubuntu-24.04-arm job；FMI 2 arm64 → `aarch64-linux`；aarch64 ABI 基线 |
| H-11 ✅ | shim 日志投递锁 + 并发回调测试 | P2 | M | 4×25 并发全序到达（R-04 关闭） |
| H-12 ✅ | 可复现构建检查脚本 | P3 | S | scripts/repro-build.mbtx 双次清洁构建逐字节对比 |

> H-08 的差分 fuzz 抓到 FMI 2 合成 `der(x)` 的 `derivative` 属性写成
> VR 而非 1 基 ModelVariables 位置——首个"状态变量声明在最前"的模型
> 生成的 XML 无法通过校验；已修复并纳入回归。

---

## 10.2 0.8.1 增量（2026-11-22，需求清单缺口收尾，全部完成）

| ID | 任务 | 优先级 | 规模 | 验收 |
| --- | --- | --- | --- | --- |
| R-01 ✅ | ME time event 调度（nextEventTime 钳制，FMI 2/3 共用 master） | P1 | M | 白盒 mock 单次/周期/自适应事件；现有参照轨迹全部中性 |
| R-02 ✅ | FMI 3 补齐 6 种 setter + CLI `--set` 全数值类型 | P1 | M | Feedthrough 全类型往返（Float32/Int8/UInt8/Int16/UInt16/UInt32/Int64/UInt64） |
| R-03 ✅ | 数组 get 泛化（10 数值类 n_values）+ 数组记录器（FMI 2 连续 VR / FMI 3 nValues）+ CLI `name[i]` 列 | P1 | L | StateSpace y[1..3] 端到端 |
| R-04 ✅ | CS/ME 时钟调度（SE 轮次提炼为 `run_clock_rounds`；CS 通信点 / ME 事件模式插入；CS do_step 消费 nextEventTime） | P1 | L | mock 白盒全覆盖；SE 集成时间线不变 |
| R-05 ✅ | couple 跨 FMU 时钟连线（SignalType::Clock + ParticipantClocks） | P2 | M | mock 连线时序 + 缺 hooks 拒绝 |
| R-06 ✅ | MD-007/MD-052 发自身码 + 46 条规则正例矩阵 | P1 | M | 数据驱动矩阵测试；反例 46/46 |
| R-07 ✅ | Stair（fmi2/fmi3 CS）+ Roberts（fmi3 ME）集成测试 | P2 | S | 语料 13 个样品全部进入至少一个接口的集成测试 |
| R-08 ✅ | 版本对齐与版本政策（最小递增） | P2 | S | 根包测试锁 moon.mod 与 CLI 版本一致 |

**遗留（0.8.1 记录的两项，已于 0.8.2 关闭）**：

- ~~Roberts CS~~：0.8.2 修正归因——拒绝实例化源于二进制未编译
  `EVENT_UPDATE` 而非缺 intermediate-update 通道；loader 现按声明加回退
  实例化，CS 路径进入集成测试（R-09）；
- ~~自建带时钟的最小 C 测试 FMU~~：0.8.2 交付 `tests/clock-fmu/`
  （MoonfmiClocks，CS+ME 接口 + 输入/输出时钟 + 步中回调早退协商），
  CS/ME 时钟调度与 couple 时钟连线均有真 FMU 证据（R-09）。

---

## 10.3 0.8.2 增量（2026-11-23，遗留项收尾，全部完成）

| ID | 任务 | 优先级 | 规模 | 验收 |
| --- | --- | --- | --- | --- |
| R-09 ✅ | Roberts CS（event-mode 回退）+ intermediate-update 通道做实 + MoonfmiClocks 自建时钟 FMU（CS/ME/couple/早退协商端到端） | P1 | L | Roberts CS 集成测试 + ~2 万次步中回调计数；MoonfmiClocks 四类端到端测试全绿；clang 缺失时 SKIP |

---

## 10.4 0.9 增量（2026-11-27，1.0 里程碑的内容，全部完成）

| ID | 任务 | 优先级 | 规模 | 验收 |
| --- | --- | --- | --- | --- |
| R-10 ✅ | 工具链基线升到 MoonBit 1.0：锁定 `1.0.0-rc1+3c0520448`，CI 两个工作流都不再跟随 `latest` | P1 | M | ubuntu / windows / arm 三个 job 跑同一个锁定构建；`moon version --all` 显示 `moonc v1.0.0-rc1+3c0520448`；README 写明 1.0 要求 |
| R-11 ✅ | moonfig 升到 0.2.5（库接口相对 0.2.4 未变），配置层基线、台账与 SBOM 同步 | P1 | S | `moon check --target native --deny-warn` 通过；`.mbti` 无变化；`docs/roadmap/moonfig-gaps.md` 基准与 §5 版本追踪同步到 0.2.5 |
| R-12 ✅ | 版本号 0.8.2 → 0.9.0（`moon.mod` 与 CLI 常量同步），CHANGELOG 补 `[0.9.0]` | P1 | S | 根包版本锁测试通过；`moonfmi version` → 0.9.0；JSON 契约仍是 `/v1`（无破坏性变更）；主版本 > 0 的闸门说明写进 CHANGELOG 与 roadmap |
| R-13 ✅ | FMI 3 资源路径改成原生路径（带结尾分隔符），不再复用 FMI 2 的 `file://` URI | P1 | M | `fmi3/Resource.fmu` 的 CS 跑通（`resources/y.txt` 读出 97）；交叉检查表该行由 FAIL/skip 变 ok；新增单元测试 + 集成回归测试 |

---

## 10.5 0.9.1 增量（2026-11-30，需求清单复核后的缺口收尾）

| ID | 任务 | 优先级 | 规模 | 验收 |
| --- | --- | --- | --- | --- |
| R-14 ✅ | MD-049 正例从 FMI2 文档换成真 FMI3 文档（原条目恒真，MD-049 只在 FMI 3 路径产生） | P0 | S | 正例断言零诊断；矩阵条目改为 `md049` |
| R-15 ✅ | 18 条两版共用规则补 FMI 3 侧反例（此前只有 MD-007、MD-052 有） | P0 | M | 18 条规则在 FMI 3 路径都有负例并被测试守护 |
| R-16 ✅ | 补规则内部未触达分支的反例（MD-053 重复定义、MD-040/041/043 越界与重复、MD-017 自导数、MD-019 无 ME 警告分支、MD-012 的 causality+initial、MD-014 的 Int/UInt、MD-051 的 displayUnit 无 unit） | P1 | M | 每个分支至少一条负例 |
| R-17 ✅ | 补 XML/ZIP 安全边界缺口用例（`max_attributes`、`max_archive_bytes`、条目名 5 个分支、解压层 `is_unsafe_entry_name`） | P1 | M | 每个限额与分支都有白盒用例；新增 `src/fmi/extract_wbtest.mbt` |
| R-18 ✅ | 样品文件接入数据驱动矩阵：新增 10 个规则样品、重命名 1 个、修复 1 个失效的恶意样品，语料无孤儿 | P1 | M | `tests/integration/rule_samples_wbtest.mbt` 断言码/顺序/数量/级别，并校验文件名与实际规则一致 |
| R-19 ✅ | 文档侧补齐规则正反例对照：`docs/standards/model-description.md` §10 增加正例/反例两列，补录 MD-037/MD-038，修正 MD-036 的语义与级别 | P1 | M | 46 条规则在规则表里都能查到正反例样品；已知缺口进 §10.8 |
| R-20 ✅ | 四张设计决策表增加「证据」列，回链 `docs/reports/*` 与 `docs/contract/decisions.md` | P2 | M | 每行要么有已核实的链接，要么明确标注「无实验记录」 |
| R-21 ✅ | 黑盒集成测试在语料缺失时改为失败而不是静默 SKIP | P1 | S | 缺语料时报错并给出取样命令；`MOONFMI_TEST_SKIP_PLATFORM_BINARIES=1` 仍是显式豁免 |
| R-25 ✅ | 补 ME 标称值变化路径的测试（实现一直有，但 mock 恒返回 1.0，路径从未被触发） | P1 | M | 同模型两遍对比：标称值切换后 master 读到新值，且导数求值次数下降；变异测试确认非空转 |
| R-22 ✅ | **FMI 3 `dependencies` 索引有效性**：引用不存在的 `valueReference` 时无诊断 | P2 | M | 并入 MD-045（FMI 3 的 `dependencies` 只允许整变量，不允许元素索引，见规范 2.4）；新增反例 `semantic-invalid/fmi3-md045-unknown-dependency.xml` |
| R-23 ✅ | MD-013 文案硬编码 `initial='exact'`，`initial="approx"` 同样触发但消息不符 | P3 | S | 文案按 `effective_initial()` 取值，白盒测试断言 `initial='approx'` |
| R-24 ✅ | `dependenciesKind` 非法取值抛通用 `STRUCTURE` 错误而非规则码 | P3 | S | 解析层 `optional_dependency_kind_list` 带 `code="MD-049"`；白盒测试断言无 `STRUCTURE` |

---

## 10.6 0.9.1 增量（2026-11-30 第二轮：按复核结论逐条修复）

| ID | 任务 | 优先级 | 规模 | 验收 |
| --- | --- | --- | --- | --- |
| R-26 ✅ | `crosscheck.md` 正文与表格自相矛盾：正文是 intermediate-update 通道落地前的旧文本，却与同一张表里 `Roberts cs = ok` 冲突 | P1 | S | 改生成器而非改产物：跳过组合由运行结果生成，正文与表格不可能再互相矛盾 |
| R-27 ✅ | README 的「已知限制」称 ME 只有定步长 Euler/RK4、自适应不在范围内，与实现（`MeConfig.adaptive` 的 RKF45）和 `master-algorithm.md` §4.6 冲突 | P1 | S | 两份 README 改成准确表述：库层有自适应，`--solver` 仍只暴露 `euler`/`rk4` |
| R-28 ✅ | MD-019 在实现里有两种级别（非输入变量 error、无 `<ModelExchange>` 的 warning），规则表只记 `error` | P2 | S | §10 严重级别列改 `error / warning`，§10.8 补一条并给出三处发射位置 |
| R-29 ✅ | FMI 3 的 String / Binary 只到绑定层：`MeInstance` 没有这两个通道，主控不记录，CLI `--set` 拒绝 Binary，`simulate` 的结果里看不到非 Real 输出 | P1 | L | trait 加四个方法（默认不支持）、`SimulationResult` 加两条平行序列、两个主控记录、CSV 写引号/十六进制列、JSON 加两个可选字段 |
| R-30 ✅ | `moonfmi simulate --set` 不支持 FMI 3 Binary | P1 | M | 十六进制（每字节两位）写入；非法的串按其它畸形 `--set` 报 exit 1 |
| R-31 ✅ | 黑盒语料只驱动 13 个样品里的 3 个 | P2 | M | 新增 5 个黑盒用例：FMI 2 Feedthrough(CS)/Dahlquist(ME)、FMI 3 Feedthrough(CS)/StateSpace(CS)/Roberts(ME)；黑盒样品数 3 → 5 |

---

## 10.7 FMI 3 维度规则修正（2026-12-04）

| ID | 任务 | 优先级 | 规模 | 验收 |
| --- | --- | --- | --- | --- |
| R-32 ✅ | MD-031 误拒合法的常数维度：只认 `causality="structuralParameter"`，而规范允许被引用变量是常数（`variability="constant"`）或结构参数；因 `constant` 只允许 `output`/`local`，规范里常数维度这一支全被拒 | P1 | S | MD-031 判据改成「目标是 `UInt64` 且是常数或结构参数」；正例 `valid/fmi3-constant-dimension.xml` 零诊断 |
| R-33 ✅ | MD-031 没查引用目标的类型，规范要求必须是 `UInt64` | P2 | S | 反例 `semantic-invalid/fmi3-md031-dimension-wrong-type.xml` 报 MD-031 |
| R-34 ✅ | MD-030 只查「两个属性同时缺失」，没查规范要求的互斥（同时给 `start` 和 `valueReference`） | P2 | S | 反例 `semantic-invalid/fmi3-md030-dimension-both.xml` 报 MD-030 |
| R-35 ✅ | MD-032 只查溢出，没查规范要求的「初始维度大小必须为正整数」（直接来自 `start`，或间接来自被引用变量自己的 `start`） | P2 | S | 反例 `semantic-invalid/fmi3-md032-dimension-zero.xml` 报 MD-032 |

编码策略：**不新增规则码**。MD-030/031/032 各自拥有对应的那一面，扩它们让公开诊断码集合保持
46 条不变，不需要升 JSON 契约的 `/vN`。代价是这三条规则的触发条件变了——记在
[`../contract/decisions.md`](../contract/decisions.md)。

与参考实现的分叉：补上的 MD-030 互斥与 MD-032 正值两条，FMPy 0.3.32 都不查
（FMPy 根本没实现 FMI 3 §2.4.7 的维度约束），所以 MoonFMI 在这两点上比 FMPy 更严，
这是有意的——规范明写了这两条。

---

## 10.8 0.9.2 增量（2026-12-07：性能门禁修正）

| ID | 任务 | 优先级 | 规模 | 验收 |
| --- | --- | --- | --- | --- |
| R-36 ✅ | 1 MB 纯解析门禁在有负载的机器上必挂：release 预算 250 ms 对 78 ms 的基线只有约 100 ms 余量，2026-12-04 在**未改动**的代码上实测 266 / 381 / 992 / 294 ms 每次都挂 | P1 | S | release 预算抬到 1000 ms、debug 到 4000 ms（约 7 倍余量），空载与满载都稳定通过 |
| R-37 ✅ | 超预算用 `abort()` 报，打死整个测试可执行文件（Windows 退出码 `0xc0000409`），另外 95 条测试的结果一起丢，CI 日志里像崩溃而不像性能不达标 | P2 | S | 改成带消息的 `assert_true` 失败，消息里带实测时间与预算 |
| R-38 ✅ | `docs/reports/perf-baseline.md` 把 `parse-validate-10k` 的硬门写成 `perf_budget_ms`（实际是 `perf_validate_budget_ms`），复现命令 `-f bench` 又匹配不到任何测试 | P2 | S | 两处都改正；基线表刷新为 2026-12-07 的实测数字 |
| R-39 ✅ | 中位数比 2026-11-17 的基线高 32%（221 → 291 ms），超过 G-03 的 20% 告警线，且 12-07 把增量归因到"校验侧" | P1 | M | 2026-12-17 用旧提交 worktree 做同会话 A/B：HEAD 与 `4cb6987` 的 CPU 时间持平，rc1/rc2 也持平；**不是代码回归**。相位拆分实测解析 ≈ 440–475 ms、校验 ≈ 24–29 ms（旧归因引用的 78 ms 是 XML 事件流层，不是 schema 解析）。32% 来自测量时的机器状态（`% Processor Performance` 71%）与不可再下载的 0.1.20261117 工具链；证据与比较规则见 [`../reports/perf-baseline.md`](../reports/perf-baseline.md) |

---

## 10.9 0.9.3 增量（2026-12-18：规则收口，R-22…R-24）

| ID | 任务 | 优先级 | 规模 | 验收 |
| --- | --- | --- | --- | --- |
| R-22 ✅ | FMI 3 `dependencies` 引用不存在的 `valueReference` 无诊断 | P2 | M | 并入 MD-045；规范 2.4 明确 `dependencies` 只指整变量，元素索引不是合法条目；新增样品 `fmi3-md045-unknown-dependency.xml` |
| R-23 ✅ | MD-013 文案硬编码 `initial='exact'` | P3 | S | 按 `effective_initial()` 输出实际取值 |
| R-24 ✅ | `dependenciesKind` 非法取值报 `STRUCTURE` | P3 | S | 解析诊断带 `code="MD-049"`；码表语义收紧记在 [`../contract/decisions.md`](../contract/decisions.md) |
| R-40 ⬜ | FMI 3 `InitialUnknown` 的 `dependenciesKind` 只允许 `dependent`、`constant`，其它列表还允许 `fixed`/`tunable`/`discrete`，当前对所有列表一视同仁 | P3 | S | 按列表区分允许集合，非法组合报 MD-049 |

---

## 11. 相关文档

- 阶段：[`roadmap.md`](roadmap.md)
- 风险：[`risks.md`](risks.md)
- 设计：[`../design/README.md`](../design/README.md)
- 测试：[`../design/cli-and-testing.md`](../design/cli-and-testing.md)
