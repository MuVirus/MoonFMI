# 性能

MoonFMI 约束的是「不出现超线性行为」，不追求某个绝对毫秒数。性能模型按生命周期拆成相位，每个相位有自己的热点与预算；预算只抓数量级退化，绝对值留在可复现的报告里。

```mermaid
flowchart LR
  open["打开 FMU"] --> parse["ZIP 解压与 XML 解析"]
  parse --> validate["语义校验"]
  validate --> inst["实例化"]
  inst --> step["步进或导数调用"]
  step --> rec["结果记录与输出"]
```

```mermaid
flowchart TB
  m["测得中位数"] --> c{"超过基线阈值"}
  c -->|"否"| ok["通过"]
  c -->|"是"| ab["同会话旧提交 A/B"]
  ab --> d{"同向且同幅"}
  d -->|"是"| reg["判定回归"]
  d -->|"否"| noise["环境噪声"]
```

## 性能模型

打开阶段由 ZIP 解压、XML 解析、语义校验三段组成；实例化阶段加载后端并建立实例；运行阶段是 CS 的每步调用或 ME 的导数调用；最后是结果记录与写出。主算法只驱动 `fmi` 的 `Instance`，因此同一份相位模型对 native 与 wasm 都成立。

解析是打开阶段的主要成本，校验是增量；这个结论来自相位拆分，具体数字与复现命令见 [`../reports/perf-baseline.md`](../reports/perf-baseline.md)。不要把解析时间与校验时间混为一个「打开慢」的结论。

| 相位 | 观测指标 | 实现入口 |
| --- | --- | --- |
| 打开 | 解压、解析、校验 | [`src/xml/xml.mbt`](../../src/xml/xml.mbt) 与 [`src/schema/validate.mbt`](../../src/schema/validate.mbt) |
| 实例化 | 后端加载与建实例 | [`src/fmi/instance.mbt`](../../src/fmi/instance.mbt) |
| CS | 每步开销 | [`src/sim/cs.mbt`](../../src/sim/cs.mbt) |
| ME | 导数调用与事件 | [`src/sim/me.mbt`](../../src/sim/me.mbt) |
| 记录 | 结果写出 | [`src/sim/sim.mbt`](../../src/sim/sim.mbt) |
| WASM | 启动与跨边界 | [`src/backend/wasm/wasm.mbt`](../../src/backend/wasm/wasm.mbt) |

这张表定义观测口径：每个相位只报自己的时间，不把嵌套调用重复计入。报告里的 benchmark 名与相位对应，跨报告比较时必须同名同口径。

## 预算门

有两个硬门，各管一件事，不能混：

- 校验预算管大模型描述的「解析加校验」，抓超线性行为；
- 解析预算管纯解析路径，同样只抓超线性行为，阈值留了余量。

两个门的阈值常量与 release/debug 差异分别在 [`tests/integration/perf_budget_release.mbt`](../../tests/integration/perf_budget_release.mbt) 与 [`tests/integration/perf_validate_release_wbtest.mbt`](../../tests/integration/perf_validate_release_wbtest.mbt)；资源上限仍以 [`../contract/limits.md`](../contract/limits.md) 为准。阈值是回归报警线，不是绝对指标；绝对性能只在报告里比较。

## 测量方法

固定语料、固定迭代次数、先预热，输出中位数与 P95。不在共享 CI runner 上做绝对性能断言，只做趋势。每次测量记录机器、工具链版本、样本与命令，否则数字不可比。

benchmark 分布在 [`tests/integration/bench_wbtest.mbt`](../../tests/integration/bench_wbtest.mbt)，预算门在 [`tests/integration/perf_budget_release.mbt`](../../tests/integration/perf_budget_release.mbt) 与 [`tests/integration/perf_validate_release_wbtest.mbt`](../../tests/integration/perf_validate_release_wbtest.mbt)。debug 与 release 使用不同阈值，避免调试构建误报。

## 跨日期比较

发现中位数超过基线阈值时，先在同一会话里用旧提交的 worktree 做 A/B，交替测 CPU 时间或至少取多次最小值，并记录当时的处理器性能计数。只有 A/B 同向且幅度一致，才算回归；降频时测出的绝对值不写进基线表。

这条规则来自一次真实的误判：同一份代码在不同机器负载下能差出很大的倍数，直接跨日期比较会把环境噪声当成代码回归。完整过程见 [`../reports/perf-baseline.md`](../reports/perf-baseline.md) 与 [`../roadmap/risks.md`](../roadmap/risks.md) 的 R-05。

## 热点位置

XML 读取在 [`src/xml/xml.mbt`](../../src/xml/xml.mbt)，FMI 2 与 FMI 3 的类型化解析分别在 [`src/schema/fmi2_parser.mbt`](../../src/schema/fmi2_parser.mbt) 与 [`src/schema/fmi3_parser.mbt`](../../src/schema/fmi3_parser.mbt)，语义校验在 [`src/schema/validate.mbt`](../../src/schema/validate.mbt)。CS 步进在 [`src/sim/cs.mbt`](../../src/sim/cs.mbt)，ME 导数与事件在 [`src/sim/me.mbt`](../../src/sim/me.mbt)。

优化顺序是先消除超线性，再处理分配与字符串复制，最后才是边界拷贝。没有测量支撑的微优化不进主线；WASM 的启动与跨边界开销单独记录，不与 native 的步进时间混在一起。

## 回归判据

回归判据是同一机器上中位数相对基线劣化超过约定比例，比例见 [`../reports/perf-baseline.md`](../reports/perf-baseline.md)。判为回归前必须完成跨日期比较流程；判为噪声时不改基线，也不掩盖下一次测量。

预算门与回归判据是两层：预算门防数量级爆炸，回归判据防缓慢漂移。前者在 CI 里跑固定语料，后者靠定期复测与报告更新。

## 与安全的关系

资源上限同时是安全防线与性能边界；XML 与 ZIP 的限额、日志截断、子进程超时都以 [`../contract/limits.md`](../contract/limits.md) 为准。性能优化不得放宽这些上限来换取吞吐。

## 相关

[`security.md`](security.md) · [`cli-and-testing.md`](cli-and-testing.md) · [`architecture.md`](architecture.md) · [`../reports/perf-baseline.md`](../reports/perf-baseline.md) · [`../contract/limits.md`](../contract/limits.md)
