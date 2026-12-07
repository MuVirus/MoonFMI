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
- 增量在**校验**侧,不在解析侧:1 MB 纯解析实测 **78 ms**(空载),
  而 1.3 MB 的解析 + 校验合计 291 ms,校验占大头。
- 可能的成因是这三周里规则集变多(11-22 的 MD-007/MD-052 等)带来的常数因子,
  以及 11-27 把工具链锁到 MoonBit 1.0 RC 前后解析器实现的变化。
  **本轮没有做逐提交 bisect**,所以只记到这里,不下定论。

复现命令:

```bash
moon test --target native --release -p MuVirus/fmi/tests/integration -f "bench*"
```

> 旧文档写的 `-f bench` 匹配不到任何测试(过滤是 glob,要匹配整名),
> 会打出 "no test entry found"——已改成 `bench*`。
