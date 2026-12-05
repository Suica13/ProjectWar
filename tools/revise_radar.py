from pathlib import Path
p=Path('project.godot');s=p.read_text(encoding='utf-8');s=s.replace('[autoload]', '[autoload]\nMapCache="*res://scripts/ui/map_cache.gd"');p.write_text(s,encoding='utf-8')
p=Path('scripts/deployment_map.gd');s=p.read_text(encoding='utf-8');s=s.replace('var zoom := 1.0','var cached_revision := -1\nvar backdrop: TextureRect\nvar zoom := 1.0');s=s.replace('map = JSON.parse_string(FileAccess.get_file_as_string("res://data/new_city.json")))','map = JSON.parse_string(FileAccess.get_file_as_string("res://data/new_city.json")))')
a=s.index('\tmap = JSON.parse_string');b=s.index('\tif spawn_choices.is_empty()',a)
s=s[:a]+'''\tif Engine.is_editor_hint():
		map = JSON.parse_string(FileAccess.get_file_as_string("res://data/new_city.json")))
	else:
		map = get_node("/root/MapCache").map
		backdrop = TextureRect.new(); backdrop.texture = get_node("/root/MapCache").texture()
		backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		backdrop.show_behind_parent = true
		var scan := ShaderMaterial.new(); scan.shader = load("res://scripts/ui/radar_scan.gdshader"); backdrop.material = scan
		add_child(backdrop)
'''.replace('json")))','json"))')+s[b:]
a=s.index('\tdraw_rect(Rect2(Vector2.ZERO, size)');b=s.index('\tif not artillery_spec.is_empty()',a)
s=s[:a]+'''\tif backdrop != null:
		backdrop.position = rect.position; backdrop.size = rect.size
	if thumbnail: return
'''+s[b:]
s=s.replace('var points: Array = map.points if world == null else world.control_points','var points: Array = map.points if Engine.is_editor_hint() else get_node("/root/MapCache").points')
s=s.replace('if briefing:\n\t\t\tvar is_base:', 'if true:\n\t\t\tvar is_base:')
s=s.replace('if is_base: draw_rect(Rect2(position_2d - Vector2.ONE * radius, Vector2.ONE * radius * 2), color)', '''if is_base:
				var shape := PackedVector2Array([Vector2(-12,12),Vector2(12,12),Vector2(12,-5),Vector2(5,-5),Vector2(5,-14),Vector2(-5,-14),Vector2(-5,-5),Vector2(-12,-5)])
				for n in range(shape.size()): shape[n] += position_2d
				draw_colored_polygon(shape, color)''')
a=s.index('\tif is_instance_valid(world) and not briefing:');b=s.index('func _gui_input',a)
s=s[:a]+'''\tif not Engine.is_editor_hint():
		for actor in get_node("/root/MapCache").snapshot:
			var location: Vector2 = rect.position + actor.position * factor
			draw_circle(location, 4 if actor.player else 2.5, Color("66e5aa") if actor.player else (Color("66caff") if actor.team == 0 else Color("ff7668")))
func _process(_delta):
	if Engine.is_editor_hint() or not is_visible_in_tree(): return
	var cache = get_node("/root/MapCache")
	if cached_revision != cache.revision:
		cached_revision = cache.revision; queue_redraw()
''' +s[b:]
p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_world.gd');s=p.read_text(encoding='utf-8').replace('spatial.rebuild(actors)\n\ttransport', 'spatial.rebuild(actors)\n\tMapCache.world = self; MapCache.refresh()\n\ttransport');p.write_text(s,encoding='utf-8')
