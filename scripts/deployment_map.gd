@tool
extends Control
const BRIEFING_INSET := Vector2(2, 7)
@export var briefing := false
@export var selection_only := false
@export var radar := false
@export var thumbnail := false
@export var tactical_grid := false
@export var facility_ranges := false
var coverage_clip: Control
var coverage_layer: Node2D
var coverage_disks := []
var sweeps: Array[Polygon2D] = []
var coverage_timer := 0.0
var interaction_overlay: Node2D
var had_interaction := false
signal base_selected(index)
signal target_selected(point)
signal target_cancelled
var artillery_spec: Dictionary = {}
var target_cursor := Vector2.ZERO
var pad_aim := false
var pointer_position := Vector2.ZERO
var pointer_visible := false
var selected_base := 0
var radar_world_span := 2400.0
var planned_counts: Dictionary = {}
var transport_route: Dictionary = {}
var transport_progress := 0.0
var selection_locked := false
const TRANSPORT_ICON := [
	Vector2(14,0), Vector2(10,2.6), Vector2(4,2.6), Vector2(-3,12), Vector2(-6,12),
	Vector2(-3,2.6), Vector2(-9,2), Vector2(-12,5), Vector2(-14,5), Vector2(-13,0),
	Vector2(-14,-5), Vector2(-12,-5), Vector2(-9,-2), Vector2(-3,-2.6),
	Vector2(-6,-12), Vector2(-3,-12), Vector2(4,-2.6), Vector2(10,-2.6), Vector2(14,0)
]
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
		if facility_ranges:
			coverage_clip = Control.new()
			coverage_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			coverage_clip.clip_contents = true
			add_child(coverage_clip)
			coverage_layer = Node2D.new()
			coverage_clip.add_child(coverage_layer)
			coverage_layer.draw.connect(_draw_coverage)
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
func artillery_radius() -> float:
	return float(artillery_spec.range) * 1.25

func map_rect() -> Rect2:
	if not artillery_spec.is_empty() and is_instance_valid(world):
		var scale_px := minf(size.x,size.y) / maxf(1.0,2.0 * artillery_radius())
		return Rect2(size*0.5 - world.player.position*scale_px,Vector2(map.width,map.height)*scale_px)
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
	var available := size - BRIEFING_INSET * 2 if briefing and not selection_only else size
	var scale_factor := minf(available.x / float(map.width), available.y / float(map.height)) * zoom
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

func transport_label() -> String:
	if transport_route.is_empty(): return ""
	var rules = preload("res://scripts/core/map_rules.gd")
	var source: String = rules.marker_label(map,{"id":transport_route.source})
	var destination: String = rules.marker_label(map,{"id":transport_route.id})
	return tr("主基地 %s  →  %s 号据点") % [source,destination]

func draw_transport_status(button: Button) -> void:
	if not transport_route.has("start"): return
	var accent := Color("61f5d6")
	button.draw_set_transform(Vector2(23,button.size.y * 0.5 - 2),0,Vector2.ONE*0.7)
	_draw_aircraft(button,accent)
	button.draw_set_transform(Vector2.ZERO)
	var track := Rect2(8,button.size.y-7,button.size.x-16,4)
	button.draw_rect(track,Color("2b4d5a"))
	track.size.x *= transport_progress
	button.draw_rect(track,accent)

func _draw_aircraft(canvas: CanvasItem,tint: Color) -> void:
	var plane := PackedVector2Array(TRANSPORT_ICON)
	canvas.draw_polyline(plane,Color("04191f"),3,true)
	plane.resize(plane.size()-1)
	canvas.draw_colored_polygon(plane,tint)

func _paint_transport() -> void:
	var rect := map_rect()
	var factor := rect.size / Vector2(map.width,map.height)
	var start: Vector2 = rect.position + transport_route.origin * factor
	var end: Vector2 = rect.position + transport_route.target * factor
	var direction := start.direction_to(end)
	var inset := minf(14.0,start.distance_to(end)*0.25)
	start += direction*inset
	end -= direction*inset
	var location := start.lerp(end,transport_progress)
	if location.distance_squared_to(end) > 1:
		interaction_overlay.draw_dashed_line(location,end,Color("08222bd9"),4,5)
		interaction_overlay.draw_dashed_line(location,end,Color("a1fbf4"),2,5)
	if not transport_route.has("start"): return
	if start.distance_squared_to(location) > 1:
		interaction_overlay.draw_line(start,location,Color("082a39"),5,true)
		interaction_overlay.draw_line(start,location,Color("52fadc"),2.5,true)
	interaction_overlay.draw_set_transform(location,direction.angle())
	_draw_aircraft(interaction_overlay,Color("eefaff"))
	interaction_overlay.draw_set_transform(Vector2.ZERO)

func _paint_interaction() -> void:
	if briefing and not transport_route.is_empty(): _paint_transport()
	if (selection_only or briefing) and pointer_visible and not selection_locked:
		var tint:=Color("8fffe0")
		interaction_overlay.draw_arc(pointer_position,10,0,TAU,32,tint,2,true)
		for axis in [Vector2.RIGHT,Vector2.LEFT,Vector2.UP,Vector2.DOWN]:interaction_overlay.draw_line(pointer_position+axis*5,pointer_position+axis*19,tint,2,true)
	if not artillery_spec.is_empty() and is_instance_valid(world):
		var rect:=map_rect()
		var factor:=rect.size/Vector2(map.width,map.height)
		var origin: Vector2 = rect.position + world.player.position * factor
		if "engineering" in world and world.engineering!=null:
			var radius:float = world.engineering.Plans.INTERCEPT_RADIUS*factor.x
			for point in world.engineering.hostile_coverage():
				var center:Vector2 = rect.position+point*factor
				interaction_overlay.draw_circle(center,radius,Color("ff8a4029"))
				interaction_overlay.draw_arc(center,radius,0,TAU,64,Color("ff9556"),2)
				interaction_overlay.draw_circle(center,5,Color("ff9556"))
		interaction_overlay.draw_arc(origin, float(artillery_spec.range) * factor.x, 0, TAU, 64, Color("c9b780"), 2)
		var rules = preload("res://scripts/core/launcher_rules.gd")
		var excluded: float = rules.mortar_min(artillery_spec) * factor.x
		if excluded > 0:
			interaction_overlay.draw_circle(origin, excluded, Color("f0646420"))
			interaction_overlay.draw_arc(origin, excluded, 0, TAU, 64, Color("f06464"), 2)
		var valid: bool = rules.mortar_in_range(artillery_spec, world.player.position.distance_to(target_cursor))
		var cursor := rect.position + target_cursor * factor
		if pad_aim:
			for axis in [Vector2.RIGHT,Vector2.DOWN]:
				interaction_overlay.draw_line(cursor-axis*6,cursor+axis*6,Color("102030"),4)
				interaction_overlay.draw_line(cursor-axis*6,cursor+axis*6,Color("7de4d4"),2)
		interaction_overlay.draw_arc(cursor, float(artillery_spec.get("radius", 150)) * factor.x, 0, TAU, 32, Color("c9b780") if valid else Color("d97875"), 2)

func if_markers_redraw() -> void:
	if markers != null: markers.queue_redraw()

func _update_map_layout() -> void:
	if map.is_empty(): return
	var rect := map_rect()
	if rect == previous_rect: return
	previous_rect = rect
	if coverage_clip != null:
		coverage_clip.position = rect.position
		coverage_clip.size = rect.size
		coverage_layer.queue_redraw()
		_sync_sweeps()
	if markers != null:
		markers.position = rect.position
		if not radar:markers.queue_redraw()
	if backdrop != null:
		backdrop.position = rect.position; backdrop.size = rect.size
		backdrop.material.set_shader_parameter("view_min", -rect.position.y/rect.size.y if radar else 0.0)
		backdrop.material.set_shader_parameter("view_max", (size.y-rect.position.y)/rect.size.y if radar else 1.0)

func _refresh_coverage() -> void:
	var disks := []
	if is_instance_valid(world) and world.engineering != null and is_instance_valid(world.player):
		disks = world.engineering.tactical_coverage(world.player.team)
	if disks != coverage_disks:
		coverage_disks = disks
		coverage_layer.queue_redraw()
		_sync_sweeps()

const FRIENDLY_RANGE := Color("48adff")
const HOSTILE_RANGE := Color("ff565e")

# Build the fan once per radar. During a sweep only the transform changes.
func _sync_sweeps() -> void:
	if map.is_empty(): return
	var scale_px: float = coverage_clip.size.x / float(map.width)
	var count := 0
	for disk in coverage_disks:
		if disk.kind != "radar": continue
		if count == sweeps.size():
			var fan := Polygon2D.new()
			var points := PackedVector2Array([Vector2.ZERO])
			var tint := PackedColorArray([Color(1,1,1,0.11)])
			for i in 19:
				points.append(Vector2.from_angle((i - 18) * 0.04))
				tint.append(Color(1,1,1,0.24 * i / 18.0))
			fan.polygon = points
			fan.vertex_colors = tint
			var ray := Line2D.new()
			ray.points = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT])
			ray.default_color = Color(1,1,1,0.78)
			fan.add_child(ray)
			coverage_clip.add_child(fan)
			sweeps.append(fan)
		var sweep := sweeps[count]
		var radius := maxf(1.0, disk.radius * scale_px)
		sweep.position = disk.center * scale_px
		sweep.scale = Vector2.ONE * radius
		sweep.modulate = FRIENDLY_RANGE if disk.ally else HOSTILE_RANGE
		sweep.get_child(0).width = 1.4 / radius
		count += 1
	while sweeps.size() > count:
		sweeps.pop_back().queue_free()

func _draw_coverage() -> void:
	if map.is_empty(): return
	var scale_px: float = coverage_clip.size.x / float(map.width)
	for disk in coverage_disks:
		var center: Vector2 = disk.center * scale_px
		var radius: float = disk.radius * scale_px
		var scan: bool = disk.kind == "radar"
		var color := FRIENDLY_RANGE if disk.ally else HOSTILE_RANGE
		coverage_layer.draw_circle(center,radius,Color(color,0.065 if scan else 0.11))
		if scan:
			coverage_layer.draw_arc(center,radius,0,TAU,112,Color(color,0.86),1.6,true)
		else:
			var segments := PackedVector2Array()
			var count := clampi(roundi(radius*TAU/10),12,128)
			for i in count:
				segments.append(center + Vector2.from_angle(i*TAU/count)*radius)
				segments.append(center + Vector2.from_angle((i+0.64)*TAU/count)*radius)
			coverage_layer.draw_multiline(segments,color,2.0,true)
		coverage_layer.draw_circle(center,7,Color("071621ed"))
		if scan:
			coverage_layer.draw_arc(center,5,0,TAU,22,color,1.5,true)
			coverage_layer.draw_line(center,center+Vector2(3,-4),color,2,true)
			coverage_layer.draw_circle(center,1.6,color)
		else:
			coverage_layer.draw_polyline(PackedVector2Array([center+Vector2(-4,2),center+Vector2(0,-3),center+Vector2(4,2)]),color,2.2,true)

# Both the briefing and the tactical map use the actual mirrored sector bounds.
# The minimap only needs the active line and the withdrawal direction.
func _paint_front(canvas: CanvasItem, rect: Rect2, live) -> void:
	var front = live.breakthrough
	var sx := rect.size.x/float(map.width)
	var dir := 1 if front.attacker == 0 else -1
	var next_line := rect.position.x+sx*float(front.depth(map.sectors[front.stage]))
	var attack: bool = live.player.team == front.attacker
	var withdraw: bool = front.retreat_until>0
	var gold := Color("ffd069")
	for index in range(map.sectors.size()-1):
		var a := rect.position.x+sx*float(front.depth(map.sectors[index]))
		var b := rect.position.x+sx*float(front.depth(map.sectors[index+1]))
		var zone := Rect2(minf(a,b),rect.position.y,absf(a-b),rect.size.y)
		var active: bool = index == front.stage
		if active:
			canvas.draw_rect(zone,Color(gold,0.09))
			canvas.draw_rect(zone,Color(gold,0.65),false,1.5)
		elif not radar:
			canvas.draw_rect(zone,Color("05101b63"))
		if radar or not (briefing or tactical_grid) or zone.size.x < 70: continue
		var color := gold if active else Color("8297a5")
		var badge := Rect2(zone.get_center().x-27,zone.position.y+6,54,20)
		canvas.draw_rect(badge,Color("071a2bea"))
		canvas.draw_rect(badge,color,false,1)
		canvas.draw_string(get_theme_default_font(),badge.position+Vector2(0,15),"%02d"%(index+1),HORIZONTAL_ALIGNMENT_CENTER,54,14,color)
		if active:
			var tip := badge.get_center()+Vector2(dir*20,0)
			canvas.draw_polyline(PackedVector2Array([tip+Vector2(-5*dir,-5),tip,tip+Vector2(-5*dir,5)]),color,2,true)
	if not withdraw: return
	var line := Vector2(next_line,rect.position.y)
	canvas.draw_dashed_line(line,line+Vector2(0,rect.size.y),gold,3,8)
	if attack: return
	var danger := Rect2(rect.position.x if dir==1 else next_line,rect.position.y,absf(next_line-(rect.position.x if dir==1 else rect.end.x)),rect.size.y)
	canvas.draw_rect(danger,Color("ee55452e"))
	for i in 5:
		var tip := line+Vector2(14*dir,rect.size.y*(i+0.5)/5.0)
		canvas.draw_polyline(PackedVector2Array([tip+Vector2(-6*dir,-6),tip,tip+Vector2(-6*dir,6)]),gold,2.5,true)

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
	if map.has("sectors") and not Engine.is_editor_hint():
		var live=get_node("/root/MapCache").world
		if is_instance_valid(live) and live.breakthrough != null:
			_paint_front(canvas,rect,live)
	for point in map.bases + ([] if map.has("expedition") else points):
		var position_2d := rect.position + Vector2(point.x, point.y) * factor
		var owner := int(point.get("owner", -1))
		var destroyed_base: bool = not Engine.is_editor_hint() and get_node("/root/MapCache").destroyed.has("hq-" + str(point.id))
		var color := Color("67d6ee") if owner == 0 else (Color("f77878") if owner == 1 else Color("e8d19b"))
		if destroyed_base: color = Color("59636a")
		if point.has("sector"):
			if not point.get("locked",true):
				var danger := preload("res://scripts/components/breakthrough.gd").under_attack(point)
				if danger:
					for corner in 4:
						var start := PI * 0.5 * corner
						canvas.draw_arc(position_2d,17,start+0.11,start+PI*0.5-0.11,10,Color("ffb24a"),3,true)
				else:
					canvas.draw_arc(position_2d,16,0,TAU,32,Color("ffcf64"),2,true)
			elif int(point.sector)>=0:
				color=color.lerp(Color("53626c"),0.62)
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
				if briefing and not selection_only:
					var square := Rect2(position_2d-Vector2(13,13),Vector2(26,26))
					canvas.draw_rect(square,Color("0c2029"))
					canvas.draw_rect(square,Color(color,0.24))
					canvas.draw_rect(square,color,false,2)
				else:
					var shape := PackedVector2Array([Vector2(-12,12),Vector2(12,12),Vector2(12,-5),Vector2(5,-5),Vector2(5,-14),Vector2(-5,-14),Vector2(-5,-5),Vector2(-12,-5)])
					for n in range(shape.size()): shape[n] += position_2d
					canvas.draw_colored_polygon(shape, color)
			elif briefing and not selection_only:
				var chosen := str(transport_route.get("id","")) == str(point.id)
				var tint := Color("5effda") if chosen else color if owner>=0 else Color("b4c8ce")
				canvas.draw_circle(position_2d,radius,Color("10534f") if chosen else Color("183441"))
				canvas.draw_arc(position_2d,radius,0,TAU,32,tint,2,true)
			else:
				canvas.draw_circle(position_2d,radius,Color("29454f"))
				canvas.draw_arc(position_2d,radius,0,TAU,32,color if point.has("sector") else Color("b4c8ce"),2)
			var number := preload("res://scripts/core/map_rules.gd").marker_label(map, point)
			canvas.draw_string(get_theme_default_font(),position_2d+Vector2(-13,6),number,HORIZONTAL_ALIGNMENT_CENTER,26,17,Color.WHITE)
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
			if (is_base or point.get("sector",0)==-1) and briefing and planned_counts.has(str(point.id)) and is_instance_valid(world) and owner == world.player.team:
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
		var battlefield = get_node("/root/MapCache").world
		if is_instance_valid(battlefield) and "strategic" in battlefield and battlefield.strategic != null:
			var support = battlefield.strategic
			var radius: float = support.BLAST_RADIUS*factor.x
			for device in support.devices:
				if device.carrier != null or not support.visible_signal(device.position): continue
				var pos: Vector2 = rect.position+device.position*factor
				_paint_blast_zone(canvas,pos,radius,device.fuse >= 0)
				canvas.draw_rect(Rect2(pos-Vector2(4,5),Vector2(8,10)),Color("ffce72"))
			for b in support.bursts:
				if b.age < support.ACTIVE_SECONDS and support.visible_signal(b.center):
					_paint_blast_zone(canvas,rect.position+b.center*factor,radius,true)
		for actor in get_node("/root/MapCache").snapshot:
			if actor.player: continue
			var location: Vector2 = rect.position + actor.position * factor
			var tint := Color("66caff") if actor.team == 0 else Color("ff7668")
			if actor.get("expires",0.0) > 0:
				canvas.draw_arc(location,3.5,0,TAU,12,Color(tint,0.6),1.4,true)
			else:
				canvas.draw_circle(location,2.5,tint)

func _paint_blast_zone(canvas:CanvasItem,center:Vector2,radius:float,armed:bool):
	var tint := Color("ff5946") if armed else Color("ffc268")
	canvas.draw_circle(center,radius,Color(tint,0.15 if armed else 0.045))
	var dots := 72 if radar else 152
	for i in dots:
		canvas.draw_circle(center+Vector2.from_angle(TAU*i/dots)*radius,1.7 if armed else 1.2,tint)

const Interference = preload("res://scripts/ui/map_interference.gd")
var interference: Interference
func _interference(live):
	var support = live.strategic if is_instance_valid(live) and "strategic" in live else null
	if support == null or support.remaining <= 0:
		if interference != null: interference.hide()
		return
	var rect := map_rect()
	var area := rect.intersection(Rect2(Vector2.ZERO,size))
	if not area.has_area() or map.is_empty() or map.width <= 0 or map.height <= 0:
		if interference != null: interference.hide()
		return
	if interference == null:
		interference = Interference.new()
		add_child(interference)
	var factor := rect.size/Vector2(map.width,map.height)
	var offset := rect.position-area.position
	interference.display(area,offset+support.field*factor,offset+support.previous_field*factor,
		support.previous_remaining>0,support.FIELD_RADIUS*factor.x,radar and support.jammed(live.player.position))

func _process(_delta):
	if Engine.is_editor_hint() or not is_visible_in_tree(): return
	var cache = get_node("/root/MapCache")
	if coverage_layer != null:
		for sweep in sweeps:
			sweep.rotation += _delta * TAU / 3.5
		coverage_timer -= _delta
		if coverage_timer <= 0:
			coverage_timer = 0.2
			_refresh_coverage()
	if not thumbnail: _interference(cache.world)
	if (briefing or selection_only or not artillery_spec.is_empty()) and not DisplayServer.is_touchscreen_available():
		var pos:=get_local_mouse_position()
		var inside:=Rect2(Vector2.ZERO,size).has_point(pos)
		if pos!=pointer_position or inside!=pointer_visible:
			pointer_position=pos;pointer_visible=inside
			if not artillery_spec.is_empty() and not pad_aim:
				var rect:=map_rect()
				target_cursor=(pos-rect.position)/rect.size*Vector2(map.width,map.height)
	if radar: _update_map_layout()
	elif not artillery_spec.is_empty() and previous_rect != map_rect():
		_update_map_layout()
		queue_redraw()
	# Pointer feedback runs at display rate without rebuilding the grid and terrain.
	var interacting := briefing or selection_only or not artillery_spec.is_empty()
	if interaction_overlay != null and (interacting or had_interaction):
		interaction_overlay.queue_redraw()
	had_interaction = interacting
	if player_marker != null:
		var live = cache.world
		player_marker.visible=is_instance_valid(live) and live.player.hp>0 and not live.player.awaiting_deployment
		if player_marker.visible:
			# The radar has already resolved the current camera target in _update_map_layout.
			var rect := previous_rect if radar else map_rect()
			var center: Vector2 = rect.position + live.player.position * rect.size / Vector2(map.width,map.height)
			if player_marker.position != center: player_marker.position = center
	if cached_revision != cache.revision:
		cached_revision = cache.revision; map = cache.map; queue_redraw(); if_markers_redraw()
func select_spawn_at(local_position: Vector2, radius: float = 42.0) -> int:
	if selection_locked or map.is_empty() or spawn_choices.is_empty(): return -1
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
	if briefing and selection_locked:
		accept_event()
		return
	if briefing and not selection_only and event is InputEventScreenTouch and event.pressed and not event.canceled:
		select_spawn_at(event.position,32)
		accept_event()
		return
	if (selection_only or briefing) and (event is InputEventMouseMotion or event is InputEventScreenDrag or event is InputEventScreenTouch):
		pointer_position = event.position
		pointer_visible = true
		if interaction_overlay != null: interaction_overlay.queue_redraw()
	if selection_only and event is InputEventScreenTouch and event.pressed:
		select_spawn_at(event.position); accept_event(); return
	if selection_only and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		select_spawn_at(event.position); accept_event(); return
	if event is InputEventScreenTouch and event.pressed and not event.canceled and not artillery_spec.is_empty():
		var rect := map_rect()
		target_selected.emit((event.position - rect.position) / rect.size * Vector2(map.width, map.height))
		accept_event()
		return
	if (event is InputEventMouseMotion or event is InputEventScreenDrag) and not artillery_spec.is_empty():
		var rect := map_rect()
		target_cursor = (event.position - rect.position) / rect.size * Vector2(map.width, map.height)
		if interaction_overlay != null: interaction_overlay.queue_redraw()
	if event is InputEventMouseButton and event.pressed:
		if not artillery_spec.is_empty():
			if event.button_index == MOUSE_BUTTON_RIGHT: target_cancelled.emit(); accept_event(); return
			if event.button_index == MOUSE_BUTTON_LEFT:
				var rect := map_rect(); target_selected.emit((event.position - rect.position) / rect.size * Vector2(map.width, map.height)); accept_event(); return
			return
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
	if artillery_spec.is_empty() and event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		pan += event.relative; queue_redraw(); accept_event()
