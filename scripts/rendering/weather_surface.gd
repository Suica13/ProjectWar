extends Node2D
## Sparse world-space contacts. The dense airborne field stays on the GPU.
const EnvironmentRules = preload("res://scripts/components/unit_environment.gd")
var rng := RandomNumberGenerator.new()
class Drop:
	var p: Vector2
	var t: float
	var life: float
	var wet: bool

var splashes: Array[Drop] = []
var recycled: Array[Drop] = []
var pending := 0.0

func _ready() -> void:
	z_index = 1800
	rng.randomize()

func advance(dt: float, area: Rect2, strength: float) -> void:
	visible = strength > 0
	if not visible:
		recycled.append_array(splashes)
		splashes.clear()
		return
	# Preserve alpha order without repeatedly shifting the remaining drops.
	var live := 0
	for drop in splashes:
		drop.t += dt
		if drop.t >= drop.life:
			recycled.append(drop)
		else:
			splashes[live] = drop
			live += 1
	if live < splashes.size(): splashes.resize(live)
	pending += minf(dt,0.08)*120.0*strength
	while pending >= 1.0:
		pending -= 1.0
		var p := area.position + Vector2(rng.randf(),rng.randf())*area.size
		var water := EnvironmentRules.water_at(Session.city,p)
		var splash: Drop = Drop.new() if recycled.is_empty() else recycled.pop_back()
		splash.p = p
		splash.t = 0.0
		splash.wet = water
		splash.life = 0.34 if water else 0.12
		splashes.append(splash)
	queue_redraw()

func _draw() -> void:
	for drop in splashes:
		var t: float = drop.t/drop.life
		var p: Vector2 = drop.p
		var ink := Color(0.73,0.85,0.92,(1.0-t)*0.44)
		if drop.wet:
			draw_set_transform(p,0,Vector2(1,0.56))
			draw_arc(Vector2.ZERO,2+13*t,0,TAU,14,ink,1.8)
			draw_set_transform(Vector2.ZERO)
		else:
			var y := -14*t*(1-t)
			var dx := 1.0+5.0*t
			draw_rect(Rect2(p+Vector2(-dx,y),Vector2(2,2)),ink)
			draw_rect(Rect2(p+Vector2(dx,y),Vector2(2,2)),ink)
