from pathlib import Path
p=Path('scripts/battle_screen.gd');s=p.read_text(encoding='utf-8').replace('var world\n','var world\nvar view_shrink := 1\nvar zoom_level := 0.8\n',1)
s=s.replace('\tworld = World.new()\n\tadd_child(world)','\tworld = $WorldView/WorldViewport/World',1)
a=s.index('\tvar layer := CanvasLayer.new()');b=s.index('\thud.draw.connect',a)
s=s[:a]+'\thud = $Layer/HUD\n\thud.theme = theme\n'+s[b:]
s=s.replace('tactical = load("res://scenes/battle/pages/tactical_map.tscn").instantiate()','tactical = $Layer/HUD/TacticalMap').replace('\thud.add_child(tactical); tactical.hide()','\ttactical.hide()')
s=s.replace('deployment = load("res://scenes/battle/pages/deployment.tscn").instantiate()\n\thud.add_child(deployment)','deployment = $Layer/HUD/Deployment')
s=s.replace('world.get_global_mouse_position()', '_aim_world_position()')
s=s.replace('world.camera.zoom = (world.camera.zoom * 1.1).clamp(Vector2.ONE * 0.4, Vector2.ONE * 1.5)','zoom_level = clampf(zoom_level * 1.1, 0.4, 1.5)\n\t\t\tworld.camera.zoom = Vector2.ONE * zoom_level / view_shrink').replace('world.camera.zoom = (world.camera.zoom / 1.1).clamp(Vector2.ONE * 0.4, Vector2.ONE * 1.5)','zoom_level = clampf(zoom_level / 1.1, 0.4, 1.5)\n\t\t\tworld.camera.zoom = Vector2.ONE * zoom_level / view_shrink')
s=s.replace('/ world.camera.zoom\n\tscope_pan','/ (world.camera.zoom * view_shrink)\n\tscope_pan')
s=s.replace('world.get_global_transform_with_canvas() * lock_target.position','(world.get_global_transform_with_canvas() * lock_target.position) * view_shrink')
s=s.replace('50 * world.camera.zoom.x','50 * zoom_level')
s=s.replace('func _apply_settings() -> void:\n','func _apply_settings() -> void:\n\tview_shrink = 2 if Session.settings.limitWorldPixels else 1\n\t$WorldView.stretch_shrink = view_shrink\n\tworld.camera.zoom = Vector2.ONE * zoom_level / view_shrink\n',1)
s+='''
func _aim_world_position() -> Vector2:
	return world.get_global_transform_with_canvas().affine_inverse() * (get_viewport().get_mouse_position() / view_shrink)

func _enter_tree() -> void:
	$WorldView/WorldViewport.world_2d = get_viewport().world_2d
'''
p.write_text(s,encoding='utf-8')
p=Path('scripts/menu.gd');s=p.read_text(encoding='utf-8').replace('const Battle = preload("res://scripts/battle_screen.gd")','const Battle = preload("res://scenes/battle/battle_screen.tscn")').replace('battle_screen = Battle.new()','battle_screen = Battle.instantiate()');p.write_text(s,encoding='utf-8')