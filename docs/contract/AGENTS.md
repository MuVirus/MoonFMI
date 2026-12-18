# docs/contract

对外承诺：诊断码、CLI 行为、版本兼容、资源上限。

| 文件 | 内容 |
| --- | --- |
| [`README.md`](README.md) | 目录定位与改动规则 |
| [`diagnostics.md`](diagnostics.md) | 诊断码表（MD-xxx）与文案稳定性 |
| [`cli.md`](cli.md) | 子命令、退出码、JSON 契约 |
| [`versioning.md`](versioning.md) | 版本号与兼容政策 |
| [`limits.md`](limits.md) | XML/ZIP/路径/日志的资源上限 |
| [`decisions.md`](decisions.md) | 按日期的决定记录 |

## 规则

- 一个承诺只在这里写一次；`design/` 用链接引用，不复制码表或 JSON 结构。
- 改契约必须先改 [`../../src/`](../../src/) 与 `tests/`，同一提交完成，否则 CI 的契约测试会红。
- 文案措辞可以改，码和字段不能悄悄改；废弃用「保留但不再产生」标注，不删除。
- 新增码时同步 `docs/contract` 表与 `.mbti` 里的枚举，两边数量必须一致。
