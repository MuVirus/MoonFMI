# 主算法

主算法把导入器暴露的 FMI 操作组织成一次可复现的仿真：初始化、通信点推进、事件、回滚与记录。它是调度器加数据流，不是求解器本身；ME 的积分能力有限，复杂模型应接外部求解器。主算法只依赖 `Instance` 抽象，不直接调用动态库。实现见 [`../../src/sim/cs.mbt`](../../src/sim/cs.mbt)、[`../../src/sim/me.mbt`](../../src/sim/me.mbt)、[`../../src/sim/se.mbt`](../../src/sim/se.mbt)。

```mermaid
flowchart TB
  cfg["SimulationConfig"] --> cs["CS 通信点循环"]
  cfg --> me["ME 连续积分"]
  cfg --> se["SE 时钟调度"]
  cs --> clocks["run_clock_rounds"]
  me --> clocks
  se --> clocks
  cs --> rb["Discard 回滚重试"]
  me --> ev["事件定位与离散状态"]
  se --> act["按 priority 激活分区"]
```

## 时间网格与约束

- `stop_time > start_time`，通信步长大于零，`max_event_iterations` 默认 100，`max_steps` 防止无限循环；时间用 `Double`，比较带容差。
- CS 的主网格是通信点。FMU 允许可变通信步长时，可在事件或早退后改变步长；不允许时必须固定。
- 固定步长优先取配置，其次取 `DefaultExperiment`，都没有则报错要求用户指定。
- 通信步长不能大到跨越已知事件而不检查，具体边界由 FMU 与模型决定。
- 最后一步截断到 `stop_time`。ME 的网格由积分器决定，通信点只用于记录与外部输入更新。

## CS 生命周期

```mermaid
stateDiagram-v2
  state "初始化" as Init
  state "通信点步进" as Step
  state "事件处理" as Event
  state "回滚重试" as Rollback
  state "收尾" as Done
  [*] --> Init
  Init --> Step
  Step --> Event: 需要事件
  Event --> Step
  Step --> Rollback: Discard
  Rollback --> Step: 步长减半
  Step --> Done: 终止或到达停止时间
  Done --> [*]
```

初始化依次执行 `setupExperiment`、`enterInitializationMode`、写初始输入与参数、`exitInitializationMode`、读初始输出。

- `stopTimeDefined` 与 `toleranceDefined` 必须与配置一致。
- 初始输入必须在退出初始化前写入，否则 FMU 可能使用 `start` 值。
- 初始化失败不能被当成“从零开始”继续。

单步依次写输入、`doStep`、按状态处理 Discard 或终止、必要时进入事件、读输出、记录。

- FMI 2 CS 没有主算法可见的事件模式，事件由 FMU 内部处理。
- 主算法只检查 `fmi2Terminated`、`fmi2DoStepStatus`、`fmi2LastSuccessfulTime` 与日志。
- `StepResult.event_handling_needed` 在 FMI 2 后端恒为假，不能用它判断 FMI 2 的事件。
- FMI 3 CS 由 `eventHandlingNeeded` 触发，循环执行进入事件模式、`updateDiscreteStates`、再进入步进模式。
- 事件循环中要重读输出；连续状态或标称值变化时更新主算法保存的值；遵守 `nextEventTime`；处理终止。

FMI 3 允许早退。`lastSuccessfulTime` 是 FMU 确认已推进到的时间，主算法据此设置时间，而不是盲目接受 `t + h`。若中间更新回调要求设置或读取变量，必须遵守回调中的允许标志；剩余步长在下一轮重新计算。

Discard 表示该步被丢弃，FMU 状态可能处于不确定位置。

- 支持状态捕获时，每个通信点先建立回滚点，Discard 后回滚并把整步减半重试，成功后提交。
- 重试上限 5 次，减半到 `1e-12` 以下报错终止。
- 不支持捕获时，FMI 3 从 `lastSuccessfulTime` 继续，FMI 2 终止并给出明确诊断。
- `CsInstance.try_step` 返回 FMU 实际到达的时刻，`Discarded` 携带确认进度。
- FMI 3 在回滚点武装期间以 `noSetFMUStatePriorToCurrentPoint = false` 调用 `doStep`。

## ME 主循环

ME 要求主算法提供数值积分、事件检测与状态管理。MoonFMI 提供显式 Euler（仅冒烟/教学）、固定步长 RK4、RKF45 自适应步长；稠密输出与外部 CVODE/IDA 适配仍属后续。不要宣称 MoonFMI 是通用 ME 求解器。

- 用 Fehlberg 4(5) 嵌入对推进五阶解，并以两解之差估计局部误差。
- 步被接受的条件是每个分量的误差不超过容差乘标称值与解绝对值之和。
- 接受后步长按 1.5 到 2 之间的因子放大，受 `max_step` 限制；拒绝后减半，初始步长下限为 `step_size * 1e-6`。
- 自适应步不得跨越事件；符号变化时用二分法定位事件点。
- 连续事件不推进时间超过 `max_step_event_count` 即报错。
- 记录发生在每一接受步的实际时刻，因此时间序列是不规则网格。
- 每步检查导数与状态有限性，NaN 或 Inf 直接报错。

初始化后读取连续状态与标称值，先处理初始事件。连续步反复执行设置时间与状态、求导数、积分、`completedIntegratorStep`，需要时进入事件模式。

事件检测在步长两端读事件指示器。符号变化时定位根、积分到事件点、迭代离散状态；连续状态被 reinit 时读取新状态，标称值变化时更新。边界情况包括指示器恰为零、多事件同时发生、抖动、事件时间与停止时间重合，以及 FMI 3 声明 `nextEventTime` 时优先使用。

## SE 主循环

Scheduled Execution 按输入时钟把模型划分为分区。

- 加载时收集时钟的 `intervalVariability`、`intervalDecimal`、`shiftDecimal`、`priority`，输出时钟只观察不驱动。
- `constant` 时钟在起始加偏移后按周期激活。
- `countdown` 与动态时钟每轮轮询，`Changed` 时重新定时，`NotYetKnown` 时跳过。
- 到点调用 `fmi3ActivateModelPartition`，同一时刻到期的分区按 `priority` 升序执行。
- `triggered` 输入时钟由宿主策略决定，默认是每步全触发。

约束：无实时性保证，`priority` 只决定同刻顺序；输入时钟必须声明 `priority`，输出时钟不得声明；`fmi3SetClock` 支持显式激活但 CLI 暂不暴露脚本化触发。记录器只覆盖 Float64 标量与数组，Int32 等类型不在其中，所以部分 SE 模型的 JSON `outputs` 为空，这是已知限制。

## 时钟轮次复用

激活轮次提炼为 `run_clock_rounds`，实现见 [`../../src/sim/clocks.mbt`](../../src/sim/clocks.mbt)。

- CS 在每个通信点前跑轮次并观察输出时钟。
- ME 在初始事件与每次事件结算后、仍在事件模式内跑轮次，`constant` 时钟按事件点追及语义补跑。
- CS 的 `doStep` 同时消费 `nextEventTime`，不跨越 FMU 声明的时间事件。

## 输入与输出

- 输入源只对 `causality="input"` 的变量写值，类型必须匹配，整数做范围检查；输入时间越界时明确报错或按配置保持边界值。
- CS 输入在通信点设置，当前实现为零阶保持。
- 默认记录所有 `causality="output"` 变量，可配置记录内部变量，按类型批量读取。
- 字符串按 RFC 4180 加引号，二进制用每字节两位小写十六进制，与 `--set` 写法一致。
- 数值、字符串、二进制分三条平行序列，避免类型丢失；记录器与仿真解耦，支持内存、CSV 与回调。

## 失败模式

- Warning 默认记录并继续，可由 `fail_on_warning` 升级为失败。
- Discard 按回滚策略重试，失败则终止。
- Error 终止并保留部分结果，Fatal 立即终止并释放实例；事件迭代或步数超限、输入类型不匹配、输出读取失败也都终止。
- 错误对象带时间、步长、FMU 状态码、最后成功时间、事件迭代次数与日志尾部。

码表见 [`../contract/diagnostics.md`](../contract/diagnostics.md)。

## 确定性与性能

相同 FMU、配置、输入与平台应得到相同结果，浮点运算顺序固定，不依赖哈希表遍历顺序。结果文件记录 FMU 校验和、平台、FMI 版本、MoonFMI 版本与配置。

性能上批量读写减少跨 ABI 调用，输出缓冲预分配；结果记录可选缓冲，避免每步同步写盘；ME 的导数调用是热点，缓存变量引用；主循环内不做日志字符串拼接；大模型用索引数组而不是每步查 `Map`。

## 相关

[`architecture.md`](architecture.md) · [`importer.md`](importer.md) · [`coupling.md`](coupling.md) · [`ffi-and-abi.md`](ffi-and-abi.md) · [`../contract/cli.md`](../contract/cli.md) · [`../contract/diagnostics.md`](../contract/diagnostics.md)
