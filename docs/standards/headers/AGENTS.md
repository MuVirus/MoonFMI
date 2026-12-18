# docs/standards/headers

FMI 官方 C 头文件，原样保存，是 ABI 的唯一权威。来源、版本、校验和见 [`README.md`](README.md)。

## 规则

- 只读：不格式化、不加注释、不改换行；升级靠整体替换并更新校验和。
- FMI 2 用 `fmi2Functions.h` / `fmi2FunctionTypes.h` / `fmi2TypesPlatform.h`，FMI 3 用 `fmi3*` 对应三个文件。
- 绑定实现见 [`../../design/ffi-and-abi.md`](../../design/ffi-and-abi.md)；这里不写映射表。
