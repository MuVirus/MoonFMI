# 契约

本目录是 MoonFMI 对外承诺的唯一权威位置：用户和工具作者可以依赖这里写下的东西。实现细节见 [`../design/`](../design/README.md)。

| 文件 | 承诺什么 |
| --- | --- |
| [`diagnostics.md`](diagnostics.md) | 诊断码集合、触发条件、文案与稳定性 |
| [`cli.md`](cli.md) | 子命令、退出码、stdout/stderr 分工、JSON 结构 |
| [`versioning.md`](versioning.md) | 版本号政策、兼容窗口、平台支持矩阵 |
| [`limits.md`](limits.md) | 安全与资源上限（XML、ZIP、路径、日志） |
| [`decisions.md`](decisions.md) | 已生效的决定及其理由，按日期追加 |

## 改动规则

契约先于实现：改承诺时，同一提交里更新本目录、代码和测试。删除或重命名诊断码、JSON 字段、退出码属于破坏性变更，按 [`versioning.md`](versioning.md) 处理；新增项要在这里登记，不能只存在于代码里。

## 边界

- 不写实现结构、内部类型布局——那是 [`../design/`](../design/README.md)。
- 不写还没生效的计划——那是 [`../roadmap/roadmap.md`](../roadmap/roadmap.md)。
- 不写测量数据——那是 [`../reports/`](../reports/README.md)；这里只写承诺的门槛值。
