extends Node2D
## Dynamic structures share map collision, navigation and weapon hit resolution.
## Only the battle authority mutates HP or activates a completed installation.
const TOOL := "Common_MultiTool"
const DEFENSE = preload("res://scripts/maps/ground_defense.gd")
const Plans = preload("res://scripts/maps/field_structures.gd")
const REACH := 180.0
const BUILD_DISTANCE := 360.0
const RADAR_RANGE := 2200.0
const Pulse = preload("res://scripts/components/radar_pulse.gd")
const STROKE := 0.55
const CONTACT_PHASE := 0.64
const PER_STROKE := 1000.0
const UNIT_REPAIR := 10000.0
const DEPOT_RADIUS := 360.0
const INTERACT_RADIUS := 220.0
const FIRST_ID := 900000000
var feedback = preload("res://scripts/components/repair_feedback.gd").new()
var sfs = preload("res://scripts/components/sfs_support.gd").new(self)
var world
# Only player construction travels in the dynamic site list. Base depots
# have stable map IDs, and follow the existing headquarters HP stream.
var sites := {}
var all_sites := {}
# Map depots persist across resets, player-built depots leave with the site.
# Keep references to the live structures so health and ownership stay current.
var depots := {}
var serial := FIRST_ID
var jobs := {}
var remote := {}

func _ready():
	world = get_parent()
	add_child(feedback)
	z_index = 5
	texture_filter = TEXTURE_FILTER_NEAREST
	for base in Session.city.bases:
		if base.id == "supply": continue
		var point:Vector2 = world.city.base_depot_position(base)
		if not point.is_finite():
			push_warning("No clear rear depot position for "+str(base.id))
			continue
		spawn_site("depot-"+str(base.id),"depot",base.owner,point,true)

static func equipped(a: WarCombatActor) -> bool:
	return a != null and a.slot >= 0 and a.slot < a.weapon_ids.size() and a.weapon_ids[a.slot] == TOOL and a.hp > 0 and not a.awaiting_deployment and a.entry_remaining <= 0 and a.cargo == null

static func available(a) -> bool:
	return equipped(a) and not a.arsenal.damage_blocked(a.slot) and not a.arsenal.action_locked() and not a.arsenal.melee_active() and a.stun_remaining <= 0 and a.tackle_remaining <= 0 and a.emergency_return_remaining < 0 and a.parked_by < 0 and a.exit_remaining <= 0

func valid_site(a, point: Vector2, kind:="mg_a") -> bool:
	if kind=="sfs" and a.in_space: return false
	if not Plans.buildable(kind) or not available(a) or a.ammo[a.slot] < Plans.STROKE_COST: return false
	var half := Plans.footprint(kind)*0.5
	var bounds := Rect2(point-half,half*2)
	if not point.is_finite() or a.UnitEnvironment.airborne(a): return false
	if a.position.distance_squared_to(point) > BUILD_DISTANCE*BUILD_DISTANCE: return false
	var area := Rect2(Vector2.ZERO,Vector2(Session.city.width,Session.city.height))
	if not area.encloses(bounds) or not world.line_clear(a.position,point): return false
	if a.relief != null:
		for corner in [Vector2.ZERO,Vector2(-1,-1),Vector2(-1,1),Vector2(1,-1),Vector2(1,1)]:
			if absf(a.relief.ground(point+corner*half)-a.relief.ground(a.position)) > 10: return false
	for obstacle in world.city.nearby_buildings(point,half.length()+6):
		if obstacle.wall.grow(0 if kind.begins_with("wall") else 4).intersects(bounds): return false
	for unit in world.actors:
		if unit.hp <= 0 or unit.awaiting_deployment: continue
		if bounds.grow(sqrt(unit.hit_radius_squared)+6).has_point(unit.position): return false
	return true

func place(a, kind, point) -> bool:
	if not world.is_authority or world.ended or world.suspended or not Plans.buildable(kind) or not point is Vector2 or not valid_site(a,point,kind): return false
	spawn_site(str(serial),kind,a.team,point,false,a.actor_id)
	serial += 1
	return true

func spawn_site(id:String, kind:String, team:int, point:Vector2, base_depot:=false, builder_id:=-1):
	var city = world.city
	var size := Plans.footprint(kind)
	var hp := float(Plans.BASE_DEPOT_HP) if base_depot else Plans.hp(kind)
	city.add_obstacle({"id":id,"x":point.x,"y":point.y,"width":size.x,"height":size.y,"owner":team,"hp":hp})
	var b:Dictionary = city.buildings[id]
	b.kind = kind
	all_sites[id] = b
	if kind == "depot": depots[id] = b
	if base_depot:
		b.base_depot = true
		b.online = true
	else:
		b.hp = 1.0
		b.strokes = 0
		b.online = false
		sites[id] = b
	if not kind.begins_with("wall"): city.friendly_base_exclusions[team].append(b.body.get_rid())
	if Plans.TOWERS.has(kind):
		if builder_id >= 0: b.builder_id = builder_id
		if world.ground_defense == null:
			world.ground_defense = DEFENSE.new()
			world.add_child(world.ground_defense)
			world.ground_defense.setup(world,[])
		world.ground_defense.add_tower({"id":id,"x":point.x,"y":point.y,"owner":team,"rest":0.0 if team == 0 else PI,"serial":int(id),"kind":kind})
		if b.has("mount"): b.mount.modulate = Color(0.2,0.85,1,0.35)
	queue_redraw()

func commission(b:Dictionary):
	b.online = true
	if b.kind == "radar":
		# One shared epoch, no per-pulse network messages or client-side spotting.
		if not b.has("scan_start"): b.scan_start = world.elapsed
		if not world.headless_worker: b.body.add_child(Pulse.new(world,b))
	if b.has("mount"): b.mount.modulate = Color.WHITE
	if b.has("lamps"): b.lamps.show()
	queue_redraw()

func remove_site(id:String):
	var b:Dictionary = sites[id]
	if b.kind=="sfs": sfs.remove_site(id)
	if b.hp > 0: world.city.apply_building_health(id,0)
	if Plans.TOWERS.has(b.kind):
		world.ground_defense.remove_field_tower(int(id))
		if b.has("mount"): b.mount.queue_free()
	world.city.retire_obstacle(id)
	sites.erase(id)
	all_sites.erase(id)
	depots.erase(id)
	queue_redraw()

func reset():
	sfs.reset()
	feedback.reset()
	for id in sites.keys(): remove_site(id)
	for id in all_sites:
		world.city.apply_building_health(id,all_sites[id].max_hp)
	queue_redraw()
	jobs.clear()
	remote.clear()
	for a in world.actors: a.tool_motion = -1

func add_supply_zones(zones: Dictionary) -> void:
	for id in depots:
		var b: Dictionary = depots[id]
		if not b.online or b.hp <= 0: continue
		if not zones.has(b.owner): zones[b.owner] = []
		zones[b.owner].append({"center":b.body.position,"range_squared":DEPOT_RADIUS * DEPOT_RADIUS})

func depot_available(actor, id: String) -> bool:
	if actor.config.get("authored_form","") == "armor_purge": return false
	if not all_sites.has(id): return false
	var b: Dictionary = all_sites[id]
	return (b.kind == "depot" and b.online and b.hp > 0 and b.owner == actor.team
		and actor.position.distance_squared_to(b.body.position) <= INTERACT_RADIUS * INTERACT_RADIUS
		and not actor.UnitEnvironment.airborne(actor)
		and (actor.relief == null or absf(actor.relief.ground(actor.position)-actor.relief.ground(b.body.position)) <= 10))

func nearest_depot(actor: WarCombatActor) -> String:
	var nearest := ""
	var best := INF
	var point := actor.position
	for id in depots:
		var distance: float = point.distance_squared_to(depots[id].body.position)
		if distance > INTERACT_RADIUS * INTERACT_RADIUS: continue
		if distance < best and depot_available(actor,id):
			best = distance
			nearest = id
	return nearest

func detects(team:int, point:Vector2, since:float = -INF) -> bool:
	for id in sites:
		var b:Dictionary = sites[id]
		if b.kind != "radar" or b.owner != team or not b.online or b.hp <= 0: continue
		var center:Vector2 = b.body.position
		if center.distance_squared_to(point) > RADAR_RANGE*RADAR_RANGE: continue
		if is_finite(since) and Pulse.cycle(since,b.scan_start) >= Pulse.cycle(world.elapsed,b.scan_start): continue
		if world.strategic != null and (world.strategic.jammed(point) or world.strategic.jammed(center)): continue
		return true
	return false

# The cursor selects the same object for outlining and for contact. Do not
# redirect a swing meant for an enemy to the nearest damaged teammate.
func target_at(a, cursor:Vector2) -> Dictionary:
	if not cursor.is_finite(): return {}
	var best := INF
	var result := {}
	for unit in world.spatial.nearby(cursor,120):
		if unit == a or unit.hp <= 0 or unit.awaiting_deployment or unit.entry_remaining > 0 or (unit.team==a.team and unit.on_foot()): continue
		var d:float = cursor.distance_to(unit.position)
		if d > maxf(54,sqrt(unit.hit_radius_squared)+18) or d >= best: continue
		if not a.UnitEnvironment.melee_contact(a,unit) or not world.line_clear(a.position,unit.position): continue
		best = d
		result = {"object":unit,"point":unit.position,"friendly":unit.team==a.team,"id":"unit"+str(unit.actor_id)}
	if not result.is_empty(): return result
	for b in world.city.nearby_buildings(cursor,18,a.team):
		if not b.has("kind") and not b.has("parent_hq"): continue
		var point:Vector2 = world.city.building_contact(b,a.position)
		if a.UnitEnvironment.airborne(a) or (a.relief!=null and absf(a.relief.ground(a.position)-a.relief.ground(point))>10): continue
		if not world.line_clear(a.position,point.move_toward(a.position,3)): continue
		return {"object":b,"point":point,"friendly":b.owner==a.team,"id":str(b.body.get_meta("building_id"))}
	return {}

func receive(a, command:Dictionary):
	if not equipped(a): return
	if command.has("build_kind"): place(a,command.build_kind,command.get("build_point"))
	if command.get("fire",false)==true and command.get("target") is Vector2:
		remote[a.actor_id] = [world.elapsed+0.18,command.target]
	else: remote.erase(a.actor_id)

func step_actor(a, dt:float, guest:=false):
	var id:int = a.actor_id
	var input:Array = remote.get(id,[]) if guest else []
	var firing:bool = (not input.is_empty() and input[0] >= world.elapsed) if guest else a.order_fire
	if not firing or not available(a) or a.guarding or a.order_guard or a.abilities.evasion>0 or a.order_tackle:
		stop(a)
		return
	var target := target_at(a,input[1] if guest else a.order_target)
	if target.is_empty() or not target.friendly:
		stop(a)
		return
	# A friendly target consumes the attack even when full or out of reach.
	a.order_fire = false
	a.order_secondary = false
	var obj = target.object
	var capacity:float = obj.max_hp if obj is Dictionary else obj.attributes.hp
	var building: bool = obj is Dictionary and obj.has("kind") and not obj.online and Plans.buildable(obj.kind)
	if (building and a.ammo[a.slot] < Plans.STROKE_COST) or (not building and obj.hp >= capacity) or a.arsenal.weapon_ready[a.slot] > 0 or a.position.distance_to(target.point) > REACH or a.arsenal.switch_remaining > 0 or absf(angle_difference(a.facing,a.position.angle_to_point(target.point))) > 1.2:
		stop(a)
		return
	if not jobs.has(id) or jobs[id].target != target.id:
		jobs[id] = {"target":target.id,"time":0.0}
	var job:Dictionary = jobs[id]
	a.invulnerable = 0
	var before := float(job.time)
	job.time = fposmod(before+dt,STROKE*2)
	a.tool_motion = job.time / STROKE
	if floori(before/STROKE+1.0-CONTACT_PHASE) == floori((before+dt)/STROKE+1.0-CONTACT_PHASE): return
	if world.is_authority:
		if not obj is Dictionary:
			world.repair_ally(a, obj, UNIT_REPAIR)
		elif building:
			a.ammo[a.slot] -= Plans.STROKE_COST
			# Construction is measured in strokes. Battle damage remains
			# repairable after commissioning and cannot reset the score gate.
			var required := int(Plans.BUILD_STROKES[obj.kind])
			obj.strokes += 1
			obj.hp = minf(capacity, obj.hp + (capacity - 1.0) / required)
			if obj.strokes >= required:
				if obj.hp > capacity - 0.01: obj.hp = capacity
				commission(obj)
				world._award_score(a,"buildScore",Plans.cost(obj.kind),{"kind":obj.kind})
		elif obj.has("parent_hq"):
			obj.repaired = true
			world.city.apply_building_health(target.id,obj.hp+PER_STROKE)
		else:
			obj.hp = minf(capacity,obj.hp+PER_STROKE)
			if obj.has("kind") and not obj.online and obj.hp >= capacity: commission(obj)
		queue_redraw()
		var contact:Vector2 = target.point
		if not obj is Dictionary:
			contact = contact.move_toward(a.position,minf(34.0,sqrt(obj.hit_radius_squared)*0.7))
		world.asset_effect("ToolTap",contact,a.facing,false,false,{"alternate":a.tool_motion>=1.0})

func stop(a):
	jobs.erase(a.actor_id)
	a.tool_motion = -1

# Two alternating strokes: raise and tap vertically, then sweep inward from
# the outer shoulder. The weapon socket inherits the forearm's transform.
static func work_pose(base:Dictionary, phase:float) -> Dictionary:
	var pose := base.duplicate()
	var side := phase >= 1.0
	var t := fposmod(phase,1)
	var strike := smoothstep(0.24,CONTACT_PHASE,t)
	var pull := smoothstep(0,0.24,t)-strike
	var hit := strike-smoothstep(CONTACT_PHASE,1,t)
	# Keep the chest over the hips. The arms carry the stroke and counterbalance.
	var lean := 0.32*hit-0.12*pull
	var twist := (1.6 if side else 1.0)*pull-1.2*hit
	for bone in ["Body","Head"]:
		var p:Dictionary = base.get(bone,{}).duplicate()
		p.dir = float(p.get("dir",0)) + twist*(0.45 if bone=="Head" else 1.0)
		p.y = float(p.get("y",0))+lean
		pose[bone] = p
	# Both training rigs key model-space transforms. Keep the shoulder shell
	# on the arm pivot even while the forearm turns farther than the shell.
	for right in [true,false]:
		var arm := "RightArm" if right else "LeftArm"
		var shoulder := "RightShoulder" if right else "LeftShoulder"
		var swing := (27.0 if side else 23.0)*pull-(20.0 if side else 15.0)*hit
		var reach := -1.15*pull+2.45*hit
		var outward := 0.65*pull
		var lift := (0.3 if side else 1.0)*pull
		if not right:
			swing = (20.0 if side else 18.0)*pull-(17.0 if side else 15.0)*hit
			reach = 2.0*pull-1.9*hit
			outward = -0.65*pull
			lift = 0.0
		for bone in [arm,shoulder]:
			var p:Dictionary = base.get(bone,{}).duplicate()
			p.x = float(p.get("x",0))+outward
			p.y = float(p.get("y",0))+lean+reach
			p.height = float(p.get("height",0))+lift
			p.dir = float(p.get("dir",0)) + (swing if bone==arm else 0.46*swing)
			pose[bone] = p
	return pose

# Both local builds and replicated sites feed the tactical map. Use the same
# centers as detects() and GroundDefense.intercept_mortar(), not sprite offsets.
func tactical_coverage(team: int) -> Array:
	var disks := []
	for b in sites.values():
		if b.kind != "radar" or not b.online or b.hp <= 0: continue
		var center: Vector2 = b.body.position
		if world.strategic != null and world.strategic.jammed(center): continue
		disks.append({"kind":"radar", "center":center, "radius":RADAR_RANGE, "ally":b.owner == team})
	if world.ground_defense != null:
		for tower in world.ground_defense.interceptors:
			if not tower.building.online or tower.building.hp <= 0: continue
			disks.append({"kind":"aa_a", "center":tower.center, "radius":Plans.INTERCEPT_RADIUS, "ally":tower.team == team})
	return disks

func hostile_coverage() -> PackedVector2Array:
	var result := PackedVector2Array()
	var towers = world.ground_defense
	if towers==null or towers.interceptors.is_empty(): return result
	var field = world.strategic
	if field!=null and field.jammed(world.player.position): return result
	world.radar.scan(world)
	for s in towers.interceptors:
		if s.team==world.player.team or not s.building.online or s.building.hp<=0: continue
		if field!=null and field.jammed(s.center): continue
		var until := float(s.building.get("spotted_until",-1.0))
		if until==0.0 or world.elapsed<until: result.append(s.center)
	return result

func snapshot() -> Dictionary:
	var rows := []
	var builders := {}
	for id in sites:
		var b:Dictionary = sites[id]
		if b.hp<=0: continue
		var row := [id,b.kind,b.owner,b.body.position,b.hp,b.online]
		if b.has("builder_id"): builders[id] = b.builder_id
		if b.kind=="radar" and b.online: row.append(b.scan_start)
		elif b.kind=="aa_a" or not b.online: row.append(b.get("spotted_until",-1.0))
		if not b.online: row.append(b.strokes)
		rows.append(row)
	var motions := {}
	for id in jobs: motions[id] = world.actors[id].tool_motion
	var data := {"next":serial,"sites":rows,"motions":motions}
	if not builders.is_empty(): data.builders = builders
	var flights:Dictionary = sfs.snapshot()
	if not flights.is_empty(): data.sfs = flights
	return data

func restore(data:Dictionary):
	serial = data.next
	var keep := {}
	for row in data.sites:
		if not Plans.known(row[1]): continue
		var id:String = row[0]
		keep[id] = true
		if not sites.has(id): spawn_site(id,row[1],row[2],row[3],false,int(data.get("builders",{}).get(id,-1)))
		var b:Dictionary = sites[id]
		b.hp = row[4]
		if row.size()>6:
			if row[1]=="radar" and row[5]: b.scan_start = row[6]
			else: b.spotted_until = row[6]
		if not row[5]:
			b.strokes = int(row[7]) if row.size()>7 else floori(b.hp/b.max_hp*float(Plans.BUILD_STROKES.get(b.kind,0)))
		if row[5] and not b.online: commission(b)
	for id in sites.keys():
		if not keep.has(id): remove_site(id)
	for a in world.actors:
		if a != world.player: a.tool_motion = data.motions.get(a.actor_id,-1.0)
	sfs.restore(data.get("sfs",{}))
	queue_redraw()

var showing_tower_ghosts := false

func update_tower_ghosts():
	if world.headless_worker: return
	var team: int = world.player.team if equipped(world.player) else -1
	if team < 0 and not showing_tower_ghosts: return
	showing_tower_ghosts = team >= 0
	for site in world.city.tower_sites:
		var b: Dictionary = world.city.buildings[site.id]
		if b.hp > 0 or not b.has("mount"): continue
		var show_ghost: bool = team >= 0 and world.city.repairable_tower(b,team)
		if b.mount.visible == show_ghost: continue
		b.mount.visible = show_ghost
		if show_ghost: b.mount.modulate = Color(0.68,0.88,1,0.4)

func _physics_process(_delta):
	update_tower_ghosts()
	if all_sites.is_empty() or world.suspended or world.ended: return
	if not sites.is_empty():
		for id in sites.keys():
			if sites[id].hp <= 0: remove_site(id)
	if Engine.get_physics_frames()%6 == 0: queue_redraw()

func _draw():
	if all_sites.is_empty(): return
	var player = world.player
	var focused: String = player.emergency_return_destination.trim_prefix(player.REPAIR_PREFIX) if player.repairing_at_depot() else world.facility_interaction(player)
	for id in all_sites:
		var b: Dictionary = all_sites[id]
		if b.hp<=0:continue
		var point:Vector2 = b.body.position
		var tint := Color("59dbff") if b.owner == world.player.team else Color("ff7964")
		if Plans.STRUCTURES.has(b.kind):
			Plans.draw_structure(self,b.kind,point,Color.WHITE if b.online else Color(0.35,0.86,1,0.45),1.0,b.online)
			# The depot has a one-pixel black edge. Only overlay its interaction highlight.
			if b.online and (b.kind != "depot" or id == focused):
				var spec:Array=Plans.STRUCTURES[b.kind]
				var texture:Texture2D=spec[2]
				draw_set_transform(point+spec[4]-spec[3]*0.5,0,spec[3]/texture.get_size())
				world.city.outlines.draw(self,world.city.outlines.contours(texture),Color("57ffe0") if id == focused else world.city.outlines.LIVE)
				draw_set_transform(Vector2.ZERO)
		var box:Rect2 = b.wall
		if not b.online:
			draw_rect(box,tint,false,2)
			for n in 5:
				var pos := box.position+Vector2(0,box.size.y*(n+0.5)/5)
				draw_dashed_line(pos,pos+Vector2(box.size.x,0),Color(tint,0.5),1.0,6)
		var top := box.position.y
		if b.kind=="depot":
			top=point.y-Plans.STRUCTURES.depot[3].y*0.5
		var bar := Vector2(point.x-42,top-15)
		draw_rect(Rect2(bar-Vector2(2,2),Vector2(88,10)),Color("091522"))
		draw_rect(Rect2(bar,Vector2(84*b.hp/b.max_hp,6)),tint)
