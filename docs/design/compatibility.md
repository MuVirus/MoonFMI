# 兼容性

MoonFMI 不承诺任意第三方 FMU 都能跑，只承诺不合规行为有明确诊断。兼容性因此分三层：遵守 FMI 2.0.4 / 3.0.2 的规范行为、对非标准行为给出可定位的拒绝或跳过、以及与其它实现对照时知道差异在哪里、由谁记录。

```mermaid
flowchart TB
  fmu["第三方 FMU"] --> v{"静态规则通过"}
  v -->|"否"| diag["诊断并拒绝"]
  v -->|"是"| cap{"所需接口可用"}
  cap -->|"否"| skip["记录跳过 不算失败"]
  cap -->|"是"| run["按后端运行"]
  run --> cmp["与参考实现对照"]
```

```mermaid
sequenceDiagram
  participant M as "MoonFMI"
  participant F as "参考实现"
  participant R as "报告"
  M->>M: 同模型 同输入 同步长运行
  F->>F: 同条件运行
  M->>R: 轨迹
  F->>R: 轨迹
  R->>R: 对齐时间点 按容差比较
```

## 原则

标准优先：能按规范解释的行为不另立规则，规范没要求的扩展不伪装成 FMI。非标准行为必须显式诊断，不静默降级；导入器默认拒绝未标注的扩展。无法支持的版本或接口在打开阶段就失败，而不是运行到一半才报错。

版本与平台支持范围以 [`../contract/versioning.md`](../contract/versioning.md) 为准；当前不支持 FMI 1.0。诊断码与规则编号以 [`../contract/diagnostics.md`](../contract/diagnostics.md) 为准。

## 非标准行为的处理

| 现象 | 处理 |
| --- | --- |
| ZIP 路径或结构异常 | 按规则拒绝，错误带条目名 |
| XML 非良构或超限 | 解析层拒绝，带行列 |
| 语义规则不满足 | 按 MD 规则报错或警告 |
| 缺少目标平台二进制 | 列出可用后端并失败 |
| 能力声明与实现不符 | 宿主按声明显式报能力缺失 |
| WASM 缺 manifest 或非 component | 拒绝并指出结构问题 |
| 自定义 ABI 冒充 FMI | 默认拒绝，除非明确标注扩展 |
| FMU 不提供所需接口 | 跳过该接口，不记为失败 |
| FMI 2 重复 `valueReference` | 规范允许，索引保留列表 |
| 无状态模型跑 ME | 跳过，状态形状不匹配 |

最后两行是「规范允许但容易误解」的例子：重复句柄不是错误，跳过也不是通过。交叉检查报告把 `ok`、`skip`、`fail` 分开统计，正是为了不让跳过被当成成功。

## FMPy 对照

CS 轨迹对照使用相同模型、输入与通信步长，数值在容差内视为一致。现有结果显示参考 FMU 与 MoonFMI 导出的 FMU 都能对齐，导出的 FMU 也通过 FMPy 的 XSD 校验；具体样本、差异与跳过项见 [`../reports/fmpy-comparison.md`](../reports/fmpy-comparison.md)。

FMPy 对照中的跳过不等于 MoonFMI 不支持该模型：有的是比较脚本无法把高维数组转成 Python 标量，属于对照工具的限制，应在报告里注明原因，而不是改写成通过。

## 交叉检查

语料冒烟覆盖 FMI 2 与 FMI 3 的 CS/ME，SE 按模型能力单独跑；`skip` 表示 FMU 不提供该接口或状态形状，不算失败。跨版本对照要求同一模型源在 FMI 2 与 FMI 3 下产生相同轨迹，非数值列不参与比较。

官方 fmi-cross-check 提交只覆盖导入侧，布局只支持 FMI 1.0/2.0，FMI 3 无法表示；上游仓库已归档，因此生成的树是「按最后规则的可提交件」，不是当前在线结果。导出侧提交需要 MoonFMI 自己导出的多平台 FMU，尚未生成。结果见 [`../reports/crosscheck.md`](../reports/crosscheck.md)，提交包由 `scripts/crosscheck.mbtx` 生成到 `docs/reports/fmi-cross-check-submission/`（生成物，不入库）。

## LS-WASM 差异

WASM 路径覆盖 CS、ME 与 SE 三个接口：SE 由宿主按时钟调度驱动，不依赖 guest 线程或抢占模型。WASM FMU 仍是 FMI 3 FMU，必须同时具备 component、manifest 与一致的模型描述；只有 wasm 没有 manifest 的包被拒绝。一个 FMU 可以同时含 native 与 wasm 二进制，导入器按配置选择，自动选择时优先 native。

LS-WASM 的 co-simulation、model-exchange、scheduled-execution 与 common/callbacks 接口已全部接通，但语料里只有第三方 CS 组件；ME 与 SE 只在仓库内自建 guest 上验证，因此跨实现互通仍是实验边界，不是静默差异。world、资源与回调和映射见 [`wasm-strategy.md`](wasm-strategy.md)，manifest 校验在 [`src/fmi/wasm_manifest.mbt`](../../src/fmi/wasm_manifest.mbt)。

## OMSimulator 与 OpenModelica

OMSimulator 与 OpenModelica 作为多 FMU 协同仿真与 ME 参考轨迹的外部工具，不进入运行时依赖，只在对照与 CI 中调用。它们的定位、能力矩阵与比较方法见 [`../research/other-tools.md`](../research/other-tools.md)；数值对照沿用与 FMPy 相同的对齐与容差规则。

当前仓库有专门的 FMPy 对照报告与 fmi-cross-check 语料结果，没有单独的 OMSimulator 数值报告；涉及 OMSimulator 的结论只引用语料冒烟与研究方法，不冒充逐样本对照。

## 容差与判定

比较先对齐时间点，再按变量的绝对与相对容差判数值，事件比较时间与次数，字符串与布尔精确比较；失败记录首个偏差的时间、变量与双方值。默认容差与模型特定容差的规则见 [`cli-and-testing.md`](cli-and-testing.md) 的交叉检查一节。

刚性或混沌系统不使用统一严格容差；模型特定的容差必须写进报告，否则结果不可复现。容差不是兼容性承诺，跨实现的等价性以报告中的样本与结论为准。

## 相关

[`architecture.md`](architecture.md) · [`wasm-strategy.md`](wasm-strategy.md) · [`../reports/crosscheck.md`](../reports/crosscheck.md) · [`../reports/fmpy-comparison.md`](../reports/fmpy-comparison.md) · [`../contract/versioning.md`](../contract/versioning.md)
