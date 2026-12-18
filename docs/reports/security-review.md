# 安全审查与风险清单(G-04)

> 状态:2026-11-17 首次成文,覆盖 P0–P8 已实现面。审阅对象:XML、ZIP、动态库
> 加载、导出代码生成、WASM。后续每次硬化改动应回到本表更新"残余风险"。
>
> 2026-11-30 更新:§2 的"测试"列改为逐条指向真实用例文件与用例名。XML 限额用例
> 的位置此前误指 `tests/data/model-description/malicious/`(那是样品语料),实际
> 内联在 `src/xml/xml_wbtest.mbt`;ZIP 用例在 `src/zip/zip_wbtest.mbt`。新增两行
> 缺口(导出 C 名字清洗、生成侧不导出未声明能力的符号)。

---

## 1. 威胁模型

MoonFMI 处理三类不可信输入:

1. **不可信的 FMU 文件**(ZIP 容器 + XML 说明 + 本地二进制);
2. **不可信的动态库**(FMU 内 `binaries/<platform>/*.dll|so` 在宿主进程内执行);
3. **不可信的生成输入**(导出器把用户提供的 IR 变成 C 代码与 XML)。

信任边界:验证器(validate/info)在解析层运行,不执行 FMU;simulate/export
才会进入加载与代码生成。WASM 后端是唯一不落地执行宿主任意代码的路径,但仍在
P7 实验阶段。

## 2. 已防护面(带测试)

> "测试"列给出用例所在文件与用例名。XML 的限额用例**内联在**
> [`src/xml/xml_wbtest.mbt`](../../src/xml/xml_wbtest.mbt),ZIP 的内联在
> [`src/zip/zip_wbtest.mbt`](../../src/zip/zip_wbtest.mbt)——两处都是源码里
> 直接构造输入的用例,不读 `tests/data/` 下的样品文件。标 ⬜ **缺口**的行是
> 实现存在、但当前没有对应测试的防护。

| 面 | 防护 | 测试(文件 · 用例名) |
| --- | --- | --- |
| XML 实体展开(XXE/billion laughs) | 前导区扫描到 DOCTYPE 即拒绝,实体永远不会被展开(没有"实体计数/大小上限"这一层) | `xml_wbtest.mbt` · `DOCTYPE and billion laughs are rejected before entity expansion` |
| XML 外部实体 | 同一条 DOCTYPE 规则拦截,不做外部实体白名单 | `xml_wbtest.mbt` · `external entities are rejected through the DOCTYPE rule` |
| XML 深度嵌套 | 深度上限 `max_depth`(默认值见 `default_xml_limits`,默认 256) | `xml_wbtest.mbt` · `nesting deeper than the limit fails with a position` |
| XML 文档大小 | 总量上限 `max_bytes`(默认 32 MiB),解析前拦截 | `xml_wbtest.mbt` · `oversized documents are rejected before parsing` |
| XML 属性长度 | 单属性值上限 `max_attribute_length`(默认 64 KiB) | `xml_wbtest.mbt` · `overlong attribute values are rejected before they are exposed` |
| XML 属性个数 | 单元素属性数上限 `max_attributes`(默认 1024) | `xml_wbtest.mbt` · `elements with too many attributes are rejected` |
| XML 非法 UTF-8 | 严格 UTF-8 解码,失败即 `InvalidInput` | `xml_wbtest.mbt` · `invalid UTF-8 bytes are rejected` |
| XML 拒绝定位 | 拒绝错误带行列 | `xml_wbtest.mbt` · `error messages include line and column when known` |
| XML 限额在 schema 层的映射 | XML 层限额映射成规则 MD-061 | `src/schema/schema_wbtest.mbt` · `MD-061 limits are enforced` |
| XML fuzz | 固定种子两代语料 300+200 次变异不 panic | `src/schema/schema_wbtest.mbt` · `fuzz regression with fixed seed does not panic`、`fuzz regression extension covers fmi3 and both full samples (G-01)` |
| ZIP 路径穿越 | 条目名校验并拒绝:`..`、`.`、绝对路径、反斜杠、空名、超长名(>4096)、控制字符、盘符 | `zip_wbtest.mbt` · `path traversal is rejected with entry context`、`absolute and backslash paths are rejected`、`dot path components are rejected`、`empty entry names are rejected`、`overlong entry names are rejected`、`entry names with control characters are rejected`、`drive-letter entry paths are rejected` |
| ZIP 压缩炸弹 | 条目大小 `max_entry_bytes`、总膨胀预算 `max_total_bytes`、压缩比 `max_compression_ratio` | `zip_wbtest.mbt` · `entry size and expansion limits are checked before extraction`、`total expansion budget is checked` |
| ZIP 归档自身大小 | `max_archive_bytes`(默认 256 MiB) | `zip_wbtest.mbt` · `archives larger than the configured limit are rejected` |
| ZIP 条目数 | `max_entries`(默认 4096) | `zip_wbtest.mbt` · `entry count limit is checked` |
| ZIP 结构 | 截断、校验和不匹配按条目名报错;重复条目大小写不敏感拒绝 | `zip_wbtest.mbt` · `truncated archive is rejected`、`checksum mismatch names the damaged entry`、`duplicate entries are rejected case-insensitively` |
| ZIP fuzz | 固定种子 400 次变异不 panic | `zip_wbtest.mbt` · `fuzz regression with fixed seed does not panic (G-01)` |
| 解压落盘前的条目名第二道防线 | `src/fmi/extract.mbt` 在写盘前独立再判一次条目名(空名 / `..` / 盘符),与 ZIP 层互不依赖 | `src/fmi/extract_wbtest.mbt` · `traversal and drive markers make an entry name unsafe`、`extraction refuses an entry only the extraction layer rejects` |
| 两层的条目名规则不一致 | ZIP 层按**路径分量**判 `..`(`zip.mbt` 的 `validate_entry_path`),解压层按**子串**判 `name.contains("..")`。两者取并集安全——`evil..dll` 这类名字过得了 ZIP 层,必然被解压层拦下(已由 `extraction refuses an entry only the extraction layer rejects` 证明);但解压层比 ZIP 层更严,会误拒 `model..xml` 这类合法名。当前是 fail-safe 方向,记录在此以免将来有人把其中一层放宽 | `src/fmi/extract_wbtest.mbt` · `traversal and drive markers make an entry name unsafe` |
| 动态库加载 | 绝对路径、平台目录映射、符号缺失逐个定位、失败实例隔离(retired 链) | 符号缺失:`tests/integration/fmu_wbtest.mbt` · `missing library and missing symbol produce distinct errors`、`a library with a missing dependency is diagnosed`;平台目录映射:`src/fmi/fmi_wbtest.mbt` · `fmi2 platform directories are arch-aware for arm64`;retired 链:`tests/integration/fmi2_log_wbtest.mbt` · `log messages arrive during initialization, steps and release`(伪 FMU 在 `fmi2FreeInstance` 里打日志,该条必须被丢弃) |
| FMU 日志回调 | 4 KiB 截断 + UTF-8 边界对齐 + 5 万条无泄漏 | `tests/integration/fmi2_log_wbtest.mbt` · `an 8 KB message is truncated to 4 KB`、`truncation backs off to a UTF-8 character boundary`、`ten thousand log messages do not accumulate memory`、`concurrent log callbacks from FMU threads deliver every message` |
| 平台目录穿越 | `modelIdentifier` 语法校验(`is_safe_model_identifier`) | `src/schema/schema_wbtest.mbt` · `MD-004/MD-062 model identifier safety` |
| 内部路径 | `is_safe_internal_path` 校验资源/源文件引用 | `src/schema/schema_wbtest.mbt` · `MD-063 source file references stay inside the FMU` |
| 导出代码生成(IR 自检) | EX-001..EX-017:未知引用、非法组合、数组/类型按版本拒绝 | `src/export/export_wbtest.mbt` · `ir check reports unknown equation targets`、`ir check rejects out-of-range element equations`、`ir check requires every array state element to be covered`、`fmi 3 arrays emit dimension elements and fmi 2 rejects them` |
| 导出 C 名字前缀与清洗 | 生成的 C 标识符统一加前缀并清洗,避免与 C 关键字/运行时名冲突 | ⬜ **缺口**:实现在 `src/export/ir.mbt`(`c_identifier` / `c_member`),目前没有针对它的单元测试 |
| 能力误报(宿主侧) | 宿主按能力显式报错(Fmi2/Fmi3CapabilityMissing) | `tests/integration/export_fmu_wbtest.mbt` · `fmi2 fmu state roundtrip and capability missing`、`exported fmi2 fmu reports missing fmu state capability`(C-09) |
| 能力误报(生成侧) | 生成 FMU 不导出未声明能力的符号 | ⬜ **缺口**:实现在 `src/export/fmi2_entry.mbt` / `fmi3_entry.mbt`(可选能力整族不导出),目前没有直接断言生成产物里缺该符号的测试 |
| WASM | 组件在沙箱内运行;日志经宿主回调,组件不可直接 IO | `tests/fmu-wasm/host/adder.test.mjs`(宿主回调 + CS 生命周期);浏览器实测见 [`../reports/browser-poc.md`](../reports/browser-poc.md) |

> **样品语料不是安全用例本身。** `tests/data/model-description/malicious/` 下的三个
> 样品(depth-nesting / fmi2-external-entity / modelidentifier-traversal)由
> `tests/integration/rule_samples_wbtest.mbt` 的规则矩阵消费,断言它们各自触发
> MD-061 / MD-060 / MD-062;其中 external-entity 一个还进了
> `tests/data/xsd-cases.json`,供 `tests/data/validate-xsd.ps1` 做独立 XSD 对照。
> 这些样品验证的是**规则层面的判定**,XML 限额本身的断言在上表的
> `src/xml/xml_wbtest.mbt` 用例里。

## 3. 残余风险(按优先级)

> 2026-11-19(0.7.0)更新:R2/R4(校验面)/R5/R7 落地缓解,R11 新增
> `--sandbox`。R1 维持为已声明的本质风险。

| # | 风险 | 影响 | 缓解/计划 |
| --- | --- | --- | --- |
| R1 | 加载 FMU = 执行宿主任意代码(native 后端本质) | simulate 信任 FMU 二进制 | 文档已声明(README);0.7.0 起 `--sandbox` 提供崩溃隔离 + `--timeout` 派生的硬性看门狗(子进程重执行,经 moonbitlang/async);长期方向:wasm 后端。注意:这不是权限沙箱,FMU 仍以宿主用户身份运行 |
| R2 | ~~`dlopen` 前未校验二进制哈希~~ **已缓解(0.7.0)** | 恶意 FMU 可投毒 | `simulate`/`couple` 的 `--sha256 <hex>` 在解压前校验整个归档;release checklist 要求分发时提供 sha256 清单 |
| R3 | XML/ZIP 上限是配置常量,未做表压差分 | 极端输入下内存峰值 | R-05/R-10 跟踪(第三方库限制);G-03 基线监控 |
| R4 | WASM 后端未覆盖 LS-WASM 全量 world | 与规范 FMU 互通性有限 | P7 实验边界已声明(见 tests/fmu-wasm/README §4);0.7.0 起 validate/info 校验 LS-WASM manifest 结构(不执行组件) |
| R5 | ~~导出 C 代码未经独立 fuzz~~ **已缓解(0.7.0)** | 生成代码对病态 IR 的鲁棒性靠 IR 自检 | `tests/integration` 的导出→重解析差分 fuzz(固定种子):check-clean IR 的 XML 必须重解析通过;该测试立即抓到并修复了 FMI 2 `derivative` 索引缺陷 |
| R6 | `serialize_fmu_state` 尺寸探测依赖 FMU 行为 | 非 Reference-FMUs 的策略差异 | 尺寸查询 + 增长回退已实现;跨更多 FMU 验证属 G-02 扩展 |
| R7 | ~~临时目录按 `@env.now()` 命名~~ **已缓解(0.7.0)** | 本机可预测名(共享主机的符号链接攻击面) | 产品路径(simulate/couple/doctor)改为平台熵源 8 字节经 SHA-256 截断的 16 位十六进制后缀(`src/cli/tempdir.mbt`);熵源不可用时退化为墙钟哈希(等同旧行为) |

## 4. 依赖安全

依赖清单与来源见 [`../roadmap/release-checklist.md`](../roadmap/release-checklist.md)
(SBOM 一节)。所有解析上限在自有代码内实现,不依赖第三方库的安全开关。

## 5. 相关文档

- 风险登记:`../roadmap/risks.md`
- 架构与依赖方向:`architecture.md`
- 测试设计:`cli-and-testing.md`
