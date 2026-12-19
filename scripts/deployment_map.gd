@tool
extends Control
@export var briefing := false
@export var selection_only := false
@export var radar := false
@export var thumbnail := false
@export var tactical_grid := false
var interaction_overlay: Node2D
var had_interaction := false
signal base_selected(index)
signal target_selected(point)
signal target_cancelled
var artillery_spec: Dictionary = {}
var target_cursor := Vector2.ZERO
var pointer_position := Vector2.ZERO
var pointer_visible := false
var selected_base := 0
var radar_world_span := 2400.0
var planned_counts: Dictionary = {}
var map: Dictionary = {}
var world
var spawn_choices: Array = []
var textures: Dictionary = {}
var cached_revision := -1
var backdrop: TextureRect
var player_marker: Node2D
var markers: Node2D
var previous_rect := Rect2()
var zoom := 1.0
var pan := Vector2.ZERO
func _ready() -> void:
	if Engine.is_editor_hint():
		map = JSON.parse_string(FileAccess.get_file_as_string("res://data/new_city.json"))
	else:
		map = get_node("/root/MapCache").map
		backdrop = TextureRect.new(); backdrop.texture = get_node("/root/MapCache").texture()
		backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		backdrop.show_behind_parent = true
		var scan := ShaderMaterial.new(); scan.shader = load("res://scripts/ui/radar_scan.gdshader"); backdrop.material = scan
		add_child(backdrop)
	if spawn_choices.is_empty(): spawn_choices = map.bases.filter(func(base): return int(base.owner) == 0)
	if not Engine.is_editor_hint() and not thumbnail:
		markers = Node2D.new(); add_child(markers); markers.draw.connect(func(): _paint_markers(markers))
	if not Engine.is_editor_hint() and not thumbnail:
		player_marker=Node2D.new();add_child(player_marker)
		player_marker.draw.connect(func():
			player_marker.draw_circle(Vector2.ZERO,4,Color("66e5aa"))
			player_marker.draw_arc(Vector2.ZERO,6,0,TAU,16,Color("c3ffe7"),1))
	interaction_overlay=Node2D.new();interaction_overlay.z_index=10;add_child(interaction_overlay)
	interaction_overlay.draw.connect(_paint_interaction)
	clip_contents = true
	resized.connect(func(): queue_redraw(); previous_rect = Rect2(); if_markers_redraw())
	queue_redraw()
func map_rect() -> Rect2:
	if radar and not Engine.is_editor_hint():
		var center := Vector2(map.width,map.height)/2
		var cache = get_node("/root/MapCache")
		var live_world = cache.world
		if is_instance_valid(live_world):
			center = live_world.camera_target.position if is_instance_valid(live_world.camera_target) else live_world.player.position
		else:
			for actor in cache.snapshot:
				if actor.player: center = actor.position; break
		var factor := size.x/maxf(1.0, radar_world_span)
		return Rect2(size/2-center*factor,Vector2(map.width,map.height)*factor)
	var scale_factor := minf(size.x / float(map.width), size.y / float(map.height)) * zoom
	var dimensions := Vector2(map.width, map.height) * scale_factor
	return Rect2((size - dimensions) / 2 + pan, dimensions)
func _draw() -> void:
	if selection_only and not Engine.is_editor_hint() and not DisplayServer.is_touchscreen_available():
		pointer_position=get_local_mouse_position();pointer_visible=Rect2(Vector2.ZERO,size).has_point(pointer_position)
	if radar:
		draw_rect(Rect2(Vector2.ONE, size-Vector2.ONE*2), Color("a0c4d5"), false, 1.5)
		for x in [-1,1]:
			for y in [-1,1]:
				var corner := size/2 + Vector2(x,y)*(size/2-Vector2.ONE*2)
				draw_polyline(PackedVector2Array([corner-Vector2(x*19,0),corner,corner-Vector2(0,y*19)]),Color("60f6f2"),3,true)
	_update_map_layout()
	if markers == null: _paint_markers(self)
	if interaction_overlay!=null:interaction_overlay.queue_redraw()
	if tactical_grid:
		var rect:=map_rect()
		for x in range(15):
			var px:=rect.position.x+rect.size.x*x/14
			draw_line(Vector2(px,rect.position.y),Vector2(px,rect.end.y),Color(0.3,0.8,0.8,0.25))
			if x<14:draw_string(get_theme_default_font(),Vector2(px+8,rect.position.y+14),str(x+1),HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color("70dcdf"))
		for y in range(10):
			var py:=rect.position.y+rect.size.y*y/9
			draw_line(Vector2(rect.position.x,py),Vector2(rect.end.x,py),Color(0.3,0.8,0.8,0.25))
			if y<9:draw_string(get_theme_default_font(),Vector2(rect.position.x+3,py+28),char(65+y),HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color("70dcdf"))

func _paint_interaction() -> void:
	if (selection_only or briefing) and pointer_visible:
		var tint:=Color("8fffe0")
		interaction_overlay.draw_arc(pointer_position,10,0,TAU,32,tint,2,true)
		for axis in [Vector2.RIGHT,Vector2.LEFT,Vector2.UP,Vector2.DOWN]:interaction_overlay.draw_line(pointer_position+axis*5,pointer_position+axis*19,tint,2,true)
	if not artillery_spec.is_empty() and is_instance_valid(world):
		var rect:=map_rect()
		var factor:=rect.size/Vector2(map.width,map.height)
		var origin: Vector2 = rect.position + world.player.position * factor
		interaction_overlay.draw_arc(origin, float(artillery_spec.range) * factor.x, 0, TAU, 64, Color("c9b780"), 2)
		var valid: bool = world.player.position.distance_to(target_cursor) <= float(artillery_spec.range)
		interaction_overlay.draw_arc(rect.position + target_cursor * factor, float(artillery_spec.get("radius", 150)) * factor.x, 0, TAU, 32, Color("c9b780") if valid else Color("d97875"), 2)

func if_markers_redraw() -> void:
	if markers != null: markers.queue_redraw()

func _update_map_layout() -> void:
	if map.is_empty(): return
	var rect := map_rect()
	if rect == previous_rect: return
	previous_rect = rect
	if markers != null:
		markers.position = rect.position
		if not radar:markers.queue_redraw()
	if backdrop != null:
		backdrop.position = rect.position; backdrop.size = rect.size
		backdrop.material.set_shader_parameter("view_min", -rect.position.y/rect.size.y if radar else 0.0)
		backdrop.material.set_shader_parameter("view_max", (size.y-rect.position.y)/rect.size.y if radar else 1.0)

func _paint_markers(canvas: CanvasItem) -> void:
	if map.is_empty(): return
	var rect := map_rect()
	if markers != null: rect.position = Vector2.ZERO
	var factor := rect.size / Vector2(map.width, map.height)
	if thumbnail: return
	var points: Array = map.points if Engine.is_editor_hint() else get_node("/root/MapCache").points
	if map.has("expedition"):
		var mission = get_node("/root/MapCache").world
		for key in map.expedition:
			var site:Dictionary=map.expedition[key]
			var pos:=rect.position+Vector2(site.x,site.y)*factor
			var done:bool=is_instance_valid(mission) and mission.operation!=null and key in mission.operation.state.done
			var tint:=Color("67d8a5") if done else (Color("7edaff") if key in ["entry0","entry1","supply"] else Color("ffca76"))
			canvas.draw_circle(pos,12,Color("142631"))
			canvas.draw_arc(pos,12,0,TAU,24,tint,2)
			canvas.draw_string(get_theme_default_font(),pos+Vector2(-12,5),tr(preload("res://scripts/maps/expedition.gd").SYMBOLS[key]),HORIZONTAL_ALIGNMENT_CENTER,24,14,tint)
	for point in map.bases + ([] if map.has("expedition") else points):
		var position_2d := rect.position + Vector2(point.x, point.y) * factor
		var owner := int(point.get("owner", -1))
		var destroyed_base: bool = not Engine.is_editor_hint() and get_node("/root/MapCache").destroyed.has("hq-" + str(point.id))
		var color := Color("67d6ee") if owner == 0 else (Color("f77878") if owner == 1 else Color("e8d19b"))
		if destroyed_base: color = Color("59636a")
		if true:
			var is_base: bool = point in map.bases
			var radius := 12.0
			if is_base:
				if tactical_grid and not destroyed_base and not Engine.is_editor_hint():
					var live=get_node("/root/MapCache").world
					if is_instance_valid(live):
						var reach:float=live.city.base_radius(point)*factor.x
						canvas.draw_circle(position_2d,reach,Color(color,0.08))
						canvas.draw_arc(position_2d,reach,0,TAU,64,Color(color,0.7),2,true)
				var shape := PackedVector2Array([Vector2(-12,12),Vector2(12,12),Vector2(12,-5),Vector2(5,-5),Vector2(5,-14),Vector2(-5,-14),Vector2(-5,-5),Vector2(-12,-5)])
				for n in range(shape.size()): shape[n] += position_2d
				canvas.draw_colored_polygon(shape, color)
			else: canvas.draw_circle(position_2d, radius, Color("29454f")); canvas.draw_arc(position_2d, radius, 0, TAU, 32, Color("b4c8ce"), 2)
			var number := preload("res://scripts/core/map_rules.gd").marker_label(map, point)
			canvas.draw_string(get_theme_default_font(), position_2d + Vector2(-5, 6), number, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color.WHITE)
			if is_base:
				var ratio:=1.0
				if not Engine.is_editor_hint():
					var live=get_node("/root/MapCache").world
					if is_instance_valid(live):
						var hq:Dictionary=live.city.buildings.get("hq-"+str(point.id),{})
						ratio=clampf(float(hq.get("hp",0))/maxf(1,float(hq.get("max_hp",1))),0,1)
				var bar:=Rect2(position_2d+Vector2(-18,18),Vector2(36,5))
				canvas.draw_rect(bar,Color("101b23"))
				canvas.draw_rect(Rect2(bar.position,Vector2(bar.size.x*ratio,bar.size.y)),Color("54bfff") if owner==0 else Color("ff6068"))
				canvas.draw_rect(bar,Color("77919a"),false,1)
			if is_base and briefing and not planned_counts.is_empty():
				var box:=Rect2(position_2d+Vector2(-25,-37),Vector2(50,17))
				canvas.draw_rect(box,Color("10232d"));canvas.draw_rect(box,color,false,1)
				canvas.draw_string(get_theme_default_font(),box.position+Vector2(3,12),tr("预定 %d") % int(planned_counts.get(str(point.id),0)),HORIZONTAL_ALIGNMENT_CENTER,44,10,color)
		else:
			canvas.draw_circle(position_2d, 7, color)
			canvas.draw_string(get_theme_default_font(), position_2d + Vector2(10, 5), tr(str(point.get("name", point.get("id", "")))), HORIZONTAL_ALIGNMENT_LEFT, -1, 15)
		if float(point.get("progress", 0)) > 0: canvas.draw_arc(position_2d, 12, -PI/2, -PI/2 + TAU * float(point.progress), 32, color, 3)
	for index in range(spawn_choices.size()):
		if map.has("expedition") and briefing:
			var choice:Dictionary=spawn_choices[index]
			var pos:=rect.position+Vector2(choice.x,choice.y)*factor
			canvas.draw_arc(pos,17,0,TAU,24,Color("78dacc"),2)
		if index == selected_base and briefing:
			var point: Dictionary = spawn_choices[index]
			var center := rect.position + Vector2(point.x, point.y) * factor
			if briefing:
				for x in [-1, 1]:
					for y in [-1, 1]:
						var corner := center + Vector2(x, y) * 19
						canvas.draw_line(corner, corner - Vector2(x * 8, 0), Color("67e5ae"), 2); canvas.draw_line(corner, corner - Vector2(0, y * 8), Color("67e5ae"), 2)
			else: canvas.draw_arc(center, 16, 0, TAU, 32, Color.WHITE, 2)
			if selection_only:
				canvas.draw_arc(center, 25, 0, TAU, 48, Color("80f6d1"), 2)
				canvas.draw_line(center + Vector2(-39, 0), center + Vector2(-17, 0), Color("80f6d1"), 2)
				canvas.draw_line(center + Vector2(17, 0), center + Vector2(39, 0), Color("80f6d1"), 2)
				canvas.draw_line(center + Vector2(0, -39), center + Vector2(0, -17), Color("80f6d1"), 2)
				canvas.draw_line(center + Vector2(0, 17), center + Vector2(0, 39), Color("80f6d1"), 2)
	if not Engine.is_editor_hint():
		for actor in get_node("/root/MapCache").snapshot:
			if actor.player: continue
			var location: Vector2 = rect.position + actor.position * factor
			canvas.draw_circle(location, 4 if actor.player else 2.5, Color("66e5aa") if actor.player else (Color("66caff") if actor.team == 0 else Color("ff7668")))
func _process(_delta):
	if Engine.is_editor_hint() or not is_visible_in_tree(): return
	var cache = get_node("/root/MapCache")
	if (briefing or selection_only or not artillery_spec.is_empty()) and not DisplayServer.is_touchscreen_available():
		var pos:=get_local_mouse_position()
		var inside:=Rect2(Vector2.ZERO,size).has_point(pos)
		if pos!=pointer_position or inside!=pointer_visible:
			pointer_position=pos;pointer_visible=inside
			if not artillery_spec.is_empty():
				var rect:=map_rect()
				target_cursor=(pos-rect.position)/rect.size*Vector2(map.width,map.height)
	if radar: _update_map_layout()
	# Pointer feedback runs at display rate without rebuilding the grid and terrain.
	var interacting := briefing or selection_only or not artillery_spec.is_empty()
	if interaction_overlay != null and (interacting or had_interaction):
		interaction_overlay.queue_redraw()
	had_interaction = interacting
	if player_marker != null:
		var live = cache.world
		player_marker.visible=is_instance_valid(live) and live.player.hp>0 and not live.player.awaiting_deployment
		if player_marker.visible:
			var rect := map_rect()
			player_marker.position=rect.position+live.player.position*rect.size/Vector2(map.width,map.height)
	if cached_revision != cache.revision:
		cached_revision = cache.revision; map = cache.map; queue_redraw(); if_markers_redraw()
func select_spawn_at(local_position: Vector2, radius: float = 42.0) -> int:
	if map.is_empty() or spawn_choices.is_empty(): return -1
	var rect := map_rect()
	var nearest := -1
	var distance := radius * radius
	for index in range(spawn_choices.size()):
		var base: Dictionary = spawn_choices[index]
		if is_instance_valid(world) and base in map.bases and not world.city.base_alive(base): continue
		var marker := rect.position + Vector2(base.x, base.y) * rect.size / Vector2(map.width, map.height)
		var squared := marker.distance_squared_to(local_position)
		if squared < distance: nearest = index; distance = squared
	if nearest >= 0:
		selected_base = nearest; base_selected.emit(nearest); queue_redraw(); if_markers_redraw()
	return nearest

func _gui_input(event: InputEvent) -> void:
	if (selection_only or briefing) and (event is InputEventMouseMotion or event is InputEventScreenDrag or event is InputEventScreenTouch):
		pointer_position = event.position
		pointer_visible = true
		if interaction_overlay != null: interaction_overlay.queue_redraw()
	if selection_only and event is InputEventScreenTouch and event.pressed:
		select_spawn_at(event.position); accept_event(); return
	if selection_only and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		select_spawn_at(event.position); accept_event(); return
	if (event is InputEventMouseMotion or event is InputEventScreenDrag) and not artillery_spec.is_empty():
		var rect := map_rect()
		target_cursor = (event.position - rect.position) / rect.size * Vector2(map.width, map.height)
		if interaction_overlay != null: interaction_overlay.queue_redraw()
	if event is InputEventMouseButton and event.pressed:
		if not artillery_spec.is_empty():
			if event.button_index == MOUSE_BUTTON_RIGHT: target_cancelled.emit(); accept_event(); return
			if event.button_index == MOUSE_BUTTON_LEFT:
				var rect := map_rect(); target_selected.emit((event.position - rect.position) / rect.size * Vector2(map.width, map.height)); accept_event(); return
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			zoom = clampf(zoom * (1.2 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2), 1, 4)
			if zoom == 1: pan = Vector2.ZERO
			queue_redraw(); accept_event()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			var rect := map_rect()
			for index in range(spawn_choices.size()):
				var base: Dictionary = spawn_choices[index]
				if is_instance_valid(world) and base in map.bases and not world.city.base_alive(base): continue
				var point := rect.position + Vector2(base.x, base.y) * rect.size / Vector2(map.width, map.height)
				if point.distance_to(event.position) < 28:
					selected_base = index; base_selected.emit(index); queue_redraw(); if_markers_redraw(); accept_event(); return
			target_selected.emit((event.position - rect.position) / rect.size * Vector2(map.width, map.height))
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		pan += event.relative; queue_redraw(); accept_event()