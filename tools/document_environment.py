from pathlib import Path
p=Path('export_presets.cfg');s=p.read_text('utf-8-sig').replace('include_filter="data/*.json,data/units/*.json"','include_filter="data/*.json,data/units/*.json,data/maps/*.json"');p.write_text(s,'utf-8')
p=Path('README.md');s=p.read_text('utf-8-sig');s+='''

## 水域、高度与地图接入（2026-12-05）

房间作战设置的地图下拉框可切换原项目正式目录的四张地图：新都市、密林地带、库库鲁斯多安之岛、碎星战线。保留各图原始尺寸、基地、据点编号和贴图；基地数分别为每队 3、1、2、3。AI 出生、维修目标、相机边界、雷达和重新部署地图均读取当前地图。

水域使用原始逐 tile 掩码。单位以 30 的重力加速度下沉、下降速度上限 35，水底高度为 -15；飞行升高速度 45、下降上限 80。水面转换播放原始四帧水花和音效。水中推进产生气泡，水面产生泡沫尾流，地面保留起步与落地双扇形粒子，宇宙不产生地面尘土。跨水面只显示黑色单位剪影，不绘制其阴影和状态条。高度 30 以上启用原版风格的世界空间缓存云层，地面观察高空单位显示剪影。

水下画面仅处理战斗视口，HUD 保持清晰；世界音效经 Environment 总线，以 0.12 秒平滑切换至 850 Hz 低通，音乐不经过该滤镜。高度改变镜头倍率并补偿玩家机体显示尺寸。地形适性速度读取原单位数据，宇宙 AI 候选按原版要求筛选空间适性至少 90 的单位。

原始地图导入：`node tools/import-maps.mjs`。新增验证：`tests/environment_revision.gd`（26 项），原生画面：`tests/capture_environment.gd`，输出位于 `artifacts/verification/environment-*.png`。本轮战斗 31 项、集成 17 项、房间、技能与部署流程回归通过；2024 个原资源哈希通过。多安岛 100 单位 / 60 秒 headless 模拟无运行错误，结果见 `artifacts/verification/stress-100-DOANS_ISLAND.json`。这不是安卓或 Windows GPU 帧率保证，安卓实机画面与音频听感尚未验收。
''';p.write_text(s,'utf-8')
