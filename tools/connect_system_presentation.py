from pathlib import Path
p=Path('scripts/components/combat_effects.gd');s=p.read_text('utf-8-sig').replace('var world','var ground_pass := false\nvar world',1).replace('func _ready() -> void: z_index = 400','func _ready() -> void: z_index = -1 if ground_pass else 400').replace('age: float) -> void:', 'age: float, opacity: float = 1.0) -> void:',1).replace('float(data.get("alpha", 1)))','float(data.get("alpha", 1))*opacity)');s=s.replace('\tfor effect in world.effects:', '''	for actor in world.actors:
		if not actor.presentation_active or actor.hp <= 0 or actor.silhouette or actor.abilities.active.get("type", "") != "overdrive": continue
		var id := "System_Red_Bot" if ground_pass else "System_Red_Top"
		render(id,actor.position+actor.visual.position,actor.facing,fmod(actor.abilities.age,duration(id)),0.64 if actor.submerged else 1.0)
	if ground_pass:
		draw_set_transform(Vector2.ZERO); return
	for effect in world.effects:''');p.write_text(s,'utf-8')
p=Path('scripts/battle_world.gd');s=p.read_text('utf-8-sig').replace('var combat_fx','var system_ground_fx\nvar combat_fx',1).replace('\tcombat_fx = load(', '\tsystem_ground_fx = load("res://scripts/components/combat_effects.gd").new(); system_ground_fx.world = self; system_ground_fx.ground_pass = true; add_child(system_ground_fx)\n\tcombat_fx = load(',1).replace('\tcombat_fx.queue_redraw()', '\tcombat_fx.queue_redraw()\n\tsystem_ground_fx.queue_redraw()');p.write_text(s,'utf-8')
p=Path('scripts/ui/screen_effects.gd');s=p.read_text('utf-8-sig');a=s.index('\t\tif actor.abilities.active.get("type", "") == "overdrive":');b=s.index('\t\treturn',a);s=s[:a]+'''		if actor.abilities.active.get("type", "") == "overdrive" and not screen.deploying and screen.intro_remaining <= 0 and actor.entry_remaining <= 0:
			var age: float = actor.abilities.age
			var image := texture("ui/system-filter/%02d.png" % (int(age * 12) % 12 + 1))
			var half := image.get_height()/2.0
			var scaled_height := half*size.x/image.get_width()
			var visible_height := minf(size.y/2,scaled_height)
			var source_height := visible_height*image.get_width()/size.x
			draw_texture_rect_region(image,Rect2(0,0,size.x,visible_height),Rect2(0,0,image.get_width(),source_height))
			draw_texture_rect_region(image,Rect2(0,size.y-visible_height,size.x,visible_height),Rect2(0,image.get_height()-source_height,image.get_width(),source_height))
			var effect: Dictionary = Catalog.effects.get(actor.abilities.active.get("effect", ""),{})
			if not effect.is_empty() and age < float(effect.duration):
				var stamp := texture(effect.texture)
				var width := stamp.get_width()/float(effect.frames)
				var frame := mini(int(effect.endFrame),int(age*float(effect.fps)))
				var ratio := minf(size.x*0.47/width,size.y*0.52/stamp.get_height())
				var dimensions := Vector2(width,stamp.get_height())*ratio
				var alpha := clampf(minf(age/0.12,(float(effect.duration)-age)/0.2),0,1)
				draw_texture_rect_region(stamp,Rect2((size-dimensions)/2,dimensions),Rect2(frame*width,0,width,stamp.get_height()),Color(1,1,1,alpha))
'''+s[b:];p.write_text(s,'utf-8')
Path('scripts/ui/system_status.gd').write_text('''extends VBoxContainer
var actor
var screen
func _process(_delta: float):
 if not is_instance_valid(actor): hide(); return
 var abilities = actor.abilities
 visible = actor.hp > 0 and actor.entry_remaining <= 0 and not screen.deploying and screen.intro_remaining <= 0 and (not abilities.active.is_empty() or abilities.charge > 0)
 if not visible: return
 var active: bool = not abilities.active.is_empty()
 var spec: Dictionary = abilities.active if active else abilities.by_id.get(abilities.charging_id,{})
 $Name.text = str(spec.get("name","SYSTEM")) + ("  %ds" % ceili(abilities.remaining) if active else "  START")
 $Progress.value = clampf(abilities.remaining/maxf(0.01,float(spec.get("duration",60))) if active else abilities.charge,0,1)*100
 $Progress.modulate = Color("e87979") if active else Color("9bdcff")
''','utf-8')
p=Path('scenes/battle/pages/battle_hud.tscn');s=p.read_text('utf-8-sig').replace('[node name="HUD"','[ext_resource type="Script" path="res://scripts/ui/system_status.gd" id="system_status"]\n\n[node name="HUD"',1);s+='''
[node name="BoostSystem" type="Button" parent="Abilities"]
layout_mode = 2
custom_minimum_size = Vector2(100, 40)
text = "H 推进系统"

[node name="SystemStatus" type="VBoxContainer" parent="."]
anchor_left = 0.5
anchor_top = 1.0
anchor_right = 0.5
anchor_bottom = 1.0
offset_left = -190.0
offset_top = -135.0
offset_right = 190.0
offset_bottom = -92.0
mouse_filter = 2
visible = false
script = ExtResource("system_status")
[node name="Name" type="Label" parent="SystemStatus"]
layout_mode = 2
text = "EXAM系统 START"
horizontal_alignment = 1
[node name="Progress" type="ProgressBar" parent="SystemStatus"]
layout_mode = 2
custom_minimum_size = Vector2(0,10)
show_percentage = false
mouse_filter = 2
''';p.write_text(s,'utf-8')
p=Path('scripts/battle_screen.gd');s=p.read_text('utf-8-sig').replace('var system_input := false','var system_input := false\nvar boost_system_input := false').replace('[["System", "system"],', '[["System", "system"], ["BoostSystem", "boost_system"],');s=s.replace('\thud.theme = theme','\thud.theme = theme\n\thud.get_node("SystemStatus").actor = world.player; hud.get_node("SystemStatus").screen = self');s=s.replace('"system": system_input or Input.is_physical_key_pressed(KEY_F),','"system": system_input or Input.is_physical_key_pressed(KEY_F), "boost_system": boost_system_input or Input.is_physical_key_pressed(KEY_H),');s=s.replace('func _clear_inputs() -> void:','func _clear_inputs() -> void:\n\tsystem_input = false; boost_system_input = false; flight_input = false; transform_input = false');s=s.replace('\thud.get_node("Abilities/System").visible = not player.abilities.find_type(["overdrive", "overboost", "fullboost"]).is_empty()', '''	for pair in [["System",false,"F"],["BoostSystem",true,"H"]]:
		var button: Button = hud.get_node("Abilities/"+str(pair[0]))
		var spec: Dictionary = player.abilities.system_spec(pair[1])
		button.visible = not spec.is_empty()
		if spec.is_empty(): continue
		button.text = str(pair[2])+" "+str(spec.name)
		if player.abilities.active.is_empty() and player.abilities.cooldown > 0: button.text += " %ds" % ceili(player.abilities.cooldown)
		button.tooltip_text = "长按 1 秒启动\\n"+str(spec.get("description",""))''');p.write_text(s,'utf-8')
