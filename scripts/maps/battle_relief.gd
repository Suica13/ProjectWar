extends RefCounted
## Map heights are independent of the actor's local clearance. Only a drop,
## flight or water changes the projected position of the sprite.
const LEVEL := 20.0
const HIGH_AIR := 80.0
const STEP := 10.0
const SHALLOW := -STEP
const EDGE := 150.0
var cols: int
var rows: int
var cell: float
var heights: PackedFloat32Array

static func for_map(map: Dictionary):
	if not map.has("terraces") or map.get("environment")=="space": return null
	return new(map)

var minimum_height := 0.0

func _init(map:Dictionary) -> void:
	cols = int(map.columns)
	rows = int(map.rows)
	cell = float(map.tileWidth)
	heights.resize(cols*rows)
	for area in map.terraces:
		_fill(area,area.z)
	for water in map.get("waterRegions",[]):
		_fill(water,water.get("z",SHALLOW))
	for ramp in map.ramps:
		# Each 20-unit terrace has one walkable intermediate landing.
		_fill({"x":ramp.x,"y":ramp.y,"width":240.0*float(map.get("battleScale",1.0)),"height":ramp.height},(ramp.low+ramp.high)*0.5)
	for value in heights: minimum_height = minf(minimum_height,value)

func _fill(area:Dictionary,z:float) -> void:
	for row in range(int(area.y/cell),int((area.y+area.height)/cell)):
		for col in range(int(area.x/cell),int((area.x+area.width)/cell)):
			heights[row*cols+col] = z

func ground(p:Vector2) -> float:
	return heights[clampi(floori(p.y/cell),0,rows-1)*cols+clampi(floori(p.x/cell),0,cols-1)]

var height_field:Texture2D

func field_texture() -> Texture2D:
	if height_field == null:
		var samples := PackedByteArray()
		samples.resize(heights.size())
		for i in heights.size(): samples[i] = clampi(roundi(heights[i])+100,0,255)
		height_field = ImageTexture.create_from_image(Image.create_from_data(cols,rows,false,Image.FORMAT_R8,samples))
	return height_field

# Absolute visual size, independent of the camera and the observer.
func model_scale(actor) -> float:
	var z := altitude(actor)
	return clampf(1.0 + z * (0.005 if z > 0.0 else 0.008),0.85,1.65)

func altitude(actor) -> float:
	if actor.cliff_fall: return actor.cliff_altitude
	return maxf(0,ground(actor.position)) + actor.elevation - 1.0

# Hovering a few pixels while boosting does not change the combat tier.
func combat_height(actor) -> float:
	return altitude(actor) if actor.cliff_fall or actor.UnitEnvironment.airborne(actor) else ground(actor.position)

func at_edge(p:Vector2,aim:Vector2,toward:float=0.0) -> bool:
	var v := aim.normalized()
	var z := ground(p)
	for d in [40,80,120,EDGE]:
		var change := ground(p+v*d)-z
		if absf(change) > STEP: return toward == 0.0 or change*toward > 0.0
	return false

func sight(a,b) -> bool:
	if a.UnitEnvironment.airborne(a) or b.UnitEnvironment.airborne(b): return true
	return clear(a.position,b.position,combat_height(a),combat_height(b))

# Always traverse from the higher endpoint so swapping shooter and target
# cannot change the result. Only the upper unit needs to expose itself.
func clear(a:Vector2,b:Vector2,za:float,zb:float) -> bool:
	if zb > za: return clear(b,a,zb,za)
	var distance := a.distance_to(b)
	if distance < 0.001: return za-zb <= STEP
	if za-zb > STEP and distance > EDGE and not at_edge(a,b-a,-1.0): return false
	var n := ceili(distance/(cell*0.75))
	for i in range(1,n):
		var t := float(i)/n
		var h := ground(a.lerp(b,t))
		if h > za+STEP: return false
		if t*distance > EDGE and h > lerpf(za,zb,t)+STEP: return false
	return true

# Walk grid boundaries once per straight shot (including each spread pellet).
# The ordinary projectile loop handles the shortened range, even on the
# batched path. No enemy search and no change of the weapon's XY bearing.
func shot_range(origin:Vector2, direction:Vector2, reach:float, launch_z:float, aim_z:float) -> float:
	if direction.is_zero_approx() or aim_z >= HIGH_AIR: return reach
	var coord := Vector2i((origin/cell).floor())
	var step := Vector2i(direction.sign())
	var dx := cell/absf(direction.x) if absf(direction.x)>0.00001 else INF
	var dy := cell/absf(direction.y) if absf(direction.y)>0.00001 else INF
	var tx := absf(((coord.x+int(step.x>0))*cell-origin.x)/direction.x) if is_finite(dx) else INF
	var ty := absf(((coord.y+int(step.y>0))*cell-origin.y)/direction.y) if is_finite(dy) else INF
	var entered := 0.0
	var crest := -INF
	while entered < reach and coord.x>=0 and coord.y>=0 and coord.x<cols and coord.y<rows:
		var h := heights[coord.y*cols+coord.x]
		if h > launch_z+STEP:
			if h > aim_z+STEP or aim_z <= launch_z+STEP: return entered
			if h > crest:
				crest = h
				if h >= aim_z: reach = minf(reach,entered+EDGE)
		entered = minf(tx,ty)
		if tx <= entered:
			coord.x += step.x
			tx += dx
		if ty <= entered:
			coord.y += step.y
			ty += dy
	return reach

func after_move(actor,start:Vector2) -> void:
	if actor.position == start: return
	var old_floor := ground(start)
	var new_floor := ground(actor.position)
	if old_floor == new_floor: return
	var z:float = actor.cliff_altitude if actor.cliff_fall else maxf(0,old_floor)+actor.elevation-1.0
	var flying:bool = not actor.sfs_unit.is_empty() or actor.abilities.flying or actor.motor.vehicle_type in ["aircraft","ship"]
	if not flying and new_floor-old_floor > STEP and (not actor.boosting or new_floor-z > STEP):
		# Keep the free axis when sliding against a vertical step.
		var moved:Vector2 = actor.position
		actor.position = start
		if ground(Vector2(start.x,moved.y)) <= old_floor+STEP:
			actor.position.y = moved.y
			actor.velocity.x = 0
		elif ground(Vector2(moved.x,start.y)) <= old_floor+STEP:
			actor.position.x = moved.x
			actor.velocity.y = 0
		else: actor.velocity = Vector2.ZERO
		return
	if flying:
		actor.elevation = maxf(new_floor,z)-maxf(0,new_floor)+1.0
		actor.cliff_fall = false
		actor.vertical_speed = 0.0
	elif actor.cliff_fall or absf(old_floor-new_floor) > STEP:
		actor.cliff_fall = z-new_floor > STEP
		if actor.cliff_fall:
			actor.cliff_altitude = z
		else:
			actor.elevation = maxf(new_floor,z)-maxf(0,new_floor)+1.0
			actor.vertical_speed = 0.0
	# Walkable shores use the normal sinking and surfacing animation.

func fall(actor, delta:float) -> void:
	var gliding:bool = actor.boosting and actor.stun_remaining <= 0 and not actor.submerged
	actor.vertical_speed = maxf(-48.0, actor.vertical_speed - delta*(13.0 if gliding else 72.0))
	var floor_z := ground(actor.position)
	var hover := 4.0 if gliding else 0.0
	var landing := floor_z + hover
	actor.cliff_altitude = maxf(landing,actor.cliff_altitude+actor.vertical_speed*delta)
	# The camera, muzzle and model all use local clearance. A lower floor
	# must not lift the sprite or zoom out the camera on the first frame.
	actor.elevation = minf(actor.cliff_altitude,hover)+1.0
	if actor.cliff_altitude <= landing:
		actor.cliff_fall = false
		actor.vertical_speed = 0.0

func mark_cliffs(grid:AStarGrid2D) -> void:
	# AI follows the ramps. Player boost can cross the steep cells freely.
	for y in grid.region.size.y:
		for x in grid.region.size.x:
			var id := Vector2i(x,y)
			var p := grid.get_point_position(id)
			var h := ground(p)
			for axis in [Vector2.UP,Vector2.DOWN,Vector2.LEFT,Vector2.RIGHT]:
				if h - ground(p+axis*grid.cell_size) > STEP:
					grid.set_point_solid(id)
					break
