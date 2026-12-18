# docs/standards 代理入口

FMI 规范的可检索提炼，加上未经修改的官方 XSD 与头文件。

| 文件 | 内容 |
| --- | --- |
| [`README.md`](README.md) | 目录定位、版本、使用建议 |
| [`fmi-overview.md`](fmi-overview.md) | 概念、FMU 结构、接口差异 |
| [`fmi2-api.md`](fmi2-api.md) | FMI 2.0.4 C API 与调用序列 |
| [`fmi3-api.md`](fmi3-api.md) | FMI 3.0.2 C API、数组、时钟 |
| [`model-description.md`](model-description.md) | `modelDescription.xml` 字段与陷阱 |
| [`xsd-inventory.md`](xsd-inventory.md) | XSD 清单与校验策略 |
| [`headers/AGENTS.md`](headers/AGENTS.md) | 官方头文件（只读） |
| [`schemas/AGENTS.md`](schemas/AGENTS.md) | 官方 XSD（只读） |

## 规则

- 本目录只写标准怎么说；我们的选择写进 `design/`。
- 官方文件保持原样，不格式化、不注释、不改换行。
- 版本基线：FMI 2 指 2.0.4，FMI 3 指 3.0.2；升级时先换文件再改结论。
- 有歧义时以官方正文与头文件为准，并注明是哪一版。
