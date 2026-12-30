extends Control
## Live battlefield pass. The host owns phase changes; clients interpolate between snapshots.
const DURATION := preload("res://scripts/network/online_battle.gd").OVERVIEW_DURATION
const Modes := preload("res://scripts/core/battle_modes.gd")
const REVEAL := DURATION - 0.45
const ICE := Color("bce7f2")
const CYAN := Color("54e3ed")
const GOLD := Color("eac47b")
const TIMES := {"day":"白昼", "night":"夜晚", "dawn":"黎明", "dusk":"黄昏"}
const SKIES := ["晴天", "雨天", "雪天", "雾天", "沙尘"]

var age := 0.0
var revealed := false
var map_name: String
var mode: String
var mode_group: String
var teams: String
var sky: String
var daylight: String
var weather: int
var in_space: bool
var bounds: Vector2
var center_ratio: float
var old_zoom: Vector2
var old_position: Vector2
var old_offset: Vector2
var show_coverage: bool
var title_font := FontVariation.new()

func setup(world, kind: int, period: String) -> void:
	name = "BattleOverview"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 100
	var city: Dictionary = Session.city
	bounds = Vector2(city.width, city.height)
	center_ratio = float(city.get("overviewY",0.5))
	map_name = tr(str(city.name))
	if map_name.begins_with("[") and "]" in map_name:
		map_name = map_name.substr(map_name.find("]")+1).strip_edges()
	var path := Modes.from_room(Session.room)
	mode_group = Modes.title(path.slice(0, 2))
	mode = tr(Modes.LABELS[path[2]])
	var counts := [0, 0]
	for actor in world.actors:
		counts[actor.team] += 1
	teams = "%02d  VS  %02d" % counts
	weather = kind
	in_space = city.get("environment") == "space"
	sky = tr("真空" if in_space else SKIES[weather])
	daylight = tr(TIMES.get(period, TIMES.day))
	title_font.base_font = get_theme_default_font()
	title_font.variation_embolden = 0.5
	show_coverage = world.city.coverage.visible
	world.city.coverage.hide()
	old_position = world.camera.position
	old_zoom = world.camera.zoom
	old_offset = world.camera.offset
	_pan(world.camera)

func advance(delta: float, world, hud: Control) -> bool:
	var net = world.network
	if net == null:
		age = minf(DURATION, age + delta)
	elif net.phase == "overview":
		# Smooth the 20 Hz snapshots without starting deployment on a local timer.
		age = clampf(age + delta, net.intro_age, net.intro_age + (0.10 if not net.authority else 0.0))
	elif net.phase != "loading":
		age = DURATION
	if age < REVEAL:
		_pan(world.camera)
	elif not revealed:
		revealed = true
		world.city.coverage.visible = show_coverage
		world.camera.position = old_position
		world.camera.zoom = old_zoom
		world.camera.offset = old_offset
		world.camera.force_update_scroll()
		hud.show()
	queue_redraw()
	return age >= DURATION and (net == null or net.phase not in ["overview","loading"])

func _pan(camera: Camera2D) -> void:
	var view := camera.get_viewport_rect().size
	# A constant fraction of the map on all resolutions, including half-resolution rendering.
	var zoom := maxf(view.x / (bounds.x * 0.36), view.y / (bounds.y * 0.78))
	if zoom <= 0: return
	var half := view / zoom / 2.0
	var t := clampf(age / (REVEAL - 0.15), 0.0, 1.0)
	t = lerpf(t, smoothstep(0.0, 1.0, t), 0.5)
	var range_x := minf(bounds.x*0.28, bounds.x*0.5-half.x)
	var center := bounds * 0.5
	center.y = clampf(bounds.y*center_ratio, half.y, bounds.y-half.y)
	center.x += lerpf(-range_x, range_x, t)
	camera.zoom = Vector2.ONE * zoom
	camera.offset = Vector2.ZERO
	camera.position = center
	camera.force_update_scroll()

func _draw() -> void:
	if revealed:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0,0,0,1.0-smoothstep(REVEAL,DURATION,age)))
		return
	var bar := ceilf(size.y * 0.046)
	draw_rect(Rect2(0,0,size.x,bar), Color.BLACK)
	draw_rect(Rect2(0,size.y-bar,size.x,bar), Color.BLACK)
	var slide := smoothstep(0.72,1.35,age) - smoothstep(4.90,5.44,age)
	if slide > 0:
		var k := minf(size.x/1600.0, size.y/900.0)
		var pos := Vector2(size.x - 42*k - 454*k*slide, size.y - bar - 32*k - 122*k)
		draw_set_transform(pos.round(),0,Vector2.ONE*k)
		_card(slide)
		draw_set_transform(Vector2.ZERO)
	var black := 1.0 - smoothstep(0.12,1.10,age) + smoothstep(5.06,REVEAL-0.12,age)
	if black > 0: draw_rect(Rect2(Vector2.ZERO,size), Color(0,0,0,black))

func _card(slide: float) -> void:
	var fade := smoothstep(0.55,1.0,slide)
	draw_rect(Rect2(0,0,454,122), Color(0.025,0.066,0.106,0.84*slide))
	draw_rect(Rect2(0,0,3,122*slide), Color(CYAN,slide))
	draw_rect(Rect2(21,68,413*slide,1), Color(ICE,0.28*slide))
	if fade <= 0: return
	var font := get_theme_default_font()
	var title_size := 34
	var group_width := ceilf(font.get_string_size(mode_group,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x)
	var title_width := 372 - group_width
	while title_size > 17 and title_font.get_string_size(map_name,HORIZONTAL_ALIGNMENT_LEFT,-1,title_size).x > title_width:
		title_size -= 1
	draw_string(title_font,Vector2(21,48),map_name,HORIZONTAL_ALIGNMENT_LEFT,title_width,title_size,Color(Color.WHITE,fade))
	draw_string(font,Vector2(406-group_width,42),mode_group,HORIZONTAL_ALIGNMENT_RIGHT,group_width,13,Color(ICE,fade))
	for i in 3:
		draw_line(Vector2(414+7*i,42),Vector2(419+7*i,31),Color(GOLD,fade),3,true)
	var alpha := fade * smoothstep(1.07,1.53,age)
	var ink := Color(Color.WHITE,alpha)
	var accent := Color(CYAN,alpha)
	var mode_size:=17
	while mode_size>11 and font.get_string_size(mode,HORIZONTAL_ALIGNMENT_LEFT,-1,mode_size).x>107: mode_size-=1
	draw_string(font,Vector2(21,103),mode,HORIZONTAL_ALIGNMENT_LEFT,107,mode_size,ink)
	draw_line(Vector2(134,85),Vector2(134,105),Color(ICE,0.4*alpha),1)
	draw_string(title_font,Vector2(142,103),teams,HORIZONTAL_ALIGNMENT_CENTER,108,18,ink)
	draw_line(Vector2(259,85),Vector2(259,105),Color(ICE,0.4*alpha),1)
	_weather_icon(Vector2(283,95),accent)
	draw_string(font,Vector2(303,103),sky,HORIZONTAL_ALIGNMENT_LEFT,61,16,ink)
	var sun := Vector2(380,95)
	if daylight == tr("夜晚"):
		draw_polyline(PackedVector2Array([sun+Vector2(-2,-9),sun+Vector2(-7,-5),sun+Vector2(-8,1),sun+Vector2(-4,7),sun+Vector2(3,8),sun+Vector2(9,3),sun+Vector2(2,3),sun+Vector2(-2,-2),sun+Vector2(-2,-9)]),accent,2,true)
	else:
		var light := Color(GOLD,alpha)
		draw_circle(sun,5,light,true,-1,true)
		for i in 8:
			var dir := Vector2.from_angle(TAU*i/8)
			draw_line(sun+dir*7,sun+dir*10,light,2,true)
	draw_string(font,Vector2(398,103),daylight,HORIZONTAL_ALIGNMENT_LEFT,54,16,ink)

func _weather_icon(p: Vector2, c: Color) -> void:
	if in_space:
		draw_circle(p,7,c,false,2,true)
		draw_line(p+Vector2(-11,6),p+Vector2(11,-6),c,2,true)
	elif weather >= 3:
		for i in 3:
			var v := p+Vector2(i*2-2,i*6-6)
			draw_line(v-Vector2(9,0),v+Vector2(9,0),c,2,true)
	else:
		draw_circle(p+Vector2(-6,-2),4,c,true,-1,true)
		draw_circle(p+Vector2(0,-5),6,c,true,-1,true)
		draw_circle(p+Vector2(6,-2),4,c,true,-1,true)
		draw_rect(Rect2(p+Vector2(-6,-4),Vector2(12,6)),c)
		if weather == 0: draw_line(p+Vector2(-8,6),p+Vector2(8,6),c,2)
		for i in 3:
			var point := p+Vector2(i*6-6,5)
			if weather == 1: draw_line(point,point+Vector2(-2,5),c,2,true)
			if weather == 2: draw_circle(point+Vector2(0,2),1.7,c,true,-1,true)
