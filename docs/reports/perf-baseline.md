# 性能基线(roadmap G-03)

> 机器:Windows 11 专业工作站版,x86_64,i7-12650H(clang 23.1.2 / MSVC;MoonBit
> native release 构建)。数据是 `moon test --target native --release
> -p MuVirus/fmi/tests/integration -f "bench*"` 打印的表(7 次测量的
> min / median / max,毫秒),2026-12-07 在空闲机器上重新记录。

| benchmark | min ms | median ms | max ms | 备注 |
| --- | --- | --- | --- | --- |
| parse-validate-10k | 284 | 291 | 301 | 10k 变量 FMI 2 模型描述解析 + 语义校验;硬门是 `perf_validate_budget_ms`(2000 ms),不是 `perf_budget_ms` |
| zip-open-extract-dahlquist | 5 | 7 | 8 | 打开并全量解压真实 Dahlquist FMU |
| export-codegen-dahlquist | 0 | 0 | 1 | 示例 IR → 双版本 XML + 全部 C 代码(秒表分辨率 1 ms) |

回归判据(G-03):同一机器上 median 相对上表劣化超过 20% 即告警。
两个硬门各管一件事,别混:

- `perf_validate_budget_ms`(2000 ms)管 `parse-validate-10k`,抓超线性行为;
- `perf_budget_ms`(release 1000 ms / debug 4000 ms)管 `fmu_wbtest.mbt` 的
  1 MB 纯解析,同样只抓超线性行为,阈值留了约 7 倍余量——2026-12-04 实测
  同一份未改动的代码在有负载的机器上是 266 / 381 / 992 / 294 ms,250 ms 的
  旧阈值每次都挂,空载才过。详见 [`../roadmap/risks.md`](../roadmap/risks.md) R-05。

**2026-12-07 的复算**:上一版基线(2026-11-17)是 206 / 221 / 253 ms,
本次中位数 291 ms,**比旧行高约 32%**,超过 G-03 的 20% 告警线,因此说明如下:

- 不是超线性。用同一份代码实测 5k 变量 103 ms、20k 变量 447 ms,
  拟合出来约 n^1.06,属于线性(带约 0.023 ms/变量的常数因子)。
- 相位拆分(2026-12-17 补测,见下节):10k 变量模型**解析约 440–475 ms、
  校验约 24–29 ms**,时间几乎全在解析上。旧版这里写"增量在校验侧"是错的:
  当时引用的"1 MB 纯解析 78 ms"量的是 `@xml.XmlReader` 事件流
  (`fmu_wbtest.mbt` 的性能门),不是 `@schema.parse_model_description`。
- 32% 的成因已在 2026-12-17 定位到测量时的机器状态与工具链换代,不是代码
  回归(见下节)。

**2026-12-17 复核(逐提交 A/B)**:把 2026-11-17 的基点提交 `4cb6987` 取到
临时 worktree,与 HEAD 在同一会话、同一工具链下交替测 CPU 时间(7 次运行/
进程,各 4 轮):

| 构建 | 代码 | 工具链 | 4 轮进程 CPU 时间(ms) |
| --- | --- | --- | --- |
| HEAD | `4436afd` | `1.0.0-rc2+ca74ebe6d` | 3563 / 3453 / 3375 / 3516 |
| 基点 | `4cb6987` | `1.0.0-rc2+ca74ebe6d` | 3484 / 3359 / 3656 / 3484 |
| 基点 | `4cb6987` | `1.0.0-rc1+3c0520448` | 3406 / 3438 / 3422 / 3563 |

三者持平:代码没有变慢,rc1 → rc2 也没有变慢。当天 `% Processor
Performance` 只有 71%(后台 Blender/Edge/Zed 持续占用),所以绝对墙钟比
"空闲满频"时高约 1.7–2 倍——这正好是 221 → 291 的量级。2026-11-17 用的
`moon 0.1.20261117` 构件现在两个镜像都 403,无法复测那次的具体频率,
所以更细的归因到此为止;**"我们的代码在这三周里变慢 32%"已被排除**。

> 跨日期比较的规则:发现中位数超过 20% 时,先在**同一会话**里用旧提交的
> worktree 做 A/B(交替、CPU 时间或至少 min-of-N),并记录当时
> `(Get-Counter '\Processor Information(_Total)\% Processor Performance').CounterSamples.CookedValue`;
> 只有 A/B 同向且幅度一致,才算回归。降频时测出的绝对值不要写进基线表。

复现命令:

```bash
moon test --target native --release -p MuVirus/fmi/tests/integration -f "bench*"
```

> 旧文档写的 `-f bench` 匹配不到任何测试(过滤是 glob,要匹配整名),
> 会打出 "no test entry found"——已改成 `bench*`。
