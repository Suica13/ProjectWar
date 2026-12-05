from pathlib import Path
p=Path('tools/verify.ps1')
s=p.read_text('utf-8').replace("'special_combat', 'integration_contracts'", "'special_combat', 'artillery_smoke', 'integration_contracts'")
p.write_text(s,encoding='utf-8')
p=Path('docs/port-worklog.md')
p.write_text('''# 2026-12-05 移植记录

本轮按要求持续工作至东京时间 05:00。主参考为 F:/ProjectWar（ProjectWar_Old v0.3.40），另参考用户指定的 MOD 与 Unity 动作资源。当前仓库绑定 Suica13/ProjectWar；本轮没有提交或推送。

## 已接通

原生 Godot 场景菜单、编组、单位列表、客制化、离线房间、设置；初次出击、战斗 HUD、再部署、战术地图炮击、结算；167 个 0079T1 单位条目、301 套装备配置；原作动作、弹丸、伤害、盾牌、推进、异常状态、武器特效、音效与音乐。11 个特殊系统、3 个变形、2 个飞行能力均有运行检查。

架构采用 Resource 数据、CharacterBody2D 单位及 Motor / Arsenal / Health / Abilities 组件。共享空间索引、分批 AI 思考与路径预算、弹丸池支撑 100 单位离线战斗；玩家和 AI 共用命令入口，预留 BattleTransport，未实现联网服务端。

此前在编辑器中看不到 UI，主要因为脚本运行时构建。现在主要页面保存在 scenes 下，可独立打开编辑；菜单分页仍按需实例化，因此只打开根菜单不会同时看到所有分页。

## 最终验证

资源清单 1891 文件哈希校验通过。全套回归包括四种窗口尺寸、基础战斗、出击流程、特殊战斗、17 项集成契约、系统能力、全部配置与 1788 个可触发武器配置，均通过。另炮击专项 8 项通过。

最终 100 单位约 60 秒模拟：73 次击杀、89 台移动超过 100 单位距离、106 个峰值弹丸、100 个互不重复出生位置。CPU 模拟平均 12.434 ms，P95 17.157 ms，峰值 21.194 ms。该数据来自 Windows headless，不代表 GPU 帧率或安卓性能。详细日志位于 artifacts/verification/final-regression.log。

原生窗口截图确认编组预览、战斗、触屏布局、战术地图及系统/死亡/火焰/爆炸效果；原生音频输出检测通过。build/windows/ProjectWar.pck（151779612 字节）已独立加载菜单，无运行错误，SHA256 文件已更新。资源包不是独立 EXE。

## 未完成与限制

不能声称所有玩法已达到 1:1。原作 167 台中 144 台本就标记 WIP，本项目保留标记，AI 默认使用 23 台已完成单位；全武器发射回归不等于每个动画和特殊交互均人工逐项比对。设施、宿舍、仓库等经济功能仍是基础页面。未实现在线房间和服务端。Windows/Android 导出预设已提供，但缺少匹配模板和 Android SDK，未产出 EXE/APK，未进行安卓实机性能与多指操作验证。

运行、控制、架构、导入顺序见 README.md。源码及资源仍保留在当前工作区，未提交。
''',encoding='utf-8')