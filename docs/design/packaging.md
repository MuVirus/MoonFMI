# 打包

打包把已验证的目录变成符合 FMI 2.0.4 / 3.0.2 的 FMU：同一输入在不同平台生成逐字节一致的 ZIP，打包前后都能验证，不把临时文件、绝对路径和构建垃圾带进归档。它不是 `zip -r`。

## 流水线

```mermaid
flowchart TB
  a["输入目录或生成器输出"] --> b["预检查：必需文件、路径、平台、文件名"]
  b --> c["生成或校验 modelDescription.xml"]
  c --> d["按白名单收集文件"]
  d --> e["计算清单与校验和"]
  e --> f["写确定性 ZIP"]
  f --> g["后检查：重开、解压、复检、冒烟"]
  g --> h["输出 .fmu 与报告"]
```

失败时不生成“半成品 FMU”：先写 `.partial`，成功后原子重命名；失败保留诊断报告并删除临时归档。

## 布局约束

- `modelDescription.xml` 必须在根目录且名称精确。
- `binaries/` 可选，源码 FMU 可以没有；每个平台一个子目录，文件名严格等于 `modelIdentifier`，大小写敏感，即使宿主文件系统不敏感。
- FMI 2 平台目录是 `win64`、`linux64`、`darwin64` 一类，FMI 3 是 `x86_64-windows`、`x86_64-linux`、`aarch64-darwin` 一类，扩展名随 OS 固定。
- `resources/` 通过 `fmuResourceLocation` 或 `resourcePath` 访问，路径必须相对且不指向 FMU 外部，目录结构原样保留。
- `sources/` 只放源码、头文件与构建脚本，不放 `.o`、`.obj`、`.dll` 等产物；FMI 3 额外提供 `buildDescription.xml`，FMI 2 用 `CMakeLists.txt` 与 `README` 说明。
- `documentation/` 以 `index.html` 为入口，不作为运行时依赖，不引用本地绝对路径。
- `extra/` 放分层标准与厂商扩展，目录名用反向域名；LS-WASM 使用 `extra/org.modelica.fmi-ls-wasm/manifest.xml`，未知扩展可被导入器忽略。
- `terminalsAndIcons/` 是 FMI 3 可选内容，打包器只复制，不生成业务内容。

各目录的写入实现见 [`writer.mbt`](../../src/zip/writer.mbt)，导出侧组合见 [`export.mbt`](../../src/export/export.mbt)。

## ZIP 不变量

标准 ZIP，不加密，文件名使用 `/` 与 UTF-8，CRC 正确；不包含绝对路径、盘符、`..`、符号链接或硬链接；目录条目可选，但不依赖空目录。单文件与总解压大小受上限约束，见 [`../contract/limits.md`](../contract/limits.md)。

可复现要求：

1. 条目顺序固定，`modelDescription.xml` 第一，其余按字典序。
2. 时间戳固定，或由源文件 mtime 稳定映射。
3. 权限固定，不写 OS 特定权限。
4. 不写创建者主机名、用户名、ZIP 注释或扩展时间戳。
5. 压缩实现与级别固定，并记录工具版本。
6. 换行统一 `\n`，生成文件与调试信息中不出现绝对构建路径。

## 白名单

只打包：`modelDescription.xml`、选定平台的 `binaries/`、`resources/`、源码 FMU 的 `sources/`、`documentation/`、`licenses/`、`terminalsAndIcons/`、明确允许的 `extra/`。

默认排除：`.git/`、`.github/`、构建目录、临时文件、`.pdb` / `.ilk` / `.o` / `.obj`、本机绝对路径文件、测试夹具。

清单记录路径、大小、SHA-256、平台、FMI 版本、工具版本与打包时间。清单用于供应链校验，不伪装成 FMI 标准文件；可复现构建时时间固定或省略。

## 验证

打包前检查模型描述可解析、XSD 由 CI 对照、语义规则通过，每个声明的接口都有对应二进制或源码，平台目录与扩展名匹配，没有路径穿越、绝对路径或符号链接。

打包后重新打开 ZIP 验证条目，解压到临时目录检查布局，再次解析与校验模型描述，native 尝试加载并实例化做冒烟，WASM 运行 `wasm-tools validate` 并校验 manifest，最后比较打包前后文件哈希。校验细节见 [`xsd-and-validation.md`](xsd-and-validation.md)。

## 构建描述与签名

`buildDescription.xml` 的 `modelIdentifier` 与 `platform` 必须与模型描述一致，源文件路径相对 FMU 根目录，不写构建机绝对路径，`Library` 只列真实依赖。

FMI 标准不规定签名。建议在 FMU 外部提供 detached signature，在 `extra/` 放 SBOM 与来源信息，记录工具、依赖版本与源码 commit；导入器可选校验，默认不强制，因为生态未统一。

## 失败模式

- 大小写冲突、文件名与 `modelIdentifier` 不一致、平台目录缺失、扩展名错误。
- 加密 ZIP、ZIP 炸弹、损坏 CRC、重复条目、根目录缺少模型描述。
- `modelIdentifier` 含 `../` 或其他路径段。
- manifest 缺失或不合法，`buildDescription.xml` 指向 FMU 外部。

## 取舍

| 决策 | 选择 | 否决的方案 | 理由 |
| --- | --- | --- | --- |
| 打包方式 | 自写确定性命中白名单 | 直接 `zip -r` | 顺序、时间戳、垃圾文件不可控 |
| 清单位置 | FMU 外或 `extra/` | FMU 根目录 | 避免污染 FMI 标准布局 |
| 签名 | 外部 detached | 写进核心 ZIP | 标准未定义，生态未统一 |

## 相关

[`exporter.md`](exporter.md) · [`wasm-strategy.md`](wasm-strategy.md) · [`xsd-and-validation.md`](xsd-and-validation.md) · [`../standards/xsd-inventory.md`](../standards/xsd-inventory.md) · [`../contract/limits.md`](../contract/limits.md) · [`../contract/versioning.md`](../contract/versioning.md)
