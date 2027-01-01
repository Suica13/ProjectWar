extends RefCounted
## Shared by the local world and host. Both opposing sides have one set of
## observers each. A contact stores only the last observed XY and its expiry.
const Perception = preload("res://scripts/ai/perception.gd")
const MEMORY_SECONDS := 3.0
const SCAN_SECONDS := 1.0
const HIDDEN := Vector3(0,0,-1)
const ABSENT := Vector3(0,0,-2)
var contacts := PackedVector3Array()
var last_scan := -INF
var teams := PackedInt32Array()

static func can_share(actor: WarCombatActor, field) -> bool:
	return (actor.team in [0,1] and actor.hp > 0 and not actor.exploded
		and not actor.awaiting_deployment and actor.parked_by < 0
		and (field == null or not field.jammed(actor.position)))

func _visible(world, observers: Array, target: WarCombatActor) -> bool:
	for scout: WarCombatActor in observers:
		if not Perception.in_sight(scout,target): continue
		if world.line_clear(scout.position,target.position): return true
	return false

var pending_scan := false

func scan(world) -> PackedVector3Array:
	pending_scan = false
	if not world.is_authority: return contacts
	var now: float = world.elapsed
	if now < last_scan:
		contacts.clear()
		teams.clear()
		last_scan = -INF
	# Loading and initial deployment must not seed first contact.
	if now <= 0.0: return contacts
	if now-last_scan < SCAN_SECONDS-0.001 and contacts.size() == world.actors.size(): return contacts
	# A minimap redraw can request a scan between simulation steps.
	# Keep the previous contacts (and the scan timestamp) until it runs.
	if WarBattleWorld.physics_locked():
		pending_scan = true
		return contacts
	var since := last_scan
	last_scan = now
	var field = world.strategic if "strategic" in world else null
	var observers := [[],[]]
	for actor: WarCombatActor in world.actors:
		if can_share(actor,field):
			observers[actor.team].append(actor)
	var next := PackedVector3Array()
	next.resize(world.actors.size())
	teams.resize(world.actors.size())
	for target: WarCombatActor in world.actors:
		var id := target.actor_id
		var previous := contacts[id] if id < contacts.size() and teams[id] == target.team else HIDDEN
		teams[id] = target.team
		var state := HIDDEN
		if target.hp <= 0 or target.exploded or target.awaiting_deployment or target.team not in [0,1]:
			state = ABSENT
		elif field != null and field.jammed(target.position):
			state = HIDDEN
		elif _visible(world,observers[1-target.team],target) or ("engineering" in world and world.engineering.detects(1-target.team,target.position,since)) or ("projectile_system" in world and world.projectile_system!=null and world.projectile_system.modules.fields.detects(1-target.team,target)):
			state = Vector3(target.position.x,target.position.y,0)
		elif previous.z == 0:
			state = Vector3(previous.x,previous.y,now+MEMORY_SECONDS)
		elif previous.z > now:
			state = previous
		next[id] = state
	if "ground_defense" in world and world.ground_defense!=null:
		for s in world.ground_defense.interceptors:
			var b:Dictionary = s.building
			var enemy:int = 1-s.team
			if not b.online or b.hp<=0: continue
			if field != null and field.jammed(s.center):
				b.spotted_until = -1.0
				continue
			var visible:bool = world.engineering.detects(enemy,s.center,since)
			for scout in observers[enemy]:
				if visible: break
				var diff:Vector2 = (scout.position-s.center).abs()
				var reach := Perception.perception_radius(scout)
				if reach>1380:
					if diff.length_squared()>reach*reach: continue
				elif diff.x>1200 or diff.y>675: continue
				var edge:Vector2 = world.city.building_contact(b,scout.position)
				visible = world.line_clear(scout.position,edge.move_toward(scout.position,3))
			if visible: b.spotted_until = 0.0
			elif b.get("spotted_until",-1.0)==0.0: b.spotted_until = now+MEMORY_SECONDS
	contacts = next
	return contacts

func receive(value: Variant, count: int) -> void:
	if value is PackedVector3Array and value.size() == count:
		contacts = value

func markers(world) -> Array:
	var observed := scan(world)
	var result := []
	var field = world.strategic if "strategic" in world else null
	var viewer = world.player
	if "camera_target" in world and is_instance_valid(world.camera_target) and world.camera_target.hp > 0 and not world.camera_target.awaiting_deployment:
		viewer = world.camera_target
	var blind: bool = field != null and field.jammed(viewer.position)
	for actor: WarCombatActor in world.actors:
		if actor != viewer and (blind or field != null and field.jammed(actor.position)): continue
		if actor.hp <= 0 or actor.exploded or actor.awaiting_deployment: continue
		if actor.team == viewer.team:
			result.append({"position":actor.position,"team":actor.team,"player":actor == viewer,"facing":actor.facing})
			continue
		if actor.actor_id >= observed.size(): continue
		var spot := observed[actor.actor_id]
		if spot.z < 0 or (spot.z > 0 and world.elapsed >= spot.z): continue
		if field != null and field.jammed(Vector2(spot.x,spot.y)): continue
		# Do not read a hidden unit's live position or heading for a fading echo.
		result.append({"position":Vector2(spot.x,spot.y),"team":actor.team,"player":false,"expires":spot.z})
	return result
