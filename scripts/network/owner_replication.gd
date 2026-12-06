extends RefCounted
# The owner runs its controls and weapons. The battle authority owns consequences.
const MOTION = ["velocity", "facing", "boost_heat", "boost_exhausted", "slot", "secondary_slot", "ammo", "cooldown", "reload_remaining", "reload_slot", "elevation", "submerged", "over_water", "in_space", "boosting", "guarding", "turret_angles", "order_target", "order_aim", "order_zoom", "order_scoped", "order_move", "order_fire", "order_secondary", "order_boost", "order_guard"]
const WEAPONS = ["weapon_ready", "reserves", "reloads", "heats", "locked", "lock_progress", "switch_remaining", "charge", "charge_slot", "secondary_charge", "secondary_charge_slot", "combo", "combo_slot", "combo_age", "serial", "special_stage", "counter_stance", "channel_remaining", "artillery_slot", "artillery_age"]
const MOTOR = ["boost_age", "boost_held", "boost_initial_speed", "boost_cooldown", "foot_clock"]
const SKILLS = ["age", "remaining", "cooldown", "charge", "charging_id", "detonation_remaining", "flying", "transformed", "evasion", "evade_direction"]
const FEEDBACK = ["boostStart", "evasion", "waterTransition", "meleeSwing", "reloadStart", "reloadEnd", "switchMelee", "switchRanged", "chargeStart", "chargeReady", "empty", "systemStart", "systemEnd", "ability", "landing"]
var net
var epochs:Dictionary={}
var revisions:Dictionary={}
var initialized:=false
var outbox:Array=[]
var local_events:=0
var seen_events:Dictionary={}
var remote_age:Dictionary={}
var melee_hits:Dictionary={}
var receiving:=false
var combat_signatures:Dictionary={}
func refresh_consequences(actor):
 var signature=[actor.hp<=0,actor.stun_remaining>0,actor.health.knocked_down,not actor.clash.is_empty(),actor.arsenal.special_stage]
 if combat_signatures.has(actor.actor_id) and combat_signatures[actor.actor_id]!=signature:revisions[actor.actor_id]=revision(actor)+1
 combat_signatures[actor.actor_id]=signature.duplicate(true)
func _init(value):net=value
func local(actor) -> bool:
 return actor==net.world.player and actor.owner_peer==LobbyClient.peer_id and not net.authority
func remote(actor) -> bool:
 return net.authority and actor.owner_peer>0 and actor.owner_peer!=LobbyClient.peer_id and remote_age.has(actor.actor_id)
func epoch(actor) -> int:return int(epochs.get(actor.actor_id,0))
func revision(actor) -> int:return int(revisions.get(actor.actor_id,0))
func spawned(actor):
 epochs[actor.actor_id]=epoch(actor)+1;revisions[actor.actor_id]=0
 remote_age.erase(actor.actor_id);melee_hits.erase(actor.actor_id)
func consequences(actor,event:String):
 if event in ["stagger","daze","stun","clash","clashWin","shieldBreak","death"]:revisions[actor.actor_id]=revision(actor)+1
func record(actor,event:String,detail:Dictionary):
 if receiving or not local(actor) or not initialized or not event in FEEDBACK:return
 queue(["fx",event,net.Codec.clean(detail)])
func queue(event:Array):
 if outbox.size()>=128:return
 local_events+=1;outbox.append([local_events,event])
func shot(actor,origin:Vector2,direction:Vector2,weapon:Dictionary):
 var payload:Dictionary=net.Codec.clean(weapon)
 payload.erase("guidance_target");payload.erase("hit_ids")
 var guided=weapon.get("guidance_target")
 var target_id:int=guided.actor_id if is_instance_valid(guided) else -1
 payload.owner_event=local_events+1
 queue(["shot",origin,direction,payload,target_id])
 # Cosmetic projectiles are advanced by presentation only, never collision/damage.
 if not weapon.has("melee_stage"):
  var visual_weapon:Dictionary=weapon.duplicate(true);visual_weapon.owner_event=local_events
  net.world.projectile_system.fire(actor,origin,direction,visual_weapon)
func capture(actor) -> Dictionary:
 return {"epoch":epoch(actor),"revision":revision(actor),"position":actor.position,"motor":net.values(actor.motor,MOTOR),"motion":net.values(actor,MOTION),"weapons":net.values(actor.arsenal,WEAPONS),"visual":net.values(actor.visual,net.VISUAL_FIELDS),"skills":net.values(actor.abilities,SKILLS),"system":actor.abilities.active.get("id",""),"transformed":actor.abilities.transformed,"events":outbox.duplicate(true)}
func valid(state:Dictionary) -> bool:
 if not state.get("position") is Vector2 or not state.position.is_finite():return false
 for pair in [["motion",MOTION],["weapons",WEAPONS],["visual",net.VISUAL_FIELDS],["skills",SKILLS]]:
  if not state.get(pair[0]) is Array or state[pair[0]].size()!=pair[1].size():return false
 if state.has("motor") and (not state.motor is Array or state.motor.size()!=MOTOR.size()):return false
 return finite_tree(state) and state.get("events",[]) is Array and state.get("events",[]).size()<=128
func finite_tree(value) -> bool:
 if value is float:return is_finite(value)
 if value is Vector2:return value.is_finite()
 if value is Array:
  for item in value:
   if not finite_tree(item):return false
 if value is Dictionary:
  for item in value.values():
   if not finite_tree(item):return false
 return true
func accept(actor,state:Dictionary):
 if not valid(state) or int(state.get("epoch",-1))!=epoch(actor) or actor.hp<=0 or actor.entry_remaining>0:return
 var fresh:=int(state.get("revision",-1))==revision(actor)
 if not fresh:return
 var previous_form:bool=actor.abilities.transformed
 if bool(state.get("transformed",false))!=previous_form:actor.change_form(bool(state.transformed))
 if not compatible(actor,state):
  if previous_form!=bool(state.get("transformed",false)):actor.change_form(previous_form)
  return
 if state.has("motor"):
  for i in range(MOTOR.size()):
   if typeof(actor.motor.get(MOTOR[i]))!=typeof(state.motor[i]):return
 var previous_system:String=str(actor.abilities.active.get("id",""))
 var locked:bool=actor.stun_remaining>0 or not actor.clash.is_empty()
 if not locked:actor.position=state.position.clamp(Vector2(32,32),actor.motor.bounds)
 net.assign_values(actor,MOTION,state.motion)
 if actor.emergency_return_remaining >= 0 and (actor.order_move.length_squared()>0.0001 or actor.order_fire or actor.order_secondary or actor.order_boost):actor.cancel_emergency_return()
 if state.has("motor"):net.assign_values(actor.motor,MOTOR,state.motor)
 net.assign_values(actor.arsenal,WEAPONS,state.weapons)
 if actor.clash.is_empty():net.assign_values(actor.visual,net.VISUAL_FIELDS,state.visual)
 net.assign_values(actor.abilities,SKILLS,state.skills)
 actor.abilities.active=actor.abilities.by_id.get(str(state.get("system","")),{})
 if previous_system!=str(actor.abilities.active.get("id","")):
  actor.abilities._system_visual(actor.abilities.active)
  actor.abilities.detonation=actor.abilities.active.get("selfDestruct",{}).duplicate()
 if locked:
  actor.boosting=false;actor.guarding=false;actor.arsenal.jobs.clear();actor.arsenal.combo=-1
 if actor.stun_remaining>0:actor.visual.state_clip="Common_Stagger" if actor.health.knocked_down else "Common_Daze"
 elif actor.visual.state_clip in ["Common_Daze","Common_Stagger","Common_Stun"]:
  actor.visual.state_clip="";actor.visual.idle_hold_pose={};actor.visual.idle_hold_until=0
 remote_age[actor.actor_id]=0.0
 for envelope in state.get("events",[]):
  if not envelope is Array or envelope.size()!=2 or not envelope[0] is int or not envelope[1] is Array:continue
  if int(envelope[0])<=int(seen_events.get(actor.actor_id,-1)):continue
  seen_events[actor.actor_id]=int(envelope[0]);var e:Array=envelope[1]
  if e.is_empty():continue
  if e[0]=="shot" and e.size()==5 and not locked and e[1] is Vector2 and e[2] is Vector2 and e[3] is Dictionary:
   var weapon:Dictionary=e[3]
   if not actor.weapon_ids.has(weapon.get("id","")):continue
   if int(e[4])>=0 and int(e[4])<net.world.actors.size():weapon.guidance_target=net.world.actors[int(e[4])]
   if weapon.has("melee_stage"):
    var key=str(epoch(actor))+":"+str(weapon.get("attack_id",actor.arsenal.serial))
    var cache:Dictionary=melee_hits.get(actor.actor_id,{})
    if cache.get("key","")!=key:cache={"key":key,"hits":{}}
    melee_hits[actor.actor_id]=cache;weapon.hit_ids=cache.hits
   actor.invulnerable=0
   net.world._fire(actor,e[1],e[2],weapon)
  elif e[0]=="fx" and e.size()==3 and e[1] in FEEDBACK and e[2] is Dictionary:
   if e[1]=="systemStart":actor.hp=minf(actor.attributes.hp,actor.hp+actor.attributes.hp*float(actor.abilities.active.get("heal",0)))
   if e[1]=="evasion":
    actor.dp=0;actor.stun_remaining=0;actor.health.knocked_down=false;actor.health.dp_delay=0;actor.visual.state_clip="";actor.invulnerable=maxf(actor.invulnerable,0.35)
   net.world._feedback(actor,e[1],e[2])
func step_remote(actor,delta:float):
 var age:float=remote_age.get(actor.actor_id,0.0);remote_age[actor.actor_id]=age+delta
 actor.sim_time+=delta;actor.invulnerable=maxf(0,actor.invulnerable-delta)
 actor.health.step(delta)
 if actor.hp<=0:return
 actor.abilities.update_system(delta,false)
 if actor.stun_remaining>0:
  if actor.knockback.length_squared()>1:
   actor.velocity=actor.knockback;actor.knockback=actor.knockback.move_toward(Vector2.ZERO,525*delta)
  actor.motor.brake(delta)
 elif age<0.15 and actor.clash.is_empty():
  actor.move_and_slide();actor.position=actor.position.clamp(Vector2(32,32),actor.motor.bounds)
 actor.visual.position=Vector2(0,-actor.elevation)
 actor.visual.scale=Vector2.ONE*2.6*clampf(1+(actor.elevation-1)*0.008,0.85,1.65)
 actor.visual.shield_visible=actor.shield_hp>0
 actor.visual.rotation=actor.facing+actor.abilities.evasion_rotation(age)
 actor.visual.advance_animation(delta)
func compatible(actor,state:Dictionary) -> bool:
 for pair in [[actor,MOTION,"motion"],[actor.arsenal,WEAPONS,"weapons"],[actor.visual,net.VISUAL_FIELDS,"visual"],[actor.abilities,SKILLS,"skills"]]:
  for i in range(pair[1].size()):
   var expected=pair[0].get(pair[1][i]);var incoming=state[pair[2]][i]
   if typeof(expected)!=typeof(incoming):return false
   if expected is Array and expected.size()!=incoming.size():return false
 var slot:int=state.motion[MOTION.find("slot")]
 var secondary:int=state.motion[MOTION.find("secondary_slot")]
 return slot>=0 and slot<actor.weapon_ids.size() and secondary>=-1 and secondary<actor.weapon_ids.size()
func save_local(actor) -> Dictionary:
 return {"position":actor.position,"motor":net.values(actor.motor,MOTOR),"motion":net.values(actor,MOTION),"weapons":net.values(actor.arsenal,WEAPONS),"visual":net.values(actor.visual,net.VISUAL_FIELDS),"skills":net.values(actor.abilities,SKILLS),"system":actor.abilities.active,"config":actor.config.duplicate(true),"jobs":actor.arsenal.jobs.duplicate(true),"targets":actor.arsenal.lock_targets.duplicate()}
func restore_local(actor,saved:Dictionary):
 actor.position=saved.position
 net.assign_values(actor.motor,MOTOR,saved.motor)
 net.assign_values(actor,MOTION,saved.motion);net.assign_values(actor.arsenal,WEAPONS,saved.weapons)
 net.assign_values(actor.visual,net.VISUAL_FIELDS,saved.visual);net.assign_values(actor.abilities,SKILLS,saved.skills)
 actor.arsenal.jobs=saved.jobs;actor.arsenal.lock_targets=saved.targets
 actor.abilities.active=saved.system
 actor.visual.shield_visible=actor.shield_hp>0
