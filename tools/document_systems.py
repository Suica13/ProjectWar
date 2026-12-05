from pathlib import Path
for file in ['scripts/battle_screen.gd','scenes/shared/settings.tscn']:
 p=Path(file);s=p.read_text('utf-8-sig').replace('F 系统 · G 飞行','长按 F 系统 · 长按 H 推进系统 · G 飞行');p.write_text(s,'utf-8')
p=Path('scenes/battle/pages/battle_hud.tscn');s=p.read_text('utf-8-sig').replace('[node name="SystemStatus" type="VBoxContainer" parent="."]','[node name="SystemStatus" type="VBoxContainer" parent="."]\nz_index = 110');p.write_text(s,'utf-8')
p=Path('README.md');s=p.read_text('utf-8-sig').replace('| 系统 / 飞行 / 变形 | 长按 F / G / T，依单位能力 |','| 系统 / 推进系统 | 长按 F / 长按 H（1 秒），依单位能力 |\n| 飞行 / 变形 | G / T，依单位能力 |');s+='''

## EXAM / HADES 与系统技能

已接通当前 0079T1 数据中的 EXAM、HADES、超限喷射和全力推进。长按 F 一秒启动主系统；拥有推进系统的单位可长按 H 单独启动，触屏有对应按钮。地面型苍白骑士可以分别使用 HADES 与全力推进，同一时间只能启用一个系统，并遵循原版共用冷却。

EXAM/HADES 保留各机体原始速度、伤害加成、25% 耐久恢复、持续耗血、10% 耐久强制结束及结束硬直；兹达的 15 秒自爆倒计时独立于显示状态和格斗压制。完整接入原版启动音效、Common_System_A 动作、机体变色、中央启动序列、12 帧屏幕滤镜、上下层持续红光和底部计时条。AI 启动时会留出连续蓄力窗口。

`tests/system_revision.gd` 验证系统生命周期、实际 AI 启动与按钮布局；`tests/capture_systems.gd` 生成 EXAM、HADES、超限喷射和全力推进原生截图。Windows 本机画面及逻辑已检查，安卓触屏按钮已接线，但安卓实机演出和音频听感未验收。
''';p.write_text(s,'utf-8')
p=Path('tests/system_revision.gd');s=p.read_text('utf-8-sig').replace(' check(events.count("systemStart")==1,', ''' enemy.invulnerable=0;enemy.shield_hp=0;enemy.guarding=false;enemy.model=enemy.model.duplicate(true);enemy.model.unit.defenses={}
 var hp:float=enemy.hp
 enemy.apply_weapon_hit({"type":"shell","areaDamage":true,"damageComponents":{"shell":1000}},a.position,a)
 var expected:float=roundf(1000*(1+(float(a.model.unit.get("attackBonuses",{}).get("shooting",0))+30)/100))
 check(is_equal_approx(hp-enemy.hp,expected),"EXAM bonus reaches actual weapon damage resolution")
 check(events.count("systemStart")==1,''');p.write_text(s,'utf-8')
