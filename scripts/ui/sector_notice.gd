extends Control
## Orders follow the authoritative sector and withdrawal deadline. No local
## timer can unlock a sector, and a late snapshot cannot replay a whole cut-in.
const Modes = preload("res://scripts/core/battle_modes.gd")
const AMBER := Color("ffbf52")
const RED := Color("ff6757")
const MINT := Color("6cf1ca")
const CYAN := Color("6bdfff")
const INK := Color("061524f5")
const REVEAL := 2.4

enum Order { NONE, HOLD, RETREAT, REGROUP, ADVANCE, DEFEND }
var order := Order.NONE
var stage := -1
var deadline := 0.0
var remaining := 0.0
var urgent := false
var direction := 1
var title := ""
var detail := ""
var _elapsed := 0.0
var _open_time := -REVEAL
var _secured_time := -REVEAL
var _age := 0.0
var _alarm_stage := -1
var _critical_stage := -1
var _screen := Vector2.ZERO
var _scale := 1.0
var _edge: GradientTexture2D

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	hide()
	set_process(false)

func sync(world, targets: PackedStringArray, enabled: bool, bounds: Vector2, factor: float) -> void:
	var front = world.breakthrough
	var actor = world.player
	var attacking: bool = actor.team == front.attacker
	var previous := order
	var in_field: bool = enabled and not world.ended and actor.hp > 0 and not actor.awaiting_deployment and actor.parked_by < 0
	var now := float(world.elapsed)
	_screen = bounds
	_scale = factor
	direction = 1 if front.attacker == 0 else -1
	if front.stage != stage:
		_open_time = -REVEAL
		_secured_time = -REVEAL
	elif deadline > 0 and front.retreat_until == 0:
		_open_time = now
	stage = front.stage
	deadline = front.retreat_until
	remaining = maxf(0, deadline - now)
	order = Order.NONE
	if deadline > 0:
		if attacking:
			order = Order.HOLD
		elif front.behind(actor):
			order = Order.RETREAT
		else:
			order = Order.REGROUP
			if previous == Order.RETREAT: _secured_time = now
	elif now - _open_time < REVEAL:
		order = Order.ADVANCE if attacking else Order.DEFEND
	urgent = order == Order.RETREAT and remaining <= 5.0
	visible = in_field and order != Order.NONE
	set_process(visible)
	if not visible: return
	# Crossing back and forth on the border must not spam the sound channel.
	if order == Order.RETREAT:
		if _alarm_stage != stage or (urgent and _critical_stage != stage):
			_alarm_stage = stage
			if urgent: _critical_stage = stage
			GameAudio.cue("warning", 0.65)
	elif previous != order and previous != Order.RETREAT:
		GameAudio.cue("ready", 0.44)
	_age = maxf(0.0, Modes.RETREAT_SECONDS - remaining) if deadline > 0 else now - _open_time
	_elapsed = now
	var names := "  /  ".join(targets)
	match order:
		Order.RETREAT:
			title = tr("战区失守") + " · " + tr("立即撤退") if _age < REVEAL else tr("立即撤退")
			detail = tr("越过黄线，否则将被击毁")
		Order.HOLD:
			title = tr("战区突破") if _age < REVEAL else tr("等待推进")
			detail = tr("战力 +%d") % Modes.REINFORCEMENTS + "   ·   " + tr("等待推进")
		Order.REGROUP:
			title = tr("战区失守") if _age < REVEAL else tr("整备防线")
			if now - _secured_time < REVEAL: title = tr("已撤至安全区")
			detail = tr("守住 %s") % names
		Order.ADVANCE, Order.DEFEND:
			title = tr("开始推进") if attacking else tr("坚守防线")
			detail = (tr("夺取 %s") if attacking else tr("守住 %s")) % names
	queue_redraw()

func _process(delta: float) -> void:
	# Only interpolate the graphic between HUD updates, never the countdown.
	_age += delta
	_elapsed += delta
	if order == Order.RETREAT or _age < REVEAL + 0.3 or deadline == 0:
		queue_redraw()

func _text(value: String, x: float, y: float, width: float, px: int, color: Color) -> void:
	var font := get_theme_default_font()
	while px > 11 and font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x > width:
		px -= 1
	var baseline := roundf(y + (font.get_ascent(px) - font.get_descent(px)) * 0.5)
	draw_string(font,Vector2(x,baseline),value,HORIZONTAL_ALIGNMENT_CENTER,width,px,color)

func _compact() -> float:
	if order not in [Order.HOLD, Order.REGROUP]: return 0.0
	return smoothstep(REVEAL-0.28, REVEAL, _age)

func clearance() -> float:
	return 70.0 + _scale * lerpf(70.0,38.0,_compact())

func _draw() -> void:
	if order == Order.NONE: return
	var danger := order == Order.RETREAT
	var opening := deadline == 0
	var accent := CYAN
	if danger: accent = RED if urgent else AMBER
	elif order == Order.REGROUP: accent = MINT
	var pulse := 0.5 + 0.5 * cos(_elapsed * TAU * (1.6 if urgent else 0.85))
	if danger: _edges(accent,pulse)
	var enter := smoothstep(0.0,0.22,_age)
	var exit := smoothstep(REVEAL-0.40,REVEAL,_age) if opening else 0.0
	var collapse := _compact()
	var radius := lerpf(215.0,148.0,collapse)
	var height := lerpf(70.0,38.0,collapse)
	var start := Vector2(size.x*0.5, 70.0 - 12.0*(1.0-enter+exit))
	draw_set_transform(start,0,Vector2.ONE*_scale)
	var alpha := (1.0-exit)*lerpf(0.4,1.0,enter)
	var r := radius * lerpf(0.87,1.0,enter)
	var cut := 10.0
	var shape := PackedVector2Array([Vector2(-r,cut),Vector2(-r+cut,0),Vector2(r,0),Vector2(r,height-cut),Vector2(r-cut,height),Vector2(-r,height),Vector2(-r,cut)])
	draw_colored_polygon(shape,Color(INK,0.95*alpha))
	draw_polyline(shape,Color(accent,alpha*0.68),1.2,true)
	if danger: draw_colored_polygon(shape,Color(accent,alpha*(0.06+pulse*0.07)))
	# Only directional orders tell players to move. Hold and defend use brackets.
	var mid := height*0.5
	var travel := fmod(_elapsed*1.4,1.0)
	for side in [-1,1]:
		var arm := lerpf(0,54,enter) * (1.0-exit)
		draw_line(Vector2(side*(r+7),mid),Vector2(side*(r+7+arm),mid),Color(accent,alpha*0.6),1.3,true)
		if danger or order == Order.ADVANCE:
			for i in 3:
				var phase: float = (i + (travel if side == direction else 1.0-travel)) / 3.0
				var x: float = side*(r+18+36*phase)
				var tip := Vector2(x+direction*8,mid)
				draw_polyline(PackedVector2Array([Vector2(x,mid-11),tip,Vector2(x,mid+11)]),Color(accent,sin(PI*phase)*alpha),3,true)
		else:
			for i in 3:
				var x: float = side*(r+13+i*9+11*enter)
				draw_line(Vector2(x,mid-6),Vector2(x,mid+6),Color(accent,(0.9-0.25*i)*alpha),3)
	if opening:
		_text(title,-r+12,22,2*r-24,26,Color(Color.WHITE,alpha))
		_text(detail,-r+12,50,2*r-24,17,Color(accent,alpha))
		draw_line(Vector2(-r+12,1),Vector2(lerpf(-r+12,r-12,enter),1),Color(accent,alpha),2)
	else:
		var timer_w := lerpf(89.0,68.0,collapse)
		var divider := r - timer_w
		var left := -r+9
		if danger:
			var warning := Vector2(-r+38,mid)
			draw_colored_polygon(PackedVector2Array([warning+Vector2(-22,18),warning+Vector2(0,-21),warning+Vector2(22,18)]),accent)
			_text("!",warning.x-15,mid+3,30,25,INK)
			left += 57
		draw_line(Vector2(divider,8),Vector2(divider,height-9),Color(accent,0.5),1)
		_text(title,left,lerpf(21,18,collapse),divider-left-6,roundi(lerpf(24,17,collapse)),Color.WHITE)
		if collapse < 0.65:
			_text(detail,left,49-23*collapse,divider-left-6,15,Color(accent,1.0-collapse/0.65))
		_text("%02ds" % maxi(1,ceili(remaining)),divider,mid-1,timer_w,roundi(lerpf(30,19,collapse)),accent)
		var full := 2.0*r-14.0
		draw_rect(Rect2(-r+2,height-5,full,4),Color("35495a"))
		draw_rect(Rect2(-r+2,height-5,full*clampf(remaining/Modes.RETREAT_SECONDS,0,1),4),accent)
	draw_set_transform(Vector2.ZERO)

func _edges(accent: Color, pulse: float) -> void:
	if not _edge:
		_edge = GradientTexture2D.new()
		_edge.width = 64
		_edge.height = 2
		_edge.fill_to = Vector2.RIGHT
		_edge.gradient = Gradient.new()
		_edge.gradient.colors = PackedColorArray([Color.WHITE,Color.TRANSPARENT])
	var span := minf(_screen.x*0.075,92.0)
	var center := Vector2(size.x/2, -get_parent().get_parent().position.y)
	for side in [-1,1]:
		draw_set_transform(center + Vector2(side*_screen.x/2,0),0,Vector2(-side,1))
		draw_texture_rect(_edge,Rect2(0,0,span,_screen.y),false,Color(accent,0.10+pulse*(0.22 if urgent else 0.10)))
		for i in range(-4,5):
			var y := _screen.y*0.5+i*18
			draw_line(Vector2(1,y+8),Vector2(10,y),Color(accent,0.42+0.45*pulse),4,true)
	draw_set_transform(Vector2.ZERO)
