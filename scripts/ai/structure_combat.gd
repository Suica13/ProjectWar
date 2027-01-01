extends RefCounted

const Plans := preload("res://scripts/maps/field_structures.gd")
const MAX_RAYS := 4
const BREACH_DISTANCE := 420.0

# This mask is conservative and is invalidated by custom physics bodies.
# Only an empty corridor bypasses the ray. Ambiguous cells still need the
# exact rooftop and friendly HQ exclusions, then the ordinary path test.
static func clear_corridor(ai, origin: Vector2, point: Vector2) -> bool:
 var shots = ai.world.projectile_system
 return shots.probe_sight and shots.native_query.clear_corridor(origin,point)

static func obstacle(ai, actor: WarCombatActor, point: Vector2, probe := true) -> Dictionary:
 if probe and clear_corridor(ai,actor.position,point):return {}
 var query: PhysicsRayQueryParameters2D = ai.world.projectile_system.terrain_query(actor, actor.team, actor.position, point)
 return ai.world.get_world_2d().direct_space_state.intersect_ray(query)

static func hit_id(hit: Dictionary) -> String:
 return "" if hit.is_empty() else str(hit.collider.get_meta("building_id",""))

static func hostile(b: Dictionary, actor: WarCombatActor) -> bool:
 return not b.is_empty() and not b.get("fixed",false) and b.hp>0 and b.owner>=0 and b.owner!=actor.team and (b.headquarters or b.has("parent_hq") or b.has("kind"))

static func wall(b: Dictionary) -> bool:
 return str(b.get("kind","")).begins_with("wall")

# Keep an ID, not a physics body: a removed construction site can disappear
# between decisions. Never put a building into the mobile-unit target slot.
static func engage(ai,actor:WarCombatActor,state:Dictionary,plan:Dictionary,destination:Vector2,hq:bool,blocker:Dictionary={},steering:=Vector2.ZERO) -> void:
 var city=ai.world.city
 if not hq and blocker.is_empty() and city.tower_sites.is_empty() and ai.world.engineering.all_sites.is_empty():
  state.erase("structure_id")
  return
 var hit:=blocker
 var scan:bool=ai.world.elapsed>=float(state.get("structure_scan",0.0))
 var locked:String=state.get("structure_id","")
 if not locked.is_empty():
  var current:Dictionary=city.buildings.get(locked,{})
  if not hostile(current,actor):
   state.erase("structure_id")
   scan=true
  elif not scan and not wall(current):
   if try_site(ai,actor,plan,locked,current):return
   state.erase("structure_id")
   scan=true
 if hit.is_empty() and (hq or scan or not locked.is_empty()):
  var to:=destination if hq else actor.position.move_toward(destination,BREACH_DISTANCE)
  hit=obstacle(ai,actor,to)
 var id:=hit_id(hit)
 var b:Dictionary=city.buildings.get(id,{})
 # The next waypoint can turn away from the final goal. A new obstruction
 # along this short leg may not intersect the ray to the destination.
 if blocker.is_empty() and not steering.is_zero_approx() and (scan or not locked.is_empty()) and not hostile(b,actor):
  var ahead:=obstacle(ai,actor,actor.position+steering.normalized()*225.0)
  var ahead_id:=hit_id(ahead)
  var nearby:Dictionary=city.buildings.get(ahead_id,{})
  if hostile(nearby,actor):
   hit=ahead
   id=ahead_id
   b=nearby
 # A gun on the near face, or a hostile structure directly screening a
 # visible opponent, can be attacked without a separate search.
 if hostile(b,actor) and not b.headquarters and not wall(b):
  apply(ai,actor,plan,b.body.position,hit)
  if plan.clear:
   state.structure_id=id
   return
 if scan:
  state.structure_scan=ai.world.elapsed+0.7+0.05*float(actor.actor_id%7)
  state.erase("structure_id")
  # Only inspect emplacement IDs, never all city props or all navigation cells.
  # Bound line-of-sight probes even when many sites cluster behind terrain.
  var radius:float=ai.Perception.perception_radius(actor)
  var candidates: Array = []
  for site in city.tower_sites:
   if site.owner!=actor.team: rank_site(actor,candidates,site.id,city.buildings[site.id],radius)
  for key in ai.world.engineering.all_sites:
   rank_site(actor,candidates,key,ai.world.engineering.all_sites[key],radius)
  for candidate in candidates:
   if try_site(ai,actor,plan,candidate[1],city.buildings[candidate[1]]):
    state.structure_id=candidate[1]
    return
 if hostile(b,actor):
  if b.headquarters:
   apply(ai,actor,plan,hit.position,hit)
  elif wall(b):
   # Walls have no aggro radius. Only engage one when it actually screens
   # our route or target, after trying all higher-priority facilities.
   apply(ai,actor,plan,b.body.position,hit)
   if plan.clear: state.structure_id=id
 if not plan.clear and hq: apply(ai,actor,plan,destination,hit)

static func rank_site(actor:WarCombatActor,candidates:Array,id:String,b:Dictionary,radius:float) -> void:
 if not hostile(b,actor) or not b.get("online",true) or wall(b):return
 var range_sq:=actor.position.distance_squared_to(b.body.position)
 if range_sq>radius*radius:return
 var armed:bool=b.has("parent_hq") or Plans.TOWERS.has(b.kind)
 var score:=range_sq*(0.55 if armed else 1.0)
 var i:=candidates.size()
 while i>0 and score<candidates[i-1][0]:i-=1
 if i>=MAX_RAYS:return
 candidates.insert(i,[score,id])
 if candidates.size()>MAX_RAYS:candidates.pop_back()

static func try_site(ai,actor:WarCombatActor,plan:Dictionary,id:String,b:Dictionary) -> bool:
 var point:Vector2=b.body.position
 if actor.position.distance_to(point)>ai.Perception.perception_radius(actor):return false
 var hit:=obstacle(ai,actor,point)
 if hit_id(hit)!=id:return false
 apply(ai,actor,plan,point,hit)
 return plan.clear

# Direct fire only needs to reach the first exposed face. Artillery targets the objective itself.
static func apply(ai,actor:WarCombatActor,plan:Dictionary,point:Vector2,blocking_hit:Dictionary={}) -> void:
 var direct:=blocking_hit.is_empty() or hostile(ai.world.city.buildings.get(hit_id(blocking_hit),{}),actor)
 var distance:=actor.position.distance_to(blocking_hit.get("position",point))
 if actor.relief!=null and not actor.relief.clear(actor.position,point,actor.relief.combat_height(actor),actor.relief.ground(point)):direct=false
 var best:float=-INF
 var selected:=-1
 var secondary:=false
 for raw in actor.arsenal.simulated_slots:
  var index:=int(raw)
  var secondary_slot:bool=index==actor.secondary_slot
  if not secondary_slot and index not in actor.model.main_slots:continue
  if not ai.Combat.ready(actor,index):continue
  var weapon:=actor.weapon_data(index)
  var spec:=actor.arsenal.plans[index]
  if weapon.has("airBomb") or float(weapon.get("lockSeconds",0))>0 or weapon.id in ["Common_MultiTool","Pilot_Welder"]:continue
  if weapon.has("mortar"):
   if not blocking_hit.is_empty() and not ai.world.city.buildings.get(hit_id(blocking_hit),{}).get("headquarters",false):continue
   if actor.position.distance_to(point)<ai.Combat.minimum_range(weapon) or actor.position.distance_to(point)>spec.max_range or not ai.Combat.artillery_safe(ai,actor,weapon,point):continue
  elif not direct or distance>spec.max_range:continue
  elif not spec.ranged and (actor.UnitEnvironment.airborne(actor) or weapon.get("counter",{}).get("active",false)):continue
  var score:float=spec.damage_rate*(0.6 if secondary_slot else 1.0)
  if score>best:
   best=score
   selected=index
   secondary=secondary_slot
 if selected<0:return
 var weapon:=actor.weapon_data(selected)
 var mortar:=weapon.has("mortar")
 var aim_point:Vector2=point if mortar else blocking_hit.get("position",point)
 var offset:=aim_point-actor.position
 if not secondary:plan.slot=selected
 plan.aim=offset;plan.target=aim_point;plan.move=Vector2.ZERO;plan.clear=true;plan.distance=distance
 plan.structure=true
 plan.scoped=ai.Combat.sniper(weapon) and distance>400
 if mortar:
  if actor.arsenal.weapon_ready[selected]<=0 and not actor.arsenal.attacking():plan.artillery_slot=selected
 else:
  var aligned:bool=ai.Combat.aligned(actor,weapon,offset,0.995 if plan.scoped else 0.97)
  var fire:bool=ai.Combat.wants_fire(actor,selected,aligned,distance,secondary)
  if not actor.arsenal.plans[selected].ranged:fire=aligned and not (actor.order_secondary if secondary else actor.order_fire)
  if secondary:plan.secondary=fire
  else:plan.fire=fire
