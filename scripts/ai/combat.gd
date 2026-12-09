extends RefCounted
const Special=preload("res://scripts/ai/special_tactics.gd")
# Weapon capabilities, not unit IDs, select the combat policy.
const SNIPER_DISTANCE_RATIO := 0.82
const ARTILLERY_DISTANCE_RATIO := 0.78
const MIN_ARTILLERY_DISTANCE := 450.0
const SNIPER_AIM_ERROR_DEGREES := 0.35
const ORDINARY_AIM_ERROR_DEGREES := 3.5
static func sniper(w:Dictionary)->bool:
	return w.get("category","")=="sniper" or str(w.get("template","")).begins_with("sniper_")
static func reach(w:Dictionary)->float:
	return float(w.get("mortar",w.get("tuning",{})).get("range",150))
static func minimum_range(w:Dictionary)->float:
	return float(w.get("mortar",{}).get("minRange",maxf(MIN_ARTILLERY_DISTANCE,float(w.get("explosionRadius",0))*1.5))) if w.has("mortar") else 0.0
static func operable(actor:WarCombatActor,index:int)->bool:
	var w:=actor.weapon_data(index)
	if w.get("disabled",false) or w.get("placeholder",false) or w.id=="none":return false
	if not w.get("anyParts",[]).is_empty() and w.anyParts.all(func(part):return part in actor.broken_parts):return false
	for part in w.get("requiredParts",[]):
		if part in actor.broken_parts:return false
	return true
static func ready(actor:WarCombatActor,index:int)->bool:
	if not operable(actor,index):return false
	var w:=actor.weapon_data(index)
	if actor.arsenal.locked[index] or actor.arsenal.reloads[index]>0:return false
	return actor.arsenal.reserves[index]>0 if w.get("heat") is Dictionary else actor.capacity(index)==0 or actor.ammo[index]>0
static func aligned(actor:WarCombatActor,w:Dictionary,direction:Vector2,threshold:float)->bool:
	var mount:Dictionary=w.get("muzzle",{})
	if mount.has("mounts") and not mount.mounts.is_empty():mount=mount.mounts[0]
	var angle:float=actor.facing+float(actor.turret_angles.get(mount.get("bone",""),0))
	return Vector2.from_angle(angle).dot(direction.normalized())>threshold
static func select(ai,actor:WarCombatActor,state:Dictionary,target,distance:float,personality:int)->int:
	var selected:=actor.slot
	var best:float=-INF
	var ranged:bool=ai.has_ranged_ammo(actor)
	var bomb_window:=-1
	for raw in actor.model.main_slots:
		var index:=int(raw);var w:=actor.weapon_data(index)
		if not operable(actor,index):continue
		if w.get("counter",{}).get("active",false) and not target.arsenal.melee_active():continue
		var melee:bool=not w.get("combos",[]).is_empty()
		var available:=ready(actor,index)
		if not available and (melee or actor.ammo[index]+actor.arsenal.reserves[index]<=0):continue
		if melee and ranged and distance>ai.melee_engage_range(w):continue
		if w.has("mortar") and (distance<minimum_range(w) or target.elevation>15):continue
		var damage:=maxf(float(w.get("damage",0)),float(w.get("explosionDamage",0)))
		var value:=damage/maxf(0.2,float(w.get("tuning",{}).get("interval",1)))
		if w.has("airBomb"):
			if actor.elevation<=13 or target.elevation>15:continue
			if available and Special.bombing_solution(actor,target,w,index).aligned:bomb_window=index
		if not available:value*=0.001
		if melee:value*= (5.0 if personality==0 else 1.6 if personality==1 else 2.6) if distance<=ai.melee_engage_range(w) else 0.01
		elif not w.has("airBomb") and distance>reach(w):value*=0.05
		elif personality==1:value*=1.35
		if sniper(w) and distance<400:value*=0.35
		if w.has("mortar"):value*=1.5 if distance>1000 else 0.5
		if index==actor.slot:value*=1.2
		if value>best:best=value;selected=index
	if bomb_window>=0:selected=bomb_window
	var current:=actor.weapon_data()
	var usable:=ready(actor,actor.slot)
	if ranged and not current.get("combos",[]).is_empty() and distance>ai.melee_engage_range(current) and not actor.arsenal.melee_active():usable=false
	if bomb_window>=0 and actor.slot!=bomb_window:usable=false
	if current.has("mortar") and (distance<minimum_range(current) or target.elevation>15):usable=false
	if actor.arsenal.action_locked() or usable and (actor.arsenal.switch_remaining>0 or actor.arsenal.attacking() or ai.world.elapsed<float(state.get("weapon_until",0))):return actor.slot
	if selected!=actor.slot:
		var next:=actor.weapon_data(selected)
		state.weapon_until=ai.world.elapsed+maxf(0.8,float(next.get("tuning",{}).get("switchTime",0.2))+maxf(float(next.get("chargeSeconds",0)),float(next.get("lockSeconds",0)))+0.25)
	return selected
static func wants_fire(actor:WarCombatActor,index:int,clear:bool,distance:float,secondary:bool=false)->bool:
	var w:=actor.weapon_data(index)
	if not clear or not ready(actor,index) or distance>reach(w)+20:return false
	var charging:=float(w.get("chargeSeconds",0))
	var charge:float=actor.arsenal.secondary_charge if secondary else actor.arsenal.charge
	if charging>0:return charge<charging
	if float(w.get("lockSeconds",0))>0 and actor.arsenal.lock_progress[index]<1:return false
	return not (actor.arsenal.secondary_held if secondary else actor.fire_held) if w.get("fireMode","auto")!="auto" else true
static func artillery_safe(ai,actor:WarCombatActor,w:Dictionary,point:Vector2)->bool:
	if point.x<0 or point.y<0 or point.x>Session.city.width or point.y>Session.city.height:return false
	if not w.has("airBomb") and actor.position.distance_squared_to(point)>reach(w)*reach(w):return false
	var radius:=float(w.get("explosionRadius",w.get("mortar",{}).get("blastRadius",156)))+float(w.get("mortar",{}).get("radius",0))+WarCombatActor.RADIUS
	ai.world.spatial.query_into(ai.nearby_actors,point,radius)
	for ally in ai.nearby_actors:
		if ally.team==actor.team and ally.hp>0 and not ally.awaiting_deployment:return false
	return true
static func plan(ai,actor:WarCombatActor,state:Dictionary,target,destination:Vector2,retreat:bool,personality:int)->Dictionary:
	var result:Dictionary={"aim":Vector2.from_angle(actor.facing),"move":Vector2.ZERO,"fire":false,"secondary":false,"guard":false,"slot":actor.slot,"clear":false,"distance":INF,"destination":destination,"scoped":false,"artillery_slot":-1,"target":destination,"perceived":false}
	if target==null:return result
	var offset:Vector2=target.position-actor.position
	var distance:=offset.length();result.distance=distance
	var slot:=select(ai,actor,state,target,distance,personality);result.slot=slot
	var w:=actor.weapon_data(slot);var mortar:=w.has("mortar");var scoped:=sniper(w)
	var melee:bool=not w.get("combos",[]).is_empty()
	var visible:bool=ai.in_sight(actor,target)
	var direct:bool=visible and ai.world.line_clear(actor.position,target.position)
	var reacted:bool=ai.world.elapsed>=float(state.get("fire_after",0))
	result.perceived=visible and reacted
	result.clear=visible and (mortar or direct) and reacted
	var seconds:=minf(0.6,distance/maxf(500,float(w.get("tuning",{}).get("speed",0))))
	var aim:Vector2=offset+target.velocity*seconds*(0.9 if scoped else 0.65)
	aim=aim.rotated(deg_to_rad(SNIPER_AIM_ERROR_DEGREES if scoped else ORDINARY_AIM_ERROR_DEGREES)*sin(ai.world.elapsed*1.7+actor.actor_id*2.39))
	result.aim=aim;result.target=actor.position+aim
	var desired:=minf(950,reach(w)*(0.52 if personality==0 else 0.78 if personality==1 else 0.72)) if not melee else reach(w)*0.65
	if scoped:desired=reach(w)*SNIPER_DISTANCE_RATIO
	if mortar:desired=maxf(minimum_range(w)+100,reach(w)*ARTILLERY_DISTANCE_RATIO)
	result.scoped=scoped and direct and distance>400 and not retreat
	if mortar:
		var point:Vector2=target.position+target.velocity*minf(1.0,float(w.mortar.get("delay",1))*0.35)
		result.target=point;result.aim=point-actor.position
		if result.clear and not retreat and ready(actor,slot) and actor.arsenal.weapon_ready[slot]<=0 and not actor.arsenal.attacking() and distance>=minimum_range(w) and target.elevation<=15 and artillery_safe(ai,actor,w,point):result.artillery_slot=slot
	else:
		var alignment:bool=aligned(actor,w,aim,0.5 if melee else 0.995 if scoped else 0.92)
		result.fire=wants_fire(actor,slot,result.clear and alignment,distance)
		if melee:result.fire=ready(actor,slot) and result.clear and alignment and not actor.order_fire and distance<ai.melee_engage_range(w)
	if actor.secondary_slot>=0:
		var index:=actor.secondary_slot;var secondary:=actor.weapon_data(index)
		if secondary.has("mortar"):
			if result.artillery_slot<0 and visible and reacted and not retreat and distance>=minimum_range(secondary) and distance<=reach(secondary) and target.elevation<=15 and ready(actor,index) and actor.arsenal.weapon_ready[index]<=0 and not actor.arsenal.attacking() and artillery_safe(ai,actor,secondary,target.position):
				result.artillery_slot=index;result.target=target.position;result.fire=false
		else:result.secondary=wants_fire(actor,index,direct and reacted and aligned(actor,secondary,offset,0.92),distance,true)
	result.guard=distance<(340 if personality==1 else 290) and target.arsenal.melee_active() and not actor.arsenal.melee_active()
	if not retreat:
		result.destination=target.position
		if result.clear:
			if distance>desired+100:result.move=offset.normalized()
			elif distance<desired-140 and not melee:result.move=-offset.normalized()
			elif not scoped and not mortar:result.move=offset.normalized().orthogonal()*(1 if actor.actor_id%2 else -1)*0.65
	if w.has("airBomb") and not retreat:Special.bombing_plan(ai,actor,target,w,result)
	Special.counter_plan(actor,target,w,result)
	if actor.arsenal.channeling() or result.artillery_slot>=0:result.move=Vector2.ZERO;result.fire=false;result.secondary=false
	return result
