# MoonFleetPlan

MoonBit 多车路径规划、调度和轨迹验算库。支持四邻接栅格、原地等待、临时封闭以及终点持续占用。输入地图与车辆任务，输出可验证和回放的逐步路线。

## Mooncakes

```sh
moon add clbbbb/moon-fleetplan@0.1.0
```

## 启动

需要 MoonBit 工具链以及 Node.js。先构建 JS 命令行，测试数据位于 `examples/`。

```sh
moon check --deny-warn
moon test --deny-warn
moon build --target js --deny-warn
node examples/smoke.mjs
```

以下示例适用于支持 UTF-8 重定向的 shell。在 Windows PowerShell 5.1 中可使用 `cmd /c` 运行含重定向的命令。

```sh
node _build/js/debug/build/cmd/main/main.js plan cbs examples/passing.json 10000 > routes.json
node _build/js/debug/build/cmd/main/main.js verify examples/passing.json routes.json
node _build/js/debug/build/cmd/main/main.js replay examples/passing.json routes.json > replay.json
node _build/js/debug/build/cmd/main/main.js impact examples/passing.json examples/closures.json 10000
```

用浏览器打开 `web/index.html`，可播放内置会车样张，或导入导出的 `replay.json`。回放不要求联网。

## 输入与结果

场景 JSON 的 `version` 为 1，`rows` 使用 `.` 表示通行格、`#` 表示障碍。`start`、`goal`、`cell` 都是按行展开的零基格号，等于 `y * width + x`。临时封闭的 `start` 和 `end` 都包含在禁行区间内。每辆车到达后持续占用终点，直至规划时域结束。

| 命令 | 用途 |
| --- | --- |
| `plan SOLVER PROBLEM LIMIT` | 使用 `priority`、`cbs` 或 `hybrid` 输出路线和展开次数 |
| `verify PROBLEM ROUTES` | 验算求解结果中的 `paths`，失败时返回首个问题和退出码 2 |
| `compare PROBLEM LIMIT` | 比较预约表与 CBS 的求解结果 |
| `impact PROBLEM CLOSURES LIMIT` | 比较增加封闭前后的路线，并验算旧路线是否仍可用 |
| `replay PROBLEM ROUTES` | 导出浏览器回放数据 |
| `movingai MAP SCENE COUNT HORIZON` | 将 Moving AI 地图、场景转换为项目 JSON |
| `benchmark MAP SCENE COUNT HORIZON LIMIT` | 对单个 Moving AI 场景做配对试验 |

CBS 以总到达时间为目标，使用时空 A* 重算发生冲突的单车路线。预算不足会报告 `budget_exceeded`。预约表模式受车辆顺序影响，`priority_failed` 表示当前顺序无法完成规划。混合模式先尝试保留可执行的预约表路线，再用剩余预算尝试 CBS。混合结果包含时域内的最优性标记。

分派、波次、修复及观测示例见 [调度与验算指南](docs/operations.md)。

## 对照实验

将 Moving AI 的地图包与随机场景包分别解压到 `bench-data/maps` 和 `bench-data/scenes`，执行：

```sh
python -B examples/benchmark.py bench-data
```

默认选择三张地图、三个随机场景和四档车辆规模。结果和运行条件见 [公开基准报告](docs/benchmark.md)。公开基准里的地图为模拟环境。

安全区间预约表和混合模式的 144 次对照见 [四种规划器验证](docs/validation.md)。

## 参考

- Guni Sharon 等人的 [CBS 论文](https://cdn.aaai.org/ojs/18222/18222-77-21738-1-2-20210717.pdf)。
- David Silver 的 [Cooperative Pathfinding](https://ocs.aaai.org/Papers/AIIDE/2005/AIIDE05-020.pdf)。
- Moving AI Lab 的 [MAPF benchmark](https://movingai.com/benchmarks/mapf/)。基准档案从上游下载。
