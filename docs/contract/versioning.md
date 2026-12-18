# 版本与兼容政策

## 版本号

- 遵循 semver。发布产物两处版本一致：`moon.mod` 与 CLI 常量（有测试守着）。
- MoonBit 1.0 正式版发布前，mooncakes 拒绝主版本 > 0 的包，模块停留在 `0.x`；`1.0.0` 是闸门打开后的计划版本。
- 0.x 阶段的破坏性改动走 minor 并在 CHANGELOG 写迁移说明；修复走 patch；新增能力走 minor。

## 兼容承诺

| 面 | 承诺 |
| --- | --- |
| 诊断码 | 不删除、不复用，语义只收紧不放宽（见 [`diagnostics.md`](diagnostics.md)） |
| JSON 输出 | `schema` 字段固定，字段只增不改；删除或改名要换 `/v1` 后缀并同时支持旧版一版 |
| 退出码 | 数字含义不变（见 [`cli.md`](cli.md)） |
| 公开 API | `.mbti` 变化进 CI 检查；0.x 破坏性变更写进 CHANGELOG |
| FMU 输出 | 同一输入与同一工具链版本产出的 FMU 逐字节一致；`deterministic` 字段报告这一性质 |

## 平台与工具链

- 当前验证平台：Windows x86_64、Linux x86_64、Linux aarch64；FMI 2/3 的平台目录映射见 [`../design/packaging.md`](../design/packaging.md)。
- 工具链基线固定在 CI 与 `docs/research/moonbit-ecosystem.md` §13.4；升级工具链要重跑 ABI 基线与交叉检查。
- wasm 与 LS-WASM 仍是实验性能力：接口可能变，不包含在上表的兼容承诺里。

## 发布

发布前逐项走 [`../roadmap/release-checklist.md`](../roadmap/release-checklist.md)；CHANGELOG 记录版本、日期、变更分类与升级注意事项。
