extends Node2D
## Sparse world-space contacts. The dense airborne field stays on the GPU.
const EnvironmentRules = preload("res://scripts/components/unit_environment.gd")
var rng := RandomNumberGenerator.new()
var splashes: Array[Dictionary] = []
var pending := 0.0

func _ready() -> void:
	z_index = 1800
	rng.randomize()

func advance(dt: float, area: Rect2, strength: float) -> void:
	visible = strength > 0
	if not visible:
		splashes.clear()
		return
	for i in range(splashes.size()-1,-1,-1):
		var drop := splashes[i]
		drop.t += dt
		if drop.t >= drop.life: splashes.remove_at(i)
	pending += minf(dt,0.08)*120.0*strength
	while pending >= 1.0:
		pending -= 1.0
		var p := area.position + Vector2(rng.randf(),rng.randf())*area.size
		var water := EnvironmentRules.water_at(Session.city,p)
		splashes.append({"p":p,"t":0.0,"wet":water,"life":0.34 if water else 0.12})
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
			for sign_x in [-1,1]:
				draw_rect(Rect2(p+Vector2(sign_x*(1+5*t),y),Vector2(2,2)),ink)
