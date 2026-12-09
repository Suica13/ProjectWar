extends RefCounted
# Stationary objectives share weapon readiness and firing rules with unit combat.
static func apply(ai,actor:WarCombatActor,plan:Dictionary,point:Vector2)->void:
 var offset:=point-actor.position
 var distance:=offset.length()
 var best:float=-INF
 var selected:=-1
 for raw in actor.model.main_slots:
  var index:=int(raw);var weapon:=actor.weapon_data(index)
  if not ai.Combat.ready(actor,index) or not weapon.get("combos",[]).is_empty() or weapon.has("airBomb") or float(weapon.get("lockSeconds",0))>0:continue
  if distance>ai.Combat.reach(weapon):continue
  if weapon.has("mortar") and distance<ai.Combat.minimum_range(weapon):continue
  var score:=maxf(float(weapon.get("damage",0)),float(weapon.get("explosionDamage",0)))/maxf(0.2,float(weapon.get("tuning",{}).get("interval",1)))
  if score>best:best=score;selected=index
 if selected<0:return
 var weapon:=actor.weapon_data(selected)
 var mortar:=weapon.has("mortar")
 var direct:bool=ai.world.line_clear(actor.position,point-offset.normalized()*275)
 if not mortar and not direct:return
 plan.slot=selected;plan.aim=offset;plan.target=point;plan.move=Vector2.ZERO;plan.clear=true
 plan.scoped=ai.Combat.sniper(weapon) and distance>400
 if mortar:
  if actor.arsenal.weapon_ready[selected]<=0 and not actor.arsenal.attacking() and ai.Combat.artillery_safe(ai,actor,weapon,point):plan.artillery_slot=selected
 else:
  plan.fire=ai.Combat.wants_fire(actor,selected,ai.Combat.aligned(actor,weapon,offset,0.995 if plan.scoped else 0.95),distance)
