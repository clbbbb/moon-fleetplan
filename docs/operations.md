# 调度、修复与验算

所有命令使用 `node _build/js/debug/build/cmd/main/main.js` 作为前缀。先按 README 完成构建。格号为零基行优先索引，时间和预算均为整数。

| 命令 | 使用场景 |
| --- | --- |
| `plan interval examples/passing.json 10000` | 使用安全区间预约表，长等待合并为连续时间区间 |
| `dispatch total examples/dispatch.json 10000` | 按静态总距离匹配岗位，再求冲突可行的路线。也可使用 `worst` 最小化最远任务 |
| `waves examples/waves.json 10000` | 连续执行多批任务，车辆在每批的截止时刻进入下批 |
| `repair examples/passing.json routes.json 1 examples/closures.json 10000` | 保留到第 1 步为止的已执行轨迹，基于新增封闭重算剩余部分 |
| `network examples/closed.json 2` | 查看指定时刻的连通分量、割点、桥与车辆可达性 |
| `traffic examples/passing.json routes.json` | 验证后统计每辆车的移动、等待、迂回，以及格子和边上的负载 |
| `monitor examples/passing.json routes.json examples/observations.json` | 对照观测，找出缺帧、偏离计划、同格碰撞及对向换位 |
| `retry examples/passing.json 10000 input longest reverse` | 在同一预算内尝试不同优先级，返回代价最低的有效路线 |
| `suite suite.json` | 读取配对实验清单，返回逐实例结果与分组百分位数 |

先执行 `plan cbs examples/passing.json 10000` 并将输出保存为 `routes.json`，用于表里的验算示例。修复输出包含更新后的场景和路径，使用时应一并保留。

任务分配的距离目标是静态最短路距离，匹配结果随后传给多车求解器。所选任务分配无法得到路线时，结果只描述该分配。批次会保留成功完成的前缀，并报告停止的批次和原因。观测数据缺帧时只记录缺失，连续两帧有有效坐标时才判断相邻移动。

实验文件的根对象包含 `version: 1`、`reference`、`planners` 和 `cases`。每个实例包含唯一 `id`、分组 `group`、展开上限 `budget` 以及完整的 `problem`。推荐先用 [公开基准复现脚本](validation.md) 生成和运行同一套实验。
