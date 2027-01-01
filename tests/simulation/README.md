# 战斗模拟验证

在项目根目录运行 `dotnet run --project tests/simulation/SimulationChecks.csproj -c Release`。该工程直接编译游戏里的模拟文件，使用 GodotSharp 的托管向量类型，不启动引擎，不连接房间，不加载地图。

## 数据和执行顺序

- 每个战场由 `WarBattleGrid` 持有一份 `BattleState`。增减席位时重建按行排列的数值表，保留比赛时钟。角色、武器和编队在同一场战斗内共用席位号。
- 玩家、托管 AI、网络输入经过相同的指令入口。房主推进权威时钟和战场目标，客机只预测本地席位。AI 在获取地图查询结果后批量计算目标与射击计划，命令按原席位顺序生效。
- `BattleThread` 在提交与回收之间独占输入输出缓冲区。不要向计算函数传递场景节点、原生数组、可变的 Godot 字典或脚本回调。进入战场时启动线程，离开树时等待完成并停止。
- `WarMotionSpace` 整批提交移动。轮到某台机体时核对输入快照，状态被上一台机体改写时用同一移动函数重新求解。自定义障碍、地形和发生接触时的物理查询仍然依赖场景。
- `WarBattleSimulation.View.cs` 按实际绘制帧提交。渲染可以合并多次完成的物理步，不能跳过伤害结算、弹药消耗或所有权变更。

## 验证边界

独立测试覆盖线程归属、异常传播与恢复、AI 排班、时钟、装填、过热、移动、占点、补给和中途加入结算。不能用这个测试的运行速度代表实机帧率。

`tools/check_ai_simulation.ps1 -Reference <旧记录路径>` 逐字节核对旧版操作记录。无参考文件时运行两次当前版本只能证明可重复性。

实机测试用 `tests/thousand/arena.tscn`。两组参数分别为 `--roster=ms --counts=100,200` 和 `--roster=tanks --counts=200`，均传入 `--fronts --margin=600 --stages=ai --warm=120 --frames=180 --seconds=8 --frame-cap=0`。检查可见数、开火数、决策数、物理频率和 P95。累计计数 `rts.batches` 表示按事件顺序划分的处理段，`rts.worker_batches` 才是专用线程实际接收的批次，两者不可混用。

完整对局仍由 Godot 物理帧调用 `WarBattleSimulation.tick_world`。它会等待计算批次，在场景线程访问自定义碰撞、设施、特殊武器和事件接收方。以上检查不证明整场比赛能脱离引擎运行。
