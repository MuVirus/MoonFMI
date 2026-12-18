# 配置层

配置层让“一套仿真实验规格”可以存盘、审阅与复现，而不必把一长串参数抄进命令行。它把多来源配置合并成 `simulate` 与 `couple` 的选项，命令行解析仍由 MoonFMI 自己负责。实现落在 [`../../src/cli/config.mbt`](../../src/cli/config.mbt)，测试见 [`../../src/cli/config_wbtest.mbt`](../../src/cli/config_wbtest.mbt)。

```mermaid
flowchart TB
  cli["命令行"] --> merge["字段级回填"]
  env["环境变量"] --> merge
  file["配置文件"] --> merge
  def["内置默认"] --> merge
  merge --> opts["simulate 与 couple 选项"]
  opts --> run["加载 FMU 并运行"]
```

## 问题

MoonFMI 原先只有命令行一种输入通道：

- 17 个长选项分散在 6 个手写解析点，取值域靠逐条字符串比较。
- 没有配置文件入口。
- 环境变量只用于 `doctor` 读取 `PATH` 和沙箱子进程标记，不参与业务配置。

后果是 CI 里的实验不可复现、不可审阅、不可共享。

`moonfig` 提供多来源合并、类型化提取、来源追踪与校验。引入它要回答两个问题：该不该进 MoonFMI，以及怎么进。依赖准入的告知项与评估记录见 [`../research/moonbit-ecosystem.md`](../research/moonbit-ecosystem.md) §13。

## 来源与优先级

优先级固定为命令行高于环境变量，环境变量高于配置文件，配置文件高于内置默认。命令行最显式，环境变量便于 CI 注入，配置文件是可审阅的规格。只加文件或只加环境变量都被否决，因为 CI 与人工两条路径都需要。

配置文件按命令分节，节名即命令名，键名用 snake_case；配置文件也接受 kebab-case，读入后归一。命令行旗标是 kebab-case，内部统一成 snake_case，靠一次机械替换完成，不维护映射表。

环境变量使用 `MOONFMI_` 前缀与双下划线分层。`moonfig` 自 0.2.4 起默认只按点分层，必须显式开启双下划线分隔，否则得到平键，配置会静默不生效。

数组型选项无法用环境变量表达：一个变量一个值，且两个变量映射到同一键会报解析错误；这类选项只能来自配置文件或命令行。

## 字段级回填

现有选项结构体已经用 `Option` 表达“未指定”，因此合并可以就地完成：

1. 先解析命令行。
2. 再读文件与环境变量，得到全字段可空的配置结构。
3. 命令行是 `Some` 的字段保留，否则取配置值。
4. 都没有才使用内置默认。

内置默认推迟到消费点才解析，所以 `interface`、`solver`、`backend` 改成可空字符串，否则无法区分“命令行显式给了 cs”与“没给”。

```mermaid
sequenceDiagram
  participant CLI as 命令行
  participant Cfg as config.mbt
  participant MF as moonfig
  CLI->>Cfg: 解析 --config 与旗标
  Cfg->>MF: 读配置文件与环境变量
  MF-->>Cfg: 全字段可空的值
  Cfg->>Cfg: 只填 None 不覆盖已有值
  Cfg-->>CLI: 合并后的选项
```

配置侧读取必须使用可空取值函数，缺失或 null 都给 `None`，不能用带默认值的读取函数；否则配置文件里写错的取值会被默认值掩盖。

回填保持单向，只补 `None`，不覆盖命令行已有的值。`timeout` 的“秒到绝对截止时间”转换必须移到回填之后，保持现有语义。`sha256` 仍走现有校验，`set` 与 `connect` 沿用现有拆分函数。

## 校验与错误

取值域集合是唯一事实来源，定义在 MoonFMI 侧。命令行的取值域检查保持现状，消息与退出码不变；配置侧用同一组常量校验，错误消息带来源，即文件路径或环境变量名。

未知键默认只警告不失败，因为配置文件里放注释性字段不应导致运行失败，且只检查 `simulate` 与 `couple` 两段。

配置文件不存在映射为一般错误，格式无法识别、语法错误、类型不符与取值越界统一映射为用法错误。理由是与“参数非法”同族，都发生在加载 FMU 之前；新增退出码会破坏退出码矩阵的稳定性。

`moonfig` 自带消息是英文且不带文件名，需要包一层重写消息并标注来源。完整退出码与 JSON 字段见 [`../contract/cli.md`](../contract/cli.md)。

## 平台边界

`moonfig` 只进 `src/cli`，该包声明为 native。`src/fmi` 不引入 `moonfig`，因为它被 WASM 后端共用。

需要澄清的是，`moonbitlang/x/fs` 与标准库的环境模块都有多目标实现，所以“`moonfig` 只能在 native 跑”并不成立；真正的约束来自 MoonFMI 自己的包分层。

## 命令行解析为什么暂不迁移

`moonfig` 早期版本无法同时表达 MoonFMI 的取值风格与负数起始时间，0.2.4 解除限制后迁移路径打开。第一阶段仍保留自有解析器，理由已不是表达能力，而是行为兼容性：现有错误消息与退出码是对外契约，`moonfig` 的错误以查询而非文本字段表达来源，MoonFMI 在配置层重写消息并映射退出码。

若迁移到 `moonfig` 的命令行源，需注意：

- argv 首项是子命令而非程序名。
- 位置参数只数非选项参数。
- 可重复选项用数组登记。
- 布尔开关用长旗标登记。
- 负数按形状判断，不是完整数值解析。
- 错误消息继续走现有包装层。

迁移收益是命令行也纳入来源追踪，三层合并变一层；这是可选项，不是第一阶段前提。

## 决策与风险

配置格式取 JSON、INI、dotenv 三种，因为都在 `moonfig` 核心内，零新增传递依赖，由格式探测按后缀与内容判定；TOML 与 YAML 需要独立适配器，不进核心路径。

环境变量层开放，前缀已有先例，业务键限定在 `simulate` 与 `couple`。配置文件路径只支持显式指定，自动发现与用户级路径留到后续。来源追踪第一版不做，因为写进 `--json` 会动 schema 契约；以后需要时作为独立子命令，不改现有命令输出。

主要风险是 `moonfig` 仍在快速迭代、环境变量默认语义随版本变化、单消费者缺少上游验证、取值域两处校验可能漂移、可空枚举触及消费点、`timeout` 转换位置。缓解方式是锁定版本、只使用稳定的核心面、把取值域定义为单一常量、集中修改消费点并加等价性测试。

能力缺口与临时替代记录在 [`../roadmap/moonfig-gaps.md`](../roadmap/moonfig-gaps.md)。

## 相关

[`cli-and-testing.md`](cli-and-testing.md) · [`architecture.md`](architecture.md) · [`../contract/cli.md`](../contract/cli.md) · [`../research/moonbit-ecosystem.md`](../research/moonbit-ecosystem.md) · [`../roadmap/moonfig-gaps.md`](../roadmap/moonfig-gaps.md)
