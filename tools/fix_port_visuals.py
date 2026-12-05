from pathlib import Path
p=Path('scripts/battle_screen.gd');s=p.read_text(encoding='utf8').replace('\tlayer.add_child(hud)','\thud.theme = theme\n\tlayer.add_child(hud)');s=s.replace('\tif world == null:\n\t\treturn\n\tvar font', '\tif world == null or deploying:\n\t\treturn\n\tvar font');s=s.replace('\tvar player = world.player','\tfor node in [status, weapon_bar, hud.get_node("HP"), hud.get_node("EN"), hud.get_node("Shield"), hud.get_node("Gauge")]:\n\t\tnode.visible = not deploying\n\tvar player = world.player');s=s.replace('\tdeployment.find_child("Confirm", true, false).pressed.connect(_deploy)','\tdeployment.find_child("Confirm", true, false).pressed.connect(_deploy)\n\tdeployment.find_child("Back", true, false).pressed.connect(_return_to_room)');p.write_text(s,encoding='utf8')
p=Path('scenes/battle/pages/deployment.tscn');s=p.read_text(encoding='utf8').replace('Vector2(0, 58)','Vector2(0, 46)').replace('Vector2(300, 0)','Vector2(280, 0)').replace('Vector2(280, 200)','Vector2(240, 200)');s+='\n[node name="Back" type="Button" parent="Column"]\nlayout_mode = 2\ntext = "返回离线房间"\ncustom_minimum_size = Vector2(0, 44)\n';p.write_text(s,encoding='utf8')
p=Path('scripts/deployment_map.gd');s=p.read_text(encoding='utf8').replace('str(base.id)','str(base.name)');p.write_text(s,encoding='utf8')
p=Path('tests/capture.gd');s=p.read_text(encoding='utf8').replace('world.player.is_player = false','world.player.invulnerable = 999\n\tworld.player.is_player = false');p.write_text(s,encoding='utf8')
# Real weapons attach to the current animated muzzle transform.
p=Path('scripts/combat_actor.gd');s=p.read_text(encoding='utf8');a=s.index('func shot_origin(');s=s[:a]+'''func shot_origin(weapon_id: String) -> Vector2:
	if weapon_id != "EF_BeamSaber_A":
		visual.rotation = facing
		visual.update_pose(0.0)
		return visual.muzzle_position()
	return position
''';p.write_text(s,encoding='utf8')
p=Path('scripts/gm_visual.gd');s=p.read_text(encoding='utf8').replace('get("muzzle", {})','get("muzzle", Session.weapon(primary_id).get("muzzle", {}))');p.write_text(s,encoding='utf8')