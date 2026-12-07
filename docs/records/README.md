# 实施记录

本目录保存按日期归档的工作日志，记录每天实际做了什么、如何验证。

与相邻目录的分工：

- [`../roadmap/`](../roadmap/README.md)：接下来要做什么，阶段、任务、验收标准；
- [`../design/`](../design/README.md)：为什么这样设计，架构、接口、取舍；
- `records/`：已经做了什么，命令、结果、遗留问题。

记录是历史快照，不随设计变更回改。

---

## 1. 记录列表

| 日期 | 内容 |
| --- | --- |
| [`2026-12-07`](2026-12-07.md) | 发布 `0.9.2`（FMI 3 维度规则修正）；1 MB 解析门禁去掉负载敏感（预算抬到约 7 倍余量、超预算改成带消息的断言失败而不是打死测试进程）；刷新性能基线并查清中位数比 11-17 高 32% 的成因是常数因子而非超线性 |
| [`2026-12-04`](2026-12-04.md) | FMI 3 维度规则修正：MD-031 误拒合法的常数维度（规范允许 `variability="constant"` 的变量作维度源，旧实现只认 `structuralParameter`），并补上规范要求但此前漏查的三条（引用目标须为 `UInt64`、`start` 与 `valueReference` 互斥、初始维度须为正整数）；规则码集合不变，五个新样品同时进 XSD 交叉验证 |
| [`2026-11-30`](2026-11-30.md) | 需求清单逐条复核：核心功能 6/6 符合；查出 MD-049 正例空断言、18 条共用规则缺 FMI 3 反例、`deep-nesting.xml` 从未真正生效、FMI 3 缺 `dependencies` 索引校验四个真问题，并补齐规则正反例、XML/ZIP 安全边界、样品矩阵与文档对照表；同日按维护者决定以 `0.9.1` 发布到 mooncakes（FMI 3 String/Binary 通道打通到 CLI、交叉检查 CSV 解析器修 RFC 4180、SBOM 与版本锁同步） |
| [`2026-11-28`](2026-11-28.md) | 删除 P0 两份文档（`roadmap/p0-plan.md`、`roadmap/p0-report.md`）并改掉全部活引用；查明“删掉的文件反复被恢复”的根因，写入“删除即定稿”约定 |
| [`2026-11-27`](2026-11-27.md) | 1.0 里程碑的内容以 `0.9.0` 发布（mooncakes 在 MoonBit 1.0 正式版之前不收主版本 > 0）：工具链锁定 MoonBit 1.0 发布候选版 `1.0.0-rc1+3c0520448`、moonfig 升到 0.2.5、FMI 3 资源路径修正、CHANGELOG 与 SBOM 同步 |
| [`2026-11-24`](2026-11-24.md) | 规范后端改为 native：LSP 在 native-only 包里恢复补全，native-only 补上 `.mbti`（接口变更纳入 CI 检查） |
| [`2026-11-23`](2026-11-23.md) | 0.8.2 遗留项收尾：Roberts CS 归因修正与 event-mode 回退、intermediate-update 通道、自建时钟 FMU MoonfmiClocks（CS/ME/couple/早退协商端到端）；同日新增 `examples/` 可运行示例 |
| [`2026-11-22`](2026-11-22.md) | 0.8.1 需求缺口收尾：ME time event、FMI 3 setter/数组、CS/ME 时钟调度与 couple 时钟连线、MD-007/052 + 规则矩阵、Stair/Roberts 语料、版本政策对齐 |
| [`2026-11-20`](2026-11-20.md) | moonfig 接入：CLI 配置层（`--config`、JSON/INI/dotenv、`MOONFMI_` 环境变量）、依赖准入、能力缺口台账 |
| [`2026-11-19`](2026-11-19.md) | 0.7.0 全量开发：sandbox/--set/couple 收口、LS-WASM 校验、矩阵导出、安全硬化、ARM CI |
| [`2026-11-18`](2026-11-18.md) | 按优先级完善:C-11 CS 回滚、C-08 Integer/Boolean 绑定(修 ABI 参数序缺陷)、C-20 多 FMU 耦合 MVP、E-09 数组方程、MD-038 + 字段覆盖 100%、CLI 可复现性实测 |
| [`2026-11-15`](2026-11-15.md) | P2 收尾(Dahlquist 对照、多实例)、P3 FMI 2 ME、P4 FMI 3 CS/ME、P5 CLI/诊断/打包 |
| [`2026-11-17-b`](2026-11-17-b.md) | FMI 3 SE 实现、F-08 WASM 导出器、F-06 浏览器实测、cross-check 跨版本对照、FMPy 实测、Linux CI 首跑(R-24 关闭) |
| [`2026-11-17`](2026-11-17.md) | P6 源码 FMU 导出、P7 WASM CS 组件与打包、C-09 FMI 2 状态序列化、P8 首轮硬化(bench/fuzz/crosscheck/安全审查/发布清单) |
| [`2026-11-02`](2026-11-02.md) | C 中间层编入构建、FMU 日志回调、ABI 基线、C 参考宿主、BouncingBall 端到端；同日完成 WASM G1–G3 探针 |
| [`2026-10-31`](2026-10-31.md) | XML 安全读取、ZIP 安全打开、真实 FMU 集成测试、动态库加载与诊断 |
| [`2026-10-30`](2026-10-30.md) | 9 包骨架、依赖方向检查、Windows/Linux 自动检查、8 个真实 FMU 测试样品、可选 XSD 对照 |

---

## 2. 命名约定

```text
YYYY-MM-DD.md
```

文件名只写日期，不加阶段、周次或其他后缀。同一天的内容合并在一份日志里。

---

## 3. 相关文档

- 路线图：[`../roadmap/README.md`](../roadmap/README.md)
- 设计索引：[`../design/README.md`](../design/README.md)
- 文档入口：[`../AGENTS.md`](../AGENTS.md)
