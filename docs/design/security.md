# 安全

MoonFMI 处理三类不可信输入：FMU 文件、FMU 内的动态库、导出器的模型 IR。它不承诺任意 FMU 都能安全执行；约束是解析层不执行代码、每条防线有明确位置、残余风险被声明而不是被隐藏。

```mermaid
flowchart LR
  fmu["不可信 FMU"] --> zip["ZIP 容器"]
  fmu --> xml["XML 说明"]
  fmu --> bin["原生二进制"]
  ir["不可信模型 IR"] --> gen["导出代码生成"]
  zip --> val["validate 与 info 解析层"]
  xml --> val
  gen --> exp["export 生成"]
  bin --> sim["simulate 加载执行"]
```

```mermaid
flowchart TB
  in["输入"] --> zip["ZIP 路径与膨胀校验"]
  zip --> extract["解压前第二道名字校验"]
  extract --> xml["XML 结构与限额"]
  xml --> schema["语义规则"]
  schema --> load["加载隔离与看门狗"]
  load --> run["受控执行"]
```

## 威胁模型

第一类是 ZIP 容器加 XML 说明加本地二进制组成的 FMU；第二类是 FMU 内 `binaries/<platform>/` 下的动态库，它在宿主进程内执行；第三类是导出器收到的模型 IR，会被变成 C 代码与 XML。

信任边界在解析层与执行层之间：`validate` 与 `info` 只做静态检查，不加载动态库；`simulate`、`couple`、`export` 才进入加载与代码生成。WASM 后端是唯一不落地执行宿主任意代码的路径，但仍在实验阶段。

| 输入面 | 主要防线 | 证据位置 |
| --- | --- | --- |
| ZIP 条目名 | 穿越、绝对路径、盘符、控制字符、超长名 | [`src/zip/zip_wbtest.mbt`](../../src/zip/zip_wbtest.mbt) |
| ZIP 体积 | 归档、条目、总数、压缩比预算 | [`src/zip/zip_wbtest.mbt`](../../src/zip/zip_wbtest.mbt) |
| ZIP 结构 | 截断、校验和、重复条目 | [`src/zip/zip_wbtest.mbt`](../../src/zip/zip_wbtest.mbt) |
| 解压落盘 | 独立第二次名字校验 | [`src/fmi/extract.mbt`](../../src/fmi/extract.mbt) |
| XML 实体 | 解析前拒绝 DOCTYPE | [`src/xml/xml_wbtest.mbt`](../../src/xml/xml_wbtest.mbt) |
| XML 资源 | 深度、大小、属性数量与长度 | [`src/xml/xml_wbtest.mbt`](../../src/xml/xml_wbtest.mbt) |
| XML 编码 | 严格 UTF-8 与行列定位 | [`src/xml/xml_wbtest.mbt`](../../src/xml/xml_wbtest.mbt) |
| 动态库 | 绝对路径、符号定位、失败隔离 | [`tests/integration/fmu_wbtest.mbt`](../../tests/integration/fmu_wbtest.mbt) |
| 导出代码 | IR 自检与 C 标识符清洗 | [`src/export/ir.mbt`](../../src/export/ir.mbt) |
| WASM | 沙箱与宿主回调 | [`tests/fmu-wasm/host/adder.test.mjs`](../../tests/fmu-wasm/host/adder.test.mjs) |

这张表只列防线位置，不复制具体上限；上限与诊断码分别以 [`../contract/limits.md`](../contract/limits.md) 和 [`../contract/diagnostics.md`](../contract/diagnostics.md) 为准。

## 解析防线

ZIP 层校验条目名与结构：拒绝路径穿越、绝对路径、反斜杠、盘符、控制字符、超长名与空名；限制归档大小、条目数、单条目大小、总膨胀预算与压缩比；截断与校验和不匹配按条目名报错；重复条目大小写不敏感拒绝。实现见 [`src/zip/zip.mbt`](../../src/zip/zip.mbt)，用例在 [`src/zip/zip_wbtest.mbt`](../../src/zip/zip_wbtest.mbt)。

解压落盘前，[`src/fmi/extract.mbt`](../../src/fmi/extract.mbt) 独立再判一次条目名，与 ZIP 层互不依赖。两层的规则不同，取并集是 fail-safe 方向：ZIP 层按路径分量判穿越，解压层按子串判；解压层更严，会误拒包含连续点的合法名，这个取舍记录在用例里，不应单方面放宽。

XML 层在解析前拒绝 DOCTYPE，因此实体永远不会被展开，XXE 与 billion laughs 都走同一条规则；深度、文档大小、属性长度、属性个数都有上限；UTF-8 严格解码，失败即拒绝；拒绝信息带行列。实现见 [`src/xml/xml.mbt`](../../src/xml/xml.mbt)，用例在 [`src/xml/xml_wbtest.mbt`](../../src/xml/xml_wbtest.mbt)。限额的权威值见 [`../contract/limits.md`](../contract/limits.md)，映射到诊断规则 MD-061 见 [`../contract/diagnostics.md`](../contract/diagnostics.md)。

## 模型与路径

`modelIdentifier` 走语法校验，防止平台目录穿越；资源与源文件引用走内部路径校验，确保不逃出 FMU。规则编号与实现入口见 [`src/schema/schema.mbt`](../../src/schema/schema.mbt) 与 [`src/schema/validate.mbt`](../../src/schema/validate.mbt)。

导出侧先做 IR 自检：未知引用、非法组合、数组与类型按版本拒绝，再进入代码生成。生成的 C 标识符统一加前缀并清洗，避免与关键字或运行时名冲突。能力误报分两侧处理：宿主按声明显式报能力缺失，生成侧不导出未声明能力的整族符号。

## 执行防线

动态库加载只接受绝对路径与映射后的平台目录；符号缺失逐个定位，错误带函数名与阶段；失败实例进入 retired 链隔离，释放后的日志被丢弃。日志回调有截断与 UTF-8 边界对齐，并在大量消息下不累积内存。用例见 [`tests/integration/fmi2_log_wbtest.mbt`](../../tests/integration/fmi2_log_wbtest.mbt)。

`--sandbox` 用子进程重执行提供崩溃隔离，配合 `--timeout` 的硬性看门狗；它是可用性保护，不是权限沙箱，FMU 仍以宿主用户身份运行。实现见 [`src/cli/sandbox.mbt`](../../src/cli/sandbox.mbt)。`simulate` 与 `couple` 的 `--sha256` 在解压前校验整个归档，缓解投毒。

WASM 组件只能访问宿主显式提供的 imports，文件访问由 WASI 能力授予，内存与执行时间由宿主限制，trap 被转成诊断而不穿越边界。第三方 component 的供应链仍需签名与校验和。

## 残余风险

R1 是本质风险：native 加载 FMU 等于执行宿主任意代码；文档已声明，长期方向是 WASM 后端。R2 已由归档哈希校验缓解。R3 是 XML 与 ZIP 上限仍是配置常量，未做表压差分，极端输入下的内存峰值由风险登记跟踪。

R4 是 WASM 后端尚未覆盖 LS-WASM 全量 world，互通性有限。R5 已由导出到重解析的差分 fuzz 缓解，check-clean IR 必须重解析通过。R6 是 `serialize_fmu_state` 的尺寸探测依赖 FMU 行为，跨更多 FMU 验证仍待扩展。R7 已把临时目录命名改为平台熵源，不再用可预测的墙钟时间。

R6 的策略差异不属于安全漏洞，但与跨实现行为有关，见 [`compatibility.md`](compatibility.md)。剩余风险的完整登记与优先级见 [`../roadmap/risks.md`](../roadmap/risks.md)。

## 测试与语料

样品语料不是安全用例本身。`tests/data/model-description/malicious/` 下的文件只验证规则层面的判定，真正断言限额的用例内联在 XML 与 ZIP 的白盒测试里；把两者混为一谈会误以为删掉样品就等于删掉防线。

fuzz 使用固定种子与有限变异次数，不在 CI 里无限跑。XML 与 ZIP 各自的固定种子回归、导出到重解析的差分 fuzz 都属于发布门槛；新增防线必须同时带一个会被拒绝的输入用例。

## 审查节奏

每次硬化改动回到安全审查表更新残余风险，新增面必须登记防线位置与证据。与实现不一致时先确认是哪边错，改代码或改文档在同一提交完成。独立的审查记录与逐条用例见 [安全审查](../reports/security-review.md)。

## 依赖与供应链

所有解析上限在自有代码内实现，不依赖第三方库的安全开关。依赖清单、来源与 SBOM 见 [`../roadmap/release-checklist.md`](../roadmap/release-checklist.md)；分发时要求提供校验和清单。

## 不变量

- 解析层不执行 FMU 代码，`validate` 与 `info` 不进入加载。
- 每个不可信输入在进入下一层前完成校验，失败即拒绝并带位置。
- 限额与诊断码只有一个权威位置，代码与契约测试同步。
- 安全失败的默认方向是拒绝，不是降级。

## 相关

[`architecture.md`](architecture.md) · [`importer.md`](importer.md) · [`wasm-strategy.md`](wasm-strategy.md) · [`../contract/limits.md`](../contract/limits.md) · [安全审查](../reports/security-review.md)
