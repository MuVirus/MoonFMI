# MoonFMI

[English](README.md) | 简体中文

**MoonFMI 是用 MoonBit 构建的 FMI 工具链：既提供 `moonfmi` 命令行工具，也提供
配套的 MoonBit 库，用于运行和校验符合 FMI 2.0.4 或 3.0.2 的 FMU。**

## 功能

- 校验 FMU 而不加载二进制：检查模型描述、打印摘要与问题清单，带
  WebAssembly 组件的归档也一并校验。
- 运行联合仿真、模型交换与 FMI 3 调度执行，输出 CSV 或 JSON。
- 把多个 FMU 耦合成一次联合仿真：类型化信号连线、FMI 3 时钟连线与代数环
  求解。
- 构建确定性的 `.fmu`，并把受限的显式模型导出为源码 FMU 或实验性的
  WebAssembly FMU。
- 运行前的防护：加载前校验归档摘要、崩溃隔离的子进程运行、超时看门狗。
- 以 MoonBit 库的形式复用同一套代码。

## 安装

需要 [MoonBit 工具链](https://docs.moonbitlang.com) 的 1.0 版本（目前是 1.0
发布候选版，见[官方安装指南](https://www.moonbitlang.com/download/)）和一个
C 编译器：`moon` 会编译随包附带的 native shim。

```bash
moon add MuVirus/fmi
```

也可以直接从仓库使用：

```bash
git clone https://github.com/MuVirus/MoonFMI.git
cd MoonFMI
moon build --target native
```

构建产物位于 `_build/native/release/build/cmd/main/`；不单独构建时，用
`moon run cmd/main --target native -- --help` 也能运行。mooncakes 上的模块名
是 `MuVirus/fmi`，仓库仍叫 `MoonFMI`。

## 最小示例

检出仓库后，先下载示例与测试所用的 Reference-FMUs（BSD-2-Clause）：

```bash
moon run tests/data/fetch-fmus.mbtx --target native
```

让小球模型运行三秒：

```bash
moon run cmd/main --target native -- simulate tests/data/.cache/fmi2/BouncingBall.fmu \
    --stop-time 3 --step-size 0.01 --output ball.csv
```

`ball.csv` 是这 300 步的结果：表头 `time,h,v` 之外有 301 行样本（t 从 0 到 3）。

## 用法

只校验、查看模型描述，不执行 FMU：

```bash
moon run cmd/main --target native -- validate tests/data/.cache/fmi2/BouncingBall.fmu
moon run cmd/main --target native -- info tests/data/.cache/fmi2/BouncingBall.fmu
```

模型交换走同一个入口，FMI 3 会被自动识别：

```bash
moon run cmd/main --target native -- simulate tests/data/.cache/fmi2/VanDerPol.fmu \
    --interface me --solver rk4 --stop-time 5 --output vdp.csv
```

从已解压目录构建确定性的 `.fmu`：

```bash
moon run cmd/main --target native -- package build/MyModel --output MyModel.fmu
```

`moonfmi doctor` 检查本地环境，`moonfmi --help` 列出全部命令与退出码。
加 `--json` 可得到机器可读输出，其结构是带版本号的契约，见
[`docs/contract/cli.md`](docs/contract/cli.md)。加载模型前可用 `--sha256` 校验归档
摘要，`--sandbox` 则把命令放进带超时的崩溃隔离子进程。`simulate` 与
`couple` 还会从文件（`--config`，JSON/INI/`.env`）、环境变量或命令行读取
设置；命令行覆盖环境变量，环境变量覆盖文件。键名与环境变量命名见
[`examples/README.md`](examples/README.md#配置层)。

### 作为库使用

`src/` 下的包都是普通 MoonBit 包；构建时用 `--target native`，从
`MuVirus/fmi/src/{fmi,sim,backend/native}` 按需导入。可运行示例——校验、
CS、ME、耦合、导出——只依赖公开 API：[`examples/`](examples/README.md)。

## 已知限制

- 模型交换（ME）默认用定步长 Euler 或经典 RK4；库层另提供 RKF45 自适应步长
  （`MeConfig.adaptive`），命令行 `--solver` 目前只暴露 `euler` 与 `rk4`。MoonFMI
  不是通用 ME 求解器：刚性系统与大型 DAE 不在范围内
  （见 [`docs/design/master-algorithm.md`](docs/design/master-algorithm.md)）。
- 耦合系统中的代数环用迭代求解；FMU 不支持状态回退时，结果是近似值
  （见 [`docs/design/coupling.md`](docs/design/coupling.md)）。
- 调度执行（SE）不提供实时保证：时钟优先级只决定同一时刻的激活顺序。
- 源码 FMU 导出器只生成受限的显式模型，不是 Modelica 编译器：连续状态、
  直通输出、参数与输入
  （见 [`docs/design/exporter.md`](docs/design/exporter.md)）。
- WebAssembly 后端为实验性，但组件已经能执行：有 wasmtime 运行时
  （`MOONFMI_WASMTIME_DLL`）时，`simulate --backend wasm` 可驱动 LS-WASM 的
  协同仿真组件；Model Exchange 与调度执行组件尚不支持
  （见 [`tests/fmu-wasm/README.md`](tests/fmu-wasm/README.md)）。
- `--sandbox` 只提供崩溃隔离与看门狗，不是权限沙箱：FMU 仍以宿主用户权限
  运行（见 [`docs/design/security.md`](docs/design/security.md)）。

## 文档

- [`docs/AGENTS.md`](docs/AGENTS.md) —— 文档地图。
- [`examples/`](examples/README.md) —— 可运行示例与命令行速查。
- [`docs/guides/quick-start.md`](docs/guides/quick-start.md) —— 第一次跑通一个
  FMU 的完整步骤。
- [`docs/design/architecture.md`](docs/design/architecture.md) —— 包布局与
  设计决策。
- [`docs/roadmap/roadmap.md`](docs/roadmap/roadmap.md) —— 阶段划分与待办。
- [`docs/contract/`](docs/contract/README.md) —— 对外承诺：诊断码、JSON
  结构、退出码、资源上限。

采用 [Apache-2.0](LICENSE) 许可。
