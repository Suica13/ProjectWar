from pathlib import Path
import re
def edit(path,fn):
 p=Path(path);p.write_text(fn(p.read_text(encoding='utf-8-sig')),encoding='utf-8')
def ui(s):
 s=s.replace('var intro_remaining := 0.0','var intro_remaining := 0.0\nvar warning_age := 0.0')
 s=s.replace('"作战开始" if intro_remaining < 2.5 else "降下准备"','"作战开始"')
 s=s.replace('var age := 6.5 - intro_remaining - 1.0','var age := world.player.Entry.DROP - intro_remaining')
 s=s.replace('intro_remaining = 6.5 if first_deployment else 0.0','intro_remaining = world.player.Entry.DROP if first_deployment else 0.0')
 s=s.replace('selection_remaining = 10.0','selection_remaining = 10.0 if first else 0.0')
 s=s.replace('\t\t_update_deployment()\n\tscore_age', '\t\t_update_deployment()\n\t\tif first_deployment and selection_remaining <= 0: _deploy()\n\twarning_age = maxf(0, warning_age-delta)\n\thud.get_node("WarningCutin").visible = warning_age > 0 and not deploying\n\tscore_age')
 s=s.replace('status.text = "%s  |  %s" % [player.model.unit.name, "防御" if player.guarding else ("推进过热" if player.boost_exhausted else "")]','status.text = ""')
 s=s.replace('var resource := "近接格斗" if data.get("type", "") == "melee" else "EN %d" % player.energy','var resource := "近接格斗" if data.get("type", "") == "melee" else ""')
 s=s.replace('resource = "%d / %d" % [player.ammo[slot], player.capacity(slot)]','resource = "%d（%d）/ %d" % [player.ammo[slot], player.capacity(slot), player.arsenal.reserves[slot]]')
 s=s.replace('\tif data.get("heat") is Dictionary: resource = "热量 %d%%" % player.arsenal.heats[slot]','')
 s=s.replace('"icon_max_width", 24','"icon_max_width", 64')
 s=s.replace('button.expand_icon = true;', 'button.self_modulate = Color("ff6868") if player.capacity(slot) > 0 and player.ammo[slot] == 0 else Color.WHITE\n\tbutton.expand_icon = true;')
 s=s.replace('\tstatus.position =', '\tfor key in ["EN", "DP", "Shield"]: hud.get_node("Vitals/"+key).hide()\n\thud.get_node("Feed").set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)\n\thud.get_node("Feed").position = Vector2(left+24,top+208)\n\thud.get_node("Feed").size = Vector2(340,110)\n\thud.get_node("Feed").horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT\n\tstatus.position =')
 start=s.index('\tif event in ["stagger", "daze", "stun", "shieldBreak", "empty"]:');end=s.index('\nfunc _kill_feed',start)
 s=s[:start]+'''	if event in ["stagger", "daze", "stun", "shieldBreak", "empty"]:
		_show_warning({"stagger":"失去平衡", "daze":"受阻", "stun":"受阻", "shieldBreak":"盾牌损毁", "empty":"补给不足"}[event], event == "stagger")

func _show_warning(message: String, danger: bool = false) -> void:
	var label: Label = hud.get_node("WarningCutin")
	label.text = "⚠" + message + "⚠"
	label.add_theme_color_override("font_color", Color("ff5757") if danger else Color("ffdb55"))
	warning_age = 2.0
''' +s[end:]
 s=s.replace('func _kill_feed(actor, attacker) -> void:', 'func _kill_feed(actor, attacker) -> void:\n\tif actor == world.player: _show_warning("机体损毁", true)')
 s=s.replace('attacker.model.unit.name if is_instance_valid(attacker)', 'attacker.pilot_label() if is_instance_valid(attacker)').replace('[killer, actor.model.unit.name]', '[killer, actor.pilot_label()]')
 return s
edit('scripts/battle_screen.gd',ui)
p=Path('scenes/battle/pages/battle_hud.tscn');s=p.read_text(encoding='utf-8');s+='''
[node name="WarningCutin" type="Label" parent="."]
visible = false
anchor_left = 0.5
anchor_right = 0.5
anchor_top = 1.0
anchor_bottom = 1.0
offset_left = -220.0
offset_right = 220.0
offset_top = -200.0
offset_bottom = -158.0
horizontal_alignment = 1
theme_override_font_sizes/font_size = 26
mouse_filter = 2
z_index = 115
''';p.write_text(s,encoding='utf-8')
edit('scripts/ui/map_cache.gd',lambda s:s.replace('SubViewport.UPDATE_ALWAYS','SubViewport.UPDATE_ONCE'))
edit('scripts/deployment_map.gd',lambda s:s.replace('if actor.player: center = actor.position; break','if actor.player: center = actor.position; break\n\t\tvar live_world = get_node("/root/MapCache").world\n\t\tif is_instance_valid(live_world): center = live_world.player.position').replace('var cache = get_node("/root/MapCache")\n\tif cached_revision','var cache = get_node("/root/MapCache")\n\tif radar: queue_redraw()\n\tif cached_revision'))
edit('scripts/combat_actor.gd',lambda s:s.replace('func _draw() -> void:', '''func pilot_label() -> String:
	return Session.pilot_name if is_player else "AI-%02d" % (actor_id + 1)

func _draw() -> void:''').replace('draw_rect(Rect2(-35, -65, 70, 4)', 'draw_string(ThemeDB.fallback_font, Vector2(-35,-73), pilot_label(), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, color)\n\tdraw_rect(Rect2(-35, -65, 70, 4)'))
