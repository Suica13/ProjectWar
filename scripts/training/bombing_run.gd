extends Node2D
## A pass is described by one clock. Only the authority resolves impacts.
## The wingmen trail the leader, with parallel tracks along the map X axis.
const SPEED := 820.0
const HEIGHT := 275.0
# Keep the original downward acceleration. A higher pass releases earlier.
const GRAVITY := 312.0
const FALL := sqrt(2.0*HEIGHT/GRAVITY)
const DRIFT := SPEED * FALL * 0.63
# Limit how far the projected shadow can cancel the screen-space altitude
# when the map casts shadows north. Bombs share the aircraft projection.
const SHADOW_SLOPE := 0.12
const TRAIL := 305.0
const LANE := 275.0
const SPACING := 220.0
const OFFSETS := [-2,-1,0,1,2]
const ROWS := [0,-1,1]
# Support planes can be WIP and absent from the exported player roster.
const PLANES := [
	preload("res://resources/units/DEPP_ROG.tres"),
	preload("res://resources/units/DodaiYS.tres")
]
const FLYOVER := {"file":"res://assets/sounds/Fly_1.ogg","volume":0.65}

var world
var runs: Array = []
var planes: Array[Texture2D] = []
var scales: Array[float] = []
var bomb: Dictionary
var bomb_art: Texture2D
var shadows: Node2D
var heard := {}

func _ready():
	z_as_relative = false
	z_index = 430
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	shadows = Node2D.new()
	shadows.z_as_relative = false
	shadows.z_index = -2
	shadows.draw.connect(_draw_shadows)
	add_child(shadows)

func _resources():
	if not planes.is_empty(): return
	for plane in PLANES:
		var id: String = plane.unit_id
		var variant: Dictionary = Catalog.definition(id).variant() if Catalog.index.has(id) else plane.variant()
		var u: Dictionary = variant.unit
		var layer: Dictionary = u.layers[0]
		planes.append(load(u.materials.textures[layer.texture]))
		scales.append(float(layer.scale)*preload("res://scripts/core/ship_scale.gd").WORLD*1.3)
		if id == "DEPP_ROG":
			for weapon in variant.weapons:
				if weapon.has("airBomb"):
					bomb = weapon
					bomb_art = load(weapon.projectile.texture)
					break

static func side_for(actor,training:bool) -> int:
	if training:
		var unit: Dictionary = actor.model.unit
		var tags: Array = unit.get("tags",[])
		if "ZEON" in tags or unit.get("faction") == "ZEON": return 1
		if "EFSF" in tags or unit.get("faction") == "EFSF": return 0
	return actor.team

func request(actor,center:Vector2,id:int):
	_resources()
	var side := side_for(actor,get_parent().training)
	var direction := 1 if side == 0 else -1
	var approach: float = center.x if direction>0 else Session.city.width-center.x
	# The run clock reaches zero as the leader crosses the selected point.
	runs.append({"id":id,"center":center,"side":side,"dir":direction,"owner":actor.actor_id,
		"time":-maxf(approach+300,DRIFT+SPACING*2+300)/SPEED})

func restore(rows:Array):
	if runs.is_empty() and rows.is_empty(): return
	if not rows.is_empty(): _resources()
	runs = rows.duplicate(true)
	for id in heard.keys():
		if not runs.any(func(r):return r.id==id): heard.erase(id)
	_redraw()

func _redraw():
	queue_redraw()
	shadows.queue_redraw()

static func aircraft(run:Dictionary,lane:int) -> Vector2:
	return run.center+Vector2(run.dir*(run.time*SPEED-abs(lane)*TRAIL),lane*LANE)

static func landing(run:Dictionary,lane:int,col:int) -> Vector2:
	return run.center+Vector2(col*SPACING*run.dir,lane*LANE)

static func release_at(lane:int,col:int) -> float:
	return (col*SPACING+abs(lane)*TRAIL-DRIFT)/SPEED

func step(delta:float):
	if runs.is_empty(): return
	for i in range(runs.size()-1,-1,-1):
		var run:Dictionary = runs[i]
		var previous:float = run.time
		run.time += delta
		var leader := aircraft(run,0)
		if not heard.has(run.id) and leader.distance_squared_to(world.player.position)<1200*1200:
			heard[run.id]=true
			GameAudio.play_at(FLYOVER,leader,world.player.position)
		# One release cue per aircraft rather than five overlapping sounds.
		for lane in ROWS:
			var release := release_at(lane,-2)
			if previous < release and release <= run.time:
				GameAudio.play_at(bomb.get("sound"),aircraft(run,lane),world.player.position)
		if not world.is_authority: continue
		for lane in ROWS:
			for col in OFFSETS:
				var time := release_at(lane,col)+FALL
				if previous < time and time <= run.time:
					_impact(run,landing(run,lane,col))
		if (leader.x > Session.city.width+TRAIL+300 if run.dir>0 else leader.x < -TRAIL-300) and run.time > release_at(1,2)+FALL:
			heard.erase(run.id)
			runs.remove_at(i)
	_redraw()

func _impact(run:Dictionary,point:Vector2):
	if not Rect2(0,0,Session.city.width,Session.city.height).has_point(point): return
	var dir := Vector2(run.dir,0)
	var origin := point-dir*DRIFT
	# Use the original area damage, building modifiers, FX and score attribution.
	world.projectile_system.impact({"owner":world.actors[run.owner],"id":bomb.id,"weapon":bomb,
		"position":point,"start":origin,"direction":dir,"ground":true,"fired_airborne":true,
		"client_confirmed":true,"elevation":0.0,"age":FALL},null,origin)

func _draw_shadows():
	_render(shadows,true)

func _draw():
	_render(self,false)

func _render(canvas:Node2D,shadow:bool):
	for run in runs:
		var plane := planes[run.side]
		var size := plane.get_size()*scales[run.side]
		if shadow: size *= 0.80
		var dir := Vector2(run.dir,0)
		for lane in ROWS:
			var p := aircraft(run,lane)
			for col in OFFSETS:
				var t:float = (run.time-release_at(lane,col))/FALL
				if t < 0 or t >= 1: continue
				var at := landing(run,lane,col)-dir*DRIFT*(1-t)
				var h := HEIGHT*(1-t*t)
				if shadow:
					canvas.draw_circle(at+world.city.shadow_direction*(7+h*SHADOW_SLOPE),7,Color(0,0,0,0.42))
				else:
					at.y -= h
					var angle := Vector2(dir.x*DRIFT,2*HEIGHT*t).angle()
					canvas.draw_set_transform(at,angle)
					canvas.draw_line(Vector2(-65,0),Vector2(-7,0),Color(0.94,0.91,0.82,0.42),3)
					var scale_factor := 2.6-0.8*t
					canvas.draw_set_transform(at,angle+PI/2,Vector2.ONE*scale_factor)
					canvas.draw_texture(bomb_art,-bomb_art.get_size()/2)
					canvas.draw_set_transform(Vector2.ZERO)
			if shadow:
				p += world.city.shadow_direction*(7+HEIGHT*SHADOW_SLOPE)
			else:
				p.y -= HEIGHT
			canvas.draw_set_transform(p,dir.angle()+PI/2)
			if not shadow:
				for sign_y in [-1,1]:
					var exhaust := Vector2(sign_y*size.x*0.15,size.y*0.44)
					for k in 12:
						canvas.draw_line(exhaust+Vector2(0,k*14),exhaust+Vector2(0,k*14+14),Color(0.75,0.84,0.89,0.21*(1-k/12.0)),5+k*0.55)
					canvas.draw_line(exhaust,exhaust+Vector2(0,28),Color(0.5,0.86,1,0.75),5)
			canvas.draw_texture_rect(plane,Rect2(-size/2,size),false,Color(0,0,0,0.17) if shadow else Color.WHITE)
			canvas.draw_set_transform(Vector2.ZERO)
