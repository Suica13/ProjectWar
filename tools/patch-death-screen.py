from pathlib import Path
import json,hashlib,shutil
r=Path('F:/GodotProject/project-war');src=Path('F:/ProjectWar/public/assets')
p=r/'data/import-manifest.json';manifest=json.loads(p.read_text('utf-8'));files={f['file']:f for f in manifest['files']}
for name in [f'ui/system-filter/{i:02}.png' for i in range(1,13)]+['effects/textures/DMG_1.png','effects/textures/DMG_2.png']:
 target=r/'assets'/name;target.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(src/name,target);files[name]={'file':name,'sha256':hashlib.sha256(target.read_bytes()).hexdigest()}
manifest['files']=list(files.values());p.write_text(json.dumps(manifest,ensure_ascii=False,separators=(',',':')),'utf-8')
p=r/'scripts/combat_actor.gd';s=p.read_text('utf-8').replace('var respawn_remaining := 0.0','var respawn_remaining := 0.0\nvar death_age := 0.0\nvar exploded := false')
s=s.replace('hp = attributes.hp; energy', 'death_age = 0; exploded = false; visual.show(); visual.modulate = Color.WHITE; visual.position = Vector2.ZERO\n\thp = attributes.hp; energy',1)
s=s.replace('if hp <= 0:\n\t\trespawn_remaining', '''if hp <= 0:
		death_age += delta
		if not exploded and death_age >= float(model.presentation.get("deathDelay", 2)):
			exploded = true; visual.hide(); feedback.emit(self, "explode", {})
		respawn_remaining''',1)
s=s.replace('func die(attacker) -> void:\n\thp = 0','func die(attacker) -> void:\n\tdeath_age = 0; exploded = false\n\thp = 0')
p.write_text(s,'utf-8')
p=r/'scripts/battle_world.gd';s=p.read_text('utf-8').replace('\tasset_effect("Explosion_Ground_1", actor.position)\n\tscore_changed.emit()', '\tscore_changed.emit()')
s=s.replace('if event == "ability":','if event == "explode": asset_effect(str(actor.model.unit.get("presentation", {}).get("deathEffect", "Explosion_Ground_1")), actor.position)\n\tif event == "ability":',1)
p.write_text(s,'utf-8')
p=r/'scripts/components/combat_effects.gd';s=p.read_text('utf-8').replace('\tfor flame in world.projectile_system.flames:', '''		elif not actor.exploded:
			var id := str(actor.model.presentation.get("deathElectricEffect", "Stun_1")); render(id, point, 0, fmod(time, duration(id)))
	for flame in world.projectile_system.flames:''');p.write_text(s,'utf-8')
p=r/'scripts/battle_screen.gd';s=p.read_text('utf-8').replace('KEY_E:', 'KEY_TAB:').replace('E 切换副武器', 'Tab 切换副武器')
s=s.replace('\thud.theme = theme','\thud.theme = theme\n\thud.get_node("ScreenEffects").world = world',1)
s=s.replace('if deploying:\n\t\tselection_remaining', 'hud.get_node("ScreenEffects").queue_redraw()\n\tif deploying:\n\t\tdeployment.visible = world.player.hp > 0 or world.player.death_age >= 6.24\n\t\tselection_remaining',1)
p.write_text(s,'utf-8')
p=r/'scenes/battle/pages/battle_hud.tscn';s=p.read_text('utf-8');s=s.replace('[gd_scene ', '[gd_scene ',1)
# Scene has existing external resources; increment load steps only when explicitly present.
import re
s=re.sub(r'load_steps=(\d+)',lambda m:'load_steps='+str(int(m[1])+1),s,count=1)
idx=s.index('\n[node ');s=s[:idx]+'\n[ext_resource type="Script" path="res://scripts/ui/screen_effects.gd" id="fx_screen"]\n'+s[idx:]
s+='''
[node name="ScreenEffects" type="Control" parent="."]
layout_mode = 1
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
mouse_filter = 2
z_index = 100
script = ExtResource("fx_screen")
''';p.write_text(s,'utf-8')