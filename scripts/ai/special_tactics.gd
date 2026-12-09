extends RefCounted
# Behaviors for authored capabilities that ordinary ranged strafing cannot handle.
static func bombing_solution(actor:WarCombatActor,target,weapon:Dictionary,index:int)->Dictionary:
 var gravity:=maxf(0.1,float(weapon.airBomb.get("gravity",50)))
 var height:=maxf(0,actor.elevation-3)
 var flight:=sqrt(2*height/gravity)
 var origin:Vector2=actor.visual.muzzle_position(index)
 var landing:Vector2=origin+actor.velocity*flight
 var intercept:Vector2=target.position+target.velocity*flight
 var blast:=float(weapon.get("explosionRadius",120))
 var aligned:bool=height>10 and target.elevation<=15 and actor.velocity.length_squared()>100 and landing.distance_squared_to(intercept)<pow(maxf(40,blast*0.7),2)
 return {"landing":landing,"intercept":intercept,"aligned":aligned}
static func bombing_plan(ai,actor:WarCombatActor,target,weapon:Dictionary,plan:Dictionary)->void:
 var solution:=bombing_solution(actor,target,weapon,int(plan.slot))
 var course:Vector2=solution.intercept-actor.position
 plan.move=course.normalized();plan.aim=course;plan.target=solution.intercept;plan.scoped=false
 plan.fire=ai.Combat.wants_fire(actor,int(plan.slot),bool(plan.perceived),0) and solution.aligned and ai.Combat.artillery_safe(ai,actor,weapon,solution.landing)
 # Keep an aircraft moving through its release window; it must not strafe in place.
 plan.clear=true
static func counter_plan(actor:WarCombatActor,target,weapon:Dictionary,plan:Dictionary)->void:
 if not weapon.get("counter",{}).get("active",false):return
 plan.guard=false
 plan.fire=plan.fire and target.arsenal.melee_active() and plan.clear and plan.distance<=float(weapon.get("tuning",{}).get("range",300))
