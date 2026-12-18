# docs/standards/schemas

FMI 官方 XSD，原样保存，是 `modelDescription.xml` 语法的权威。来源、版本、校验和见 [`README.md`](README.md)。

## 规则

- 只读：不格式化、不改命名空间；升级靠整体替换并更新校验和。
- 只用于 CI 对照与字段参考，不做运行时校验，理由见 [`../../design/xsd-and-validation.md`](../../design/xsd-and-validation.md)。
- 新增或改名文件时同步两处 `README.md` 的清单与 SHA-256。
