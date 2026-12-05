from pathlib import Path
p=Path('scripts/components/unit_motor.gd');s=p.read_text(encoding='utf-8').replace('var driving :=','var driving: bool =');p.write_text(s,encoding='utf-8')
p=Path('scripts/gm_visual.gd');s=p.read_text(encoding='utf-8').replace('int(t * 30.0)','roundi(t * 60.0)').replace('float(frame) / 30.0','float(frame) / 60.0');p.write_text(s,encoding='utf-8')
p=Path('scripts/ui/screen_effects.gd');s=p.read_text(encoding='utf-8');s=s.replace('if actor.hp > 0:\n','''if actor.hp > 0:
		if actor.stun_remaining > 0:
			var alpha := 0.35 + 0.55 * (0.5 + 0.5*sin(Time.get_ticks_msec()*0.022))
			var tint := Color(1,0.8,0.18,alpha)
			for x in range(0,int(size.x),42):
				for y in [0.0,size.y-12]: draw_colored_polygon(PackedVector2Array([Vector2(x,y),Vector2(x+22,y),Vector2(x+12,y+12),Vector2(x-10,y+12)]),tint)
			for y in range(18,int(size.y)-18,42):
				for x in [0.0,size.x-12]: draw_colored_polygon(PackedVector2Array([Vector2(x,y),Vector2(x+12,y+10),Vector2(x+12,y+32),Vector2(x,y+22)]),tint)
''');p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_screen.gd');s=p.read_text(encoding='utf-8');s=s.replace('const World =', 'const Aim = preload("res://scripts/ui/battle_aim.gd")\nconst World =');s=s.replace('var weapon_bar: HBoxContainer','var weapon_bar: VBoxContainer');s=s.replace('var zoom_level := 0.8','var zoom_level := 0.5\nvar weapon_picker := false\nvar score_age := 0.0\nvar score_total := 0.0');s=s.replace('aim = lock_target.position - world.player.position','aim = Aim.lead(world.player, lock_target) - world.player.position')
s=s.replace('"target": lock_target.position if is_instance_valid(lock_target)', '"target": Aim.lead(world.player, lock_target) if is_instance_valid(lock_target)')
a=s.index('\tvar center := get_viewport_rect().size / 2\n',s.index('func _draw_overlay'));b=s.index('\tif not touch_mode:\n\t\treturn',a)
s=s[:a]+'\tAim.draw(self)\n'+s[b:]
s=s.replace('if tactical.visible: tactical.find_child("Map", true, false).queue_redraw()','')
s=s.replace('if actor != world.player: return\n\tif event in', '''if actor != world.player: return
	if event in ["killScore", "baseScore"]:
		score_total = score_total + float(details.score) if score_age > 0 else float(details.score)
		score_age = 2.5
		hud.get_node("ScorePopup").text = ("敌机击破" if event == "killScore" else "主基地攻击") + "  +%d" % int(score_total)
	if event in''')
s=s.replace('ui_clock += delta','score_age = maxf(0, score_age-delta)\n\thud.get_node("ScorePopup").visible = score_age > 0 and not deploying\n\thud.queue_redraw()\n\tui_clock += delta')
s=s.replace('weapons[index].visible = index < mains.size()', 'weapons[index].visible = index < mains.size() and (weapon_picker or int(mains[index]) == player.slot)')
s=s.replace('if index < world.player.model.main_slots.size(): requested_slot = int(world.player.model.main_slots[index])','''if index < world.player.model.main_slots.size():
				var slot: int = world.player.model.main_slots[index]
				if slot == world.player.slot: weapon_picker = not weapon_picker
				else: requested_slot = slot; weapon_picker = false''',1)
s=s.replace('var bar: ProgressBar = hud.get_node("Vitals/" + str(pair[0]))','var bar: ProgressBar = hud.get_node("Thruster" if pair[0] == "Boost" else "Vitals/" + str(pair[0]))')
s=s.replace('bar.max_value = maxf(1, float(pair[2])); bar.value = float(pair[1])','bar.max_value = maxf(1, float(pair[2])); bar.value = float(pair[2])-float(pair[1]) if pair[0] == "Boost" else float(pair[1])')
s=s.replace('bar.get_child(0).text = "%s  %d / %d" % [pair[0], pair[1], pair[2]]','bar.get_child(0).text = ("推进器过热" if player.boost_exhausted else "推进器  %d / %d" % [bar.value,pair[2]]) if pair[0] == "Boost" else "%s  %d / %d" % [pair[0], pair[1], pair[2]]')
s=s.replace('status.position = Vector2(left + 20, top + 62)','status.position = Vector2(width - right - 235, top + 100)\n\tstatus.size = Vector2(220,80)\n\tstatus.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART')
s=s.replace('pause_button.position = Vector2(left + 16, top + 16)','pause_button.position = Vector2(width-right-100, top+16)\n\thud.get_node("MapButton").position = Vector2(width-right-100,top+60)')
s=s.replace('height - 76 - bottom','height - weapon_bar.size.y - 20 - bottom')
s=s.replace('height - (300 if touch_mode else 148) - bottom','height - (300 if touch_mode else 132) - bottom')
s=s.replace('minimap_rect = Rect2(width - 180, top + 88, 160, 100)','minimap_rect = Rect2(left+24,top+16,184,184)\n\thud.get_node("Radar").position = minimap_rect.position; hud.get_node("Radar").size = minimap_rect.size\n\thud.get_node("Radar").visible = not deploying\n\thud.get_node("Thruster").visible = not deploying')
p.write_text(s,encoding='utf-8')
p=Path('scenes/battle/pages/battle_hud.tscn');s=p.read_text(encoding='utf-8');s=s.replace('[node name="HUD"', '[ext_resource type="Script" path="res://scripts/deployment_map.gd" id="radar"]\n\n[node name="HUD"',1)
s=s.replace('name="WeaponBar" type="HBoxContainer"','name="WeaponBar" type="VBoxContainer"');s=s.replace('custom_minimum_size = Vector2(142, 58)','custom_minimum_size = Vector2(280, 44)');s=s.replace('parent="Vitals/Boost"','parent="Thruster"').replace('name="Boost" type="ProgressBar" parent="Vitals"','name="Thruster" type="ProgressBar" parent="."');s=s.replace('[node name="Thruster" type="ProgressBar" parent="."]\nlayout_mode = 2','''[node name="Thruster" type="ProgressBar" parent="."]
anchor_left = 0.5
anchor_right = 0.5
anchor_top = 1.0
anchor_bottom = 1.0
offset_left = -145.0
offset_right = 145.0
offset_top = -34.0
offset_bottom = -12.0''')
s+='''
[node name="Radar" type="Control" parent="."]
offset_left = 24.0
offset_top = 16.0
offset_right = 208.0
offset_bottom = 200.0
mouse_filter = 2
script = ExtResource("radar")

[node name="ScorePopup" type="Label" parent="."]
anchor_left = 0.5
anchor_right = 0.5
anchor_top = 1.0
anchor_bottom = 1.0
offset_left = -220.0
offset_right = 220.0
offset_top = -120.0
offset_bottom = -70.0
horizontal_alignment = 1
theme_override_colors/font_color = Color(1, 0.87, 0.4, 1)
theme_override_font_sizes/font_size = 24
mouse_filter = 2
'''
# Compact center timer and stacked team strength like the reference.
s=s.replace('offset_left = -220.0\noffset_top = 12.0\noffset_right = 220.0\noffset_bottom = 42.0','offset_left = -185.0\noffset_top = 20.0\noffset_right = -95.0\noffset_bottom = 65.0')
s=s.replace('offset_left = -210.0\noffset_right = 210.0\noffset_top = 47.0\noffset_bottom = 65.0','offset_left = -90.0\noffset_right = 185.0\noffset_top = 22.0\noffset_bottom = 42.0').replace('offset_left = -210.0\noffset_right = 210.0\noffset_top = 69.0\noffset_bottom = 87.0','offset_left = -90.0\noffset_right = 185.0\noffset_top = 46.0\noffset_bottom = 66.0')
p.write_text(s,encoding='utf-8')
