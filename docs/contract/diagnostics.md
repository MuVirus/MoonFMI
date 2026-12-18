# 诊断码契约

诊断有四种码：`MD-xxx`（语义规则）、`STRUCTURE`（结构/类型不符）、`XML`（词法或安全限制）、`FMU-LAYOUT`（容器布局）。每条诊断带严重级别 `error` 或 `warning`；有 `error` 时 `valid` 为假。

## 编号分段

| 段 | 主题 |
| --- | --- |
| `MD-001`–`MD-007` | 根元素与接口 |
| `MD-010`–`MD-020` | 变量属性与组合 |
| `MD-030`–`MD-037` | 数组、时钟、FMI 3 类型 |
| `MD-040`–`MD-049` | 模型结构与引用一致性 |
| `MD-050`–`MD-054` | 单位与类型引用 |
| `MD-060`–`MD-063` | 安全（标识符、路径、深度） |

每条规则的触发条件、正反例和权威文案在 [`../standards/model-description.md`](../standards/model-description.md) §10；这里只承诺码的存在与稳定。

## 稳定性

- 码一经发布不删除、不复用。规则不再适用时标注「保留不再产生」，码本身留给历史数据。
- 码的语义可以收紧（少报 → 报得更准），不能悄悄改变含义；语义变化要在 [`decisions.md`](decisions.md) 记一条。
- 文案可以改；脚本应判断 `code`，不要匹配 `message`。
- `STRUCTURE`、`XML`、`FMU-LAYOUT` 是兜底分类，不细分；需要区分的规则必须有自己的 `MD` 码。

## 输出形状

`validate --json` 的诊断数组见 [`cli.md`](cli.md)：`code`、`severity`、`message`、`path`、`line`、`column`、`hint`。`path` 使用 XPath 形式的元素路径，行列为 1 起算，未知为 `null`。

## 豁免

`--allow-warnings=MD-050,...` 只降级 warning，不豁免 error；列出不存在的码按用法错误退出。CI 的规则矩阵断言每个样品的码、顺序、数量和级别，见 [`../../tests/integration/rule_samples_wbtest.mbt`](../../tests/integration/rule_samples_wbtest.mbt)。
