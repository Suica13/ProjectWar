extends RefCounted
static func obstacle(ai, actor: WarCombatActor, point: Vector2) -> Dictionary:
 var query: PhysicsRayQueryParameters2D = ai.world.projectile_system.terrain_query(actor, actor.team, actor.position, point)
 return ai.world.get_world_2d().direct_space_state.intersect_ray(query)

static func hostile_hq(ai, actor: WarCombatActor, hit: Dictionary) -> bool:
 if hit.is_empty(): return false
 var building: Dictionary = ai.world.city.buildings.get(hit.collider.get_meta("building_id", ""), {})
 return building.get("headquarters", false) and building.owner != actor.team and building.hp > 0

# Direct fire only needs to reach the first exposed face. Artillery targets the objective itself.
static func apply(ai,actor:WarCombatActor,plan:Dictionary,point:Vector2,blocking_hit:Dictionary={})->void:
 var hit := obstacle(ai,actor,point) if blocking_hit.is_empty() else blocking_hit
 var direct := hit.is_empty() or hostile_hq(ai,actor,hit)
 var offset:=point-actor.position
 var distance:=actor.position.distance_to(hit.get("position",point))
 var best:float=-INF
 var selected:=-1
 for raw in actor.model.main_slots:
  var index:=int(raw);var weapon:=actor.weapon_data(index)
  if not ai.Combat.ready(actor,index) or not weapon.get("combos",[]).is_empty() or weapon.has("airBomb") or float(weapon.get("lockSeconds",0))>0:continue
  if weapon.has("mortar"):
   if not blocking_hit.is_empty() or offset.length()<ai.Combat.minimum_range(weapon) or offset.length()>ai.Combat.reach(weapon):continue
  elif not direct or distance>ai.Combat.reach(weapon):continue
  var score:=maxf(float(weapon.get("damage",0)),float(weapon.get("explosionDamage",0)))/maxf(0.2,float(weapon.get("tuning",{}).get("interval",1)))
  if score>best:best=score;selected=index
 if selected<0:return
 var weapon:=actor.weapon_data(selected)
 var mortar:=weapon.has("mortar")
 plan.slot=selected;plan.aim=offset;plan.target=point;plan.move=Vector2.ZERO;plan.clear=true
 plan.scoped=ai.Combat.sniper(weapon) and distance>400
 if mortar:
  if actor.arsenal.weapon_ready[selected]<=0 and not actor.arsenal.attacking() and ai.Combat.artillery_safe(ai,actor,weapon,point):plan.artillery_slot=selected
 else:
  plan.fire=ai.Combat.wants_fire(actor,selected,ai.Combat.aligned(actor,weapon,offset,0.995 if plan.scoped else 0.95),distance)
