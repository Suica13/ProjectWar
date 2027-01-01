extends RefCounted
const Launcher=preload("res://scripts/core/launcher_rules.gd")
const Special=preload("res://scripts/ai/special_tactics.gd")
# Weapon capabilities, not unit IDs, select the combat policy.
const SNIPER_DISTANCE_RATIO := 0.82
const ARTILLERY_DISTANCE_RATIO := 0.78
# Scale only the AI sniper advantage over ordinary fire. Player dispersion
# and authored weapon stats remain unchanged.
const SNIPER_PRECISION := 0.75
const ORDINARY_AIM_ERROR_DEGREES := 3.5
const SNIPER_AIM_ERROR_DEGREES := ORDINARY_AIM_ERROR_DEGREES - (ORDINARY_AIM_ERROR_DEGREES - 0.35) * SNIPER_PRECISION
const SNIPER_LEAD := 0.65 + (0.9 - 0.65) * SNIPER_PRECISION
static func sniper(w:Dictionary)->bool:
	return w.get("category","")=="sniper" or str(w.get("template","")).begins_with("sniper_")
static func reach(w:Dictionary)->float:
	return float(w.get("mortar",w.get("tuning",{})).get("range",150))
static func minimum_range(w:Dictionary)->float:
	return Launcher.mortar_min(w.mortar) if w.has("mortar") else 0.0
static func operable(actor: WarCombatActor, index: int) -> bool:
	var w := actor.arsenal.active_weapons[index]
	return not (actor.arsenal.damage_blocked(index) or w.get("disabled",false) or w.get("placeholder",false) or w.id=="none")

# Bits returned by WarAiDrive.read_stock. A blocked slot is zeroed by
# BattleAI.inventory before scoring, using the active weapon's part rules.
const ROUND := 1
const STOCK := 2

static func ready(actor: WarCombatActor, index: int, stock := PackedByteArray()) -> bool:
	if not stock.is_empty(): return (stock[index] & ROUND) != 0
	return operable(actor, index) and actor.arsenal.native_kernel.has_round(index)

static func aligned(actor:WarCombatActor,w:Dictionary,direction:Vector2,threshold:float)->bool:
	var mount:Dictionary=w.get("muzzle",{})
	if mount.has("mounts") and not mount.mounts.is_empty():mount=mount.mounts[0]
	var angle:float=actor.facing+float(actor.turret_angles.get(mount.get("bone",""),0))
	return Vector2.from_angle(angle).dot(direction.normalized())>threshold
static func select(ai,actor:WarCombatActor,state:Dictionary,target:WarCombatActor,distance:float,personality:int)->int:
	return _select(ai,actor,state,target,distance,personality,target.UnitEnvironment.airborne(target),actor.UnitEnvironment.melee_contact(actor,target),ai.inventory(actor))

static func _select(ai,actor:WarCombatActor,state:Dictionary,target:WarCombatActor,distance:float,personality:int,airborne:bool,melee_allowed:bool,stock:PackedByteArray)->int:
	# No rescoring or bombing prediction while a channel owns the slot.
	if is_finite(actor.arsenal.stream_heading) or actor.arsenal.action_locked(): return actor.slot
	var selected:=actor.slot
	var best:float=-INF
	const EMPTY := {}
	var ranged:=false
	var weapons := actor.arsenal
	for index in weapons.simulated_slots:
		if (stock[index] & STOCK) and weapons.capacities[index] > 0 and weapons.plans[index].ranged:
			ranged=true
			break
	var bomb_window:=-1
	for raw in actor.model.main_slots:
		var index := int(raw)
		if not stock[index]: continue
		var w := actor.arsenal.active_weapons[index]
		var spec := actor.arsenal.plans[index]
		if w.get("counter",EMPTY).get("active",false) and not target.arsenal.melee_active():continue
		var melee := not spec.ranged
		if melee and not melee_allowed:continue
		var available := (stock[index] & ROUND) != 0
		if not available and melee:continue
		var in_reach: bool = melee and distance <= ai.melee_engage_range(w)
		if melee and ranged and not in_reach:continue
		if w.has("mortar") and distance<minimum_range(w):continue
		if airborne and Launcher.ground_only(w):continue
		var value := spec.damage_rate
		if w.has("airBomb"):
			if actor.elevation<=13 or airborne:continue
			if available and Special.bombing_solution(actor,target,w,index).aligned:bomb_window=index
		if not available:value*=0.001
		if melee:value*= (5.0 if personality==0 else 1.6 if personality==1 else 2.6) if in_reach else 0.01
		elif not w.has("airBomb") and distance>spec.max_range:value*=0.05
		elif personality==1:value*=1.35
		if spec.sniper and distance<400:value*=0.35
		if w.has("mortar"):value*=1.5 if distance>1000 else 0.5
		if index==actor.slot:value*=1.2
		if value>best:best=value;selected=index
	if bomb_window>=0:selected=bomb_window
	var current:=actor.arsenal.active_weapons[actor.slot]
	var usable:=ready(actor,actor.slot,stock)
	if not melee_allowed and not actor.arsenal.plans[actor.slot].ranged:usable=false
	if ranged and not actor.arsenal.plans[actor.slot].ranged and distance>ai.melee_engage_range(current) and not actor.arsenal.melee_active():usable=false
	if bomb_window>=0 and actor.slot!=bomb_window:usable=false
	if current.has("mortar") and distance<minimum_range(current):usable=false
	if airborne and Launcher.ground_only(current):usable=false
	if usable and (actor.arsenal.switch_remaining>0 or actor.arsenal.attacking() or ai.world.elapsed<float(state.get("weapon_until",0))):return actor.slot
	if selected!=actor.slot:
		var next:=actor.arsenal.active_weapons[selected]
		state.weapon_until=ai.world.elapsed+maxf(0.8,float(next.get("tuning",{}).get("switchTime",0.2))+maxf(actor.arsenal.plans[selected].charge,float(next.get("lockSeconds",0)))+0.25)
	return selected
static func wants_fire(actor:WarCombatActor,index:int,clear:bool,distance:float,secondary:bool=false,stock:=PackedByteArray())->bool:
	if not clear or not ready(actor,index,stock): return false
	var spec := actor.arsenal.plans[index]
	if distance > spec.max_range + 20: return false
	var w := actor.arsenal.active_weapons[index]
	var charging := spec.charge
	if charging>0:
		var charge:float=actor.arsenal.secondary_charge if secondary else actor.arsenal.charge
		return charge<charging
	if float(w.get("lockSeconds",0))>0 and actor.arsenal.lock_progress[index]<1:return false
	return not (actor.arsenal.secondary_held if secondary else actor.fire_held) if w.get("fireMode","auto")!="auto" else true
static func artillery_safe(ai,actor:WarCombatActor,w:Dictionary,point:Vector2)->bool:
	if point.x<0 or point.y<0 or point.x>Session.city.width or point.y>Session.city.height:return false
	if not w.has("airBomb") and actor.position.distance_squared_to(point)>reach(w)*reach(w):return false
	var radius:=float(w.get("explosionRadius",w.get("mortar",{}).get("blastRadius",156)))+float(w.get("mortar",{}).get("radius",0))+WarCombatActor.RADIUS
	return not ai.world.spatial.native_grid.ally_in_blast(point,radius,actor.team)
static func plan(ai,actor:WarCombatActor,state:Dictionary,target:WarCombatActor,destination:Vector2,retreat:bool,personality:int)->Dictionary:
	var result:Dictionary={"aim":Vector2.from_angle(actor.facing),"move":Vector2.ZERO,"fire":false,"secondary":false,"guard":false,"slot":actor.slot,"clear":false,"distance":INF,"destination":destination,"scoped":false,"artillery_slot":-1,"target":destination,"perceived":false}
	if target==null:return result
	var offset:Vector2=target.position-actor.position
	var distance:=offset.length();result.distance=distance
	# Both weapons use the same actor pair for this decision. Never cache
	# elevation or slot data between decisions (flight, damage and modes).
	var airborne := target.UnitEnvironment.airborne(target)
	var melee_allowed := actor.UnitEnvironment.melee_contact(actor,target)
	var stock: PackedByteArray = ai.inventory(actor)
	var slot:=_select(ai,actor,state,target,distance,personality,airborne,melee_allowed,stock);result.slot=slot
	var w:=actor.arsenal.active_weapons[slot]
	var slot_plan := actor.arsenal.plans[slot]
	var mortar:=w.has("mortar")
	var scoped:=slot_plan.sniper
	var melee:=not slot_plan.ranged
	var visible:bool=ai.in_sight(actor,target)
	var reacted:bool=ai.world.elapsed>=float(state.get("fire_after",0))
	result.perceived=visible and reacted
	var open:bool=visible and ai.StructureCombat.clear_corridor(ai,actor.position,target.position)
	var hit:Dictionary=ai.StructureCombat.obstacle(ai,actor,target.position,false) if visible and not open else {}
	var direct:bool=visible and hit.is_empty()
	# Keep the mobile target while breaching a hostile facility in its way.
	if result.perceived and not retreat and not mortar and not w.has("airBomb") and not hit.is_empty():
		ai.StructureCombat.engage(ai,actor,state,result,target.position,false,hit)
		if result.clear:return result
	var needs_path:bool=direct and not open and (melee or distance>slot_plan.max_range) and not ai.world.line_clear(actor.position,target.position)
	result.clear=result.perceived and (mortar or direct and not needs_path)
	var seconds:=minf(0.6,distance/maxf(500,float(w.get("tuning",{}).get("speed",0))))
	var aim:Vector2=offset+target.velocity*seconds*(SNIPER_LEAD if scoped else 0.65)
	aim=aim.rotated(deg_to_rad(SNIPER_AIM_ERROR_DEGREES if scoped else ORDINARY_AIM_ERROR_DEGREES)*sin(ai.world.elapsed*1.7+actor.actor_id*2.39))
	result.aim=aim;result.target=actor.position+aim
	var desired:=minf(950,slot_plan.max_range*(0.52 if personality==0 else 0.78 if personality==1 else 0.72)) if not melee else slot_plan.max_range*0.65
	if scoped:desired=slot_plan.max_range*SNIPER_DISTANCE_RATIO
	if mortar:desired=maxf(minimum_range(w)+100,slot_plan.max_range*ARTILLERY_DISTANCE_RATIO)
	result.scoped=scoped and direct and distance>400 and not retreat
	if mortar:
		var point:Vector2=target.position+target.velocity*minf(1.0/Launcher.MORTAR_SPEED_SCALE,Launcher.mortar_duration(w.mortar)*0.35)
		result.target=point;result.aim=point-actor.position
		if result.clear and not retreat and ready(actor,slot,stock) and actor.arsenal.weapon_ready[slot]<=0 and not actor.arsenal.attacking() and Launcher.mortar_in_range(w.mortar, actor.position.distance_to(point)) and not airborne and artillery_safe(ai,actor,w,point):result.artillery_slot=slot
	else:
		var alignment:bool=aligned(actor,w,aim,0.5 if melee else 0.995 if scoped else 0.92)
		if melee:result.fire=melee_allowed and ready(actor,slot,stock) and result.clear and alignment and not actor.order_fire and distance<ai.melee_engage_range(w)
		else:result.fire=wants_fire(actor,slot,result.clear and alignment,distance,false,stock) and not (airborne and Launcher.ground_only(w))
	if actor.secondary_slot>=0:
		var index:=actor.secondary_slot;var secondary:=actor.arsenal.active_weapons[index]
		if secondary.has("mortar"):
			if result.artillery_slot<0 and visible and reacted and not retreat and distance>=minimum_range(secondary) and distance<=reach(secondary) and not airborne and ready(actor,index,stock) and actor.arsenal.weapon_ready[index]<=0 and not actor.arsenal.attacking() and artillery_safe(ai,actor,secondary,target.position):
				result.artillery_slot=index;result.target=target.position;result.fire=false
		elif actor.arsenal.plans[index].ranged or melee_allowed:
			if not (airborne and Launcher.ground_only(secondary)):
				result.secondary=wants_fire(actor,index,direct and reacted and aligned(actor,secondary,offset,0.92),distance,true,stock)
	result.guard=distance<(340 if personality==1 else 290) and target.arsenal.melee_active() and not actor.arsenal.melee_active()
	if not retreat:
		result.destination=target.position
		if result.clear:
			var radial := offset.normalized()
			var approach := distance
			if actor.in_space:
				var relative: Vector2 = target.velocity - actor.velocity
				approach += relative.dot(radial) * minf(0.8, ai.Navigation.space_drag(actor))
				# End the boost before crossing the desired firing range.
				state.braking = absf(approach - desired) < maxf(140, actor.motor.speeds[6] * 0.4)
			var vehicle := not actor.motor.vehicle.is_empty()
			if melee:
				# Close on the target, then shed transverse inertia. A permanent
				# strafe here makes two melee units orbit one another indefinitely.
				var hold := minf(desired, ai.melee_engage_range(w) * 0.55)
				var gap := approach - hold
				state.braking = gap < 160.0 or distance < hold + 55.0
				if gap > 18.0 and distance > hold:
					result.move = radial * clampf(gap / 100.0, 0.2, 1.0)
			elif approach > desired + 100:
				result.move = radial
			elif approach < desired - 140 and not vehicle:
				result.move = -radial
			elif not vehicle and not scoped and not mortar and distance > 300:
				# Reposition in short, alternating bursts between volleys.
				var phase := fmod(ai.world.elapsed + actor.actor_id * 0.71, 5.0)
				if fmod(phase, 2.5) < 0.8:
					result.move = radial.orthogonal() * (0.65 if phase < 2.5 else -0.65)
			if actor.in_space and not vehicle and (melee or distance <= 300):
				var lateral := actor.velocity.slide(radial) if not radial.is_zero_approx() else actor.velocity
				var correction := lateral / maxf(60, actor.motor.speeds[0])
				result.move = (Vector2(result.move) - correction.limit_length(0.72)).limit_length()
	if w.has("airBomb") and not retreat:Special.bombing_plan(ai,actor,target,w,result)
	Special.counter_plan(actor,target,w,result)
	if actor.arsenal.channeling() or result.artillery_slot>=0:result.move=Vector2.ZERO;result.fire=false;result.secondary=false
	return result
