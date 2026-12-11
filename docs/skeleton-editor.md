# 单位骨骼编辑器

在 Godot 打开 `scenes/developer/skeleton_editor.tscn`，按 **F6** 独立运行。

- 左侧按父子层级列出骨骼及其绑定贴图；中间显示静态单位预览；右侧编辑所选节点和贴图。
- 顶部选择现有单位和配置。修改只作用于当前配置，点击“保存单位”写入 `data/authored/units`，游戏会读取该配置。
- “从当前单位新建”使用新的唯一 ID，沿用当前单位的属性、武器和贴图，再选择骨骼进行调整。
- “当前骨骼另存为新类型”在 `data/library/skeletons/<ID>.json` 创建可复用模板；单位保存模板引用，个别位置修改保存为覆盖值。已有类型不会被直接覆盖。
- “应用所选骨骼”检查所有贴图挂点；缺少挂点时拒绝替换并提示缺失节点。
- 骨骼支持新增、删除、修改父节点、局部位置与角度调整。更换父节点保留当前位置；循环关系和有子节点的删除会被拦截。节点下可以绑定多张项目贴图，设置挂点、偏移、旋转、缩放、绘制顺序和隐藏状态。
- 中间预览支持滚轮缩放、中键平移、点击挂点选择。重叠挂点可从左侧列表选择。

当前使用父子骨骼结构，支持静态装配和动画预览；尚不提供关键帧编辑或 IK。预览默认按当前装备过滤贴图，隐藏贴图开关用于检查所有绑定。

## ProjectDuel RGM_79

参考 `F:/unity3D/UnityProject/ProjectDuel` 的 `ModelFramework_Common.prefab` 与 `Unit_RGM_79.prefab`，提取参考骨骼到 `artifacts/duel-reference-rig.json`，运行时统一使用 `data/library/skeletons/ProjectDuel_Humanoid.json`。Unity 每单位 100 像素，因此手臂局部 0.088 对应 8.8 像素，手部武器根的 0.1155 对应 11.55 像素。

身体、骨盆和头部是独立根节点；手臂属于身体，肩部属于手臂，腿属于骨盆，脚属于腿。保留现有运行时骨骼 ID，例如 LeftArm 对应参考中的 ArmL，Pelvis 对应 Crotch；武器根保留参考名称。Eye、LeftWeapon、RightWeapon 为现有动画兼容挂点。

RGM_79 的六种配置也引用 MS 通用模板，用单位覆盖值保留参考尺寸及贴图偏移，不再提供独立 RGM_79 骨骼类型。另外 75 台人形机体、204 个配置已适配相同父子关系，使用 `data/library/skeletons/ProjectDuel_Humanoid.json` 共享模板，并以局部覆盖保留各机体原有尺寸、贴图位置和角度。合计 76 台、210 个配置。武器绑定专用挂点，继续引用独立武器资源。坦克、舰船、飞机、MA、MobilePod、步兵，以及 MS_06V、MS_12、RMV_1、RTX_440、RX_75、RX_75R、YMT_05 等特殊底盘不套用人形模板。现有 model-space 动画通过兼容采样保留绝对目标；未单独设定关键帧的子节点继承父节点运动。局部动画可使用 `$space: local` 姿势。

重提取：`python tools/import_duel_skeleton.py`；仅更新 RGM_79：`Godot --headless --path . --script tools/adapt_rgm79_skeleton.gd`。适配脚本先将原文件备份到 artifacts。

切换单位或关闭窗口时提示未保存修改。保存保留武器、动画和特效的独立引用，不展开到单位文件中。

## 批量适配与验证

`tools/adapt_humanoid_skeletons.gd` 默认只备份、暂存和验证，传入 `-- --apply` 才写入单位文件；已使用层级骨骼的配置会跳过。原始文件位于 `artifacts/humanoid-rig-backup/data/units`，暂存文件位于 `artifacts/humanoid-rig-staged/data/units`，检查报告位于 `artifacts/humanoid-rig-report.json`。写入前会检查源文件哈希是否变化。

适配检查覆盖原始骨骼的世界位置、贴图及武器使用/收纳状态的位置、非骨骼数据和资源引用往返一致性。`tests/humanoid_rig_revision.gd` 检查所有层级配置，并在备份存在时对比原始与适配后的静止、移动和防御姿态；有图形窗口时还输出代表机体预览到 `artifacts/humanoid-rig-preview.png`。

## 载具骨架

战舰、地面载具和飞机同样使用父子骨骼，不套用人形骨架。现已适配 27 台战舰、18 台地面载具和 27 台飞机（共 72 台）：

- `Vehicle_Ship`：Hull → Body → 各舰炮、附件挂点。
- `Vehicle_Tank`：Chassis → Body → 各炮塔、附件挂点。
- `Vehicle_Aircraft`：Fuselage → Body → 各旋翼、武器及附件挂点。

模板会出现在编辑器的骨骼类型选择中。各单位的原有节点名称和绑定位置保留，包括现有动画使用的兼容节点；没有拆分贴图的机翼或车轮不会凭空生成可活动部件。新增根节点使用局部姿势动画，旧动画继续通过 legacy-model 兼容采样。

迁移工具为 `tools/adapt_vehicle_skeletons.gd`，默认只备份和验证，`-- --apply` 写入。备份在 `artifacts/vehicle-rig-backup`，报告为 `artifacts/vehicle-rig-report.json`。`tests/vehicle_rig_revision.gd` 验证类型模板、父子运动、贴图绑定，并在原始备份存在时对照静止、移动和左右炮塔转动。

## 动画预览

中间预览区下方选择动画，支持播放/暂停、停止归零、循环、0.25/0.5/1/2 倍速及时间轴拖动。选择“静态装配姿态”返回静止状态。骨骼连线与挂点随动画更新；暂停后仍可修改绑定并观察当前采样姿势。切换单位或配置重置预览，播放不修改保存数据。

动画使用战斗渲染器的曲线采样，读取当前单位动画、绑定及覆盖。此处预览单个动画片段，不模拟战斗状态混合、攻击事件、弹丸或音效。

MS 系列建议共用骨骼名称及父子关系，尺寸和贴图偏移使用单位覆盖，动画则按系列独立绑定。MS_06F/F2 可共享扎古系列动作；MSM 系列爪击、伸臂等动作应有独立动画集。不要为了统一骨架强制统一所有动作或将旧模型空间动画直接标记为局部空间。新动作优先围绕关节旋转，位移轨道需要根据臂长、肩宽重定向后逐帧检查。现有运行时支持 animationBindings/animationOverrides；当前编辑器仅预览，尚无自动重定向或关键帧编辑功能。
