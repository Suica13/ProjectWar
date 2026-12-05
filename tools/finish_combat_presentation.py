from pathlib import Path
p=Path('scripts/ui/screen_effects.gd');s=p.read_text(encoding='utf-8');a=s.index('\t\tif actor.stun_remaining > 0:');b=s.index('\t\tif actor.abilities.active',a);s=s[:a]+'''\t\tif actor.boosting:
			var strength := 0.15 + 0.15*exp(-actor.motor.boost_age*4)
			for i in range(40):
				var direction := Vector2.from_angle(i*2.39996323)
				var phase := fmod(world.elapsed*1.5+i*0.61803399,1)
				var edge := minf((size.x/2+80)/maxf(0.01,absf(direction.x)),(size.y/2+90)/maxf(0.01,absf(direction.y)))
				var r := edge*(0.64+phase*0.35)
				draw_line(size/2+direction*r,size/2+direction*(r+65+phase*90),Color(0.76,0.91,0.98,strength*sin(phase*PI)),2,true)
		if actor.stun_remaining > 0:
			var tint := Color("ffce24") if sin(world.elapsed*PI*3) > -0.25 else Color("856b15")
			var thick := 12.0 if actor.health.knocked_down else 5.0
			var length := 250.0 if actor.health.knocked_down else 110.0
			for x in [0.0,size.x]:
				for y in [0.0,size.y]:
					draw_rect(Rect2(x-length if x > 0 else 0,y-thick if y > 0 else 0,length,thick),tint)
					draw_rect(Rect2(x-thick if x > 0 else 0,y-length if y > 0 else 0,thick,length),tint)
			if actor.health.knocked_down:
				for x in [22.0,size.x-32]:
					for y in range(int(size.y/2)-120,int(size.y/2)+120,30): draw_rect(Rect2(x,y,10,18),tint)
''' +s[b:];p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_world.gd');s=p.read_text(encoding='utf-8').replace('"landing": "Landing_1",','');s=s.replace('for effect in details.get("effects", []): asset_effect(effect, actor.position + Vector2.from_angle(actor.facing) * 80, actor.facing)', '''var components: Dictionary = details.get("weapon",{}).get("damageComponents",{})
		if float(components.get("meleeBeam",0)) <= 0 and float(components.get("beam",0)) <= 0:
			for effect in details.get("effects", []): asset_effect(effect, actor.position + Vector2.from_angle(actor.facing) * 80, actor.facing)''');s=s.replace('combat_event.emit(actor, event, details)','combat_event.emit(actor, event, details)\n\tif event in ["landing","boostStart"] and propulsion_fx != null: propulsion_fx.burst(actor,event)');p.write_text(s,encoding='utf-8')
p=Path('scripts/components/propulsion_effects.gd');s=p.read_text(encoding='utf-8');s=s.replace('var trails: Array = []','var trails: Array = []\nvar bursts: Array = []');s=s.replace('func step(delta):','''func burst(actor,event):
 if not actor.presentation_active or not Session.settings.particles or actor.motor.tank: return
 if bursts.size() >= 64: bursts.pop_front()
 bursts.append({"point":actor.position,"age":0.0,"ignition":event=="boostStart","angle":actor.facing})
func step(delta):
 for i in range(bursts.size()-1,-1,-1):
  bursts[i].age += delta
  if bursts[i].age > 0.65: bursts.remove_at(i)''');s=s.replace('for p in trails:\n', '''for burst in bursts:
  var fade: float = pow(1-burst.age/0.65,2)
  for i in range(12):
   var direction := Vector2.from_angle(i*TAU/12)
   var center: Vector2 = burst.point + direction*(10+burst.age*95)
   for layer in range(4,0,-1): draw_circle(center,layer*(3+burst.age*5),Color(0.55,0.58,0.53,fade*0.035),true,-1,true)
 for p in trails:
''');p.write_text(s,encoding='utf-8')
p=Path('scripts/components/unit_abilities.gd');s=p.read_text(encoding='utf-8');s=s.replace('if actor.order_boost and not boost_held:', 'if actor.order_boost and not boost_held and not actor.arsenal.action_locked() and actor.stun_remaining <= 0:');s=s.replace('if actor.stun_remaining > 0: charge = 0; flying = false; return','if actor.stun_remaining > 0: charge = 0; flying = false; return\n\tif actor.arsenal.action_locked(): charge = 0; return');s=s.replace('actor.elevation = lerpf(actor.elevation, height, minf(1, delta * 5))','var previous_height: float = actor.elevation\n\tactor.elevation = lerpf(actor.elevation, height, minf(1, delta * 5))\n\tif previous_height > 1.5 and actor.elevation <= 1.5: actor.feedback.emit(actor,"landing",{})');p.write_text(s,encoding='utf-8')
p=Path('scripts/deployment_map.gd');s=p.read_text(encoding='utf-8').replace('@export var briefing := false','@export var briefing := false\n@export var radar := false');s=s.replace('var scale_factor := minf(size.x / 9600.0, size.y / 6000.0) * zoom','''if radar and not Engine.is_editor_hint():
		var center := Vector2(4800,3000)
		for actor in get_node("/root/MapCache").snapshot:
			if actor.player: center = actor.position; break
		var factor := size.x/2400.0
		return Rect2(size/2-center*factor,Vector2(9600,6000)*factor)
	var scale_factor := minf(size.x / 9600.0, size.y / 6000.0) * zoom''');s=s.replace('if index == selected_base:', 'if index == selected_base and briefing:');p.write_text(s,encoding='utf-8')
p=Path('scenes/battle/pages/battle_hud.tscn');s=p.read_text(encoding='utf-8').replace('script = ExtResource("radar")','script = ExtResource("radar")\nradar = true');s=s.replace('[node name="Column" type="VBoxContainer" parent="Clash"]','''[node name="OwnPortrait" type="TextureRect" parent="Clash"]
layout_mode = 2
custom_minimum_size = Vector2(64,64)
expand_mode = 1
stretch_mode = 5
mouse_filter = 2

[node name="EnemyPortrait" type="TextureRect" parent="Clash"]
layout_mode = 2
custom_minimum_size = Vector2(64,64)
expand_mode = 1
stretch_mode = 5
mouse_filter = 2

[node name="Column" type="VBoxContainer" parent="Clash"]''')
# A PanelContainer overlays direct children; give portraits independent anchors and inset center column.
s=s.replace('[node name="Clash" type="PanelContainer"','[node name="Clash" type="Panel"');s=s.replace('layout_mode = 2\ncustom_minimum_size = Vector2(64,64)','offset_left = 8.0\noffset_top = 22.0\noffset_right = 72.0\noffset_bottom = 86.0\ncustom_minimum_size = Vector2(64,64)',1)
a=s.index('[node name="EnemyPortrait"');b=s.index('[node name="Column" type="VBoxContainer" parent="Clash"]',a);part=s[a:b].replace('layout_mode = 2','offset_left = 408.0\noffset_top = 22.0\noffset_right = 472.0\noffset_bottom = 86.0');s=s[:a]+part+s[b:]
s=s.replace('[node name="Column" type="VBoxContainer" parent="Clash"]\nlayout_mode = 2','[node name="Column" type="VBoxContainer" parent="Clash"]\noffset_left = 80.0\noffset_right = 400.0\noffset_top = 8.0\noffset_bottom = 112.0');s=s.replace('custom_minimum_size = Vector2(440, 24)','custom_minimum_size = Vector2(300, 24)');p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_screen.gd');s=p.read_text(encoding='utf-8');s=s.replace('var record: Dictionary = player.clash.record','''var record: Dictionary = player.clash.record
		var opponent = record.b if record.a == player else record.a
		clash_panel.get_node("OwnPortrait").texture = load(Catalog.index[player.model.unit.id].icon)
		clash_panel.get_node("EnemyPortrait").texture = load(Catalog.index[opponent.model.unit.id].icon)''');s=s.replace('impact = 1.0 if event == "hit" else 0.45','impact = 1.0 if event == "hit" else (0.45 if event == "shieldHit" else 0.0)');p.write_text(s,encoding='utf-8')
