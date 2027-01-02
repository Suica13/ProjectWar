extends RefCounted
# The owner runs its controls and weapons. The battle authority owns consequences.
const MOTION = ["velocity", "facing", "boost_heat", "boost_exhausted", "slot", "secondary_slot", "ammo", "cooldown", "reload_remaining", "reload_slot", "elevation", "submerged", "over_water", "in_space", "boosting", "guarding", "turret_angles", "order_target", "order_aim", "order_zoom", "order_scoped", "order_move", "order_fire", "order_secondary", "order_boost", "order_guard", "tackle_remaining", "tackle_cooldown", "tackle_direction"]
const WEAPONS = ["weapon_ready", "reserves", "reloads", "heats", "locked", "lock_progress", "switch_remaining", "charge", "charge_slot", "secondary_charge", "secondary_charge_slot", "combo", "combo_slot", "combo_age", "serial", "special_stage", "counter_stance", "channel_remaining", "artillery_slot", "artillery_age"]
const Throws = preload("res://scripts/core/throw_rules.gd")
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
var shot_records:Dictionary={}
var next_weld:Dictionary={}
var receiving:=false
var combat_signatures:Dictionary={}
func refresh_consequences(actor):
 var signature=[actor.hp<=0,actor.stun_remaining>0,actor.health.knocked_down,not actor.clash.is_empty(),actor.arsenal.special_stage,actor.broken_parts.size(),not actor.sfs_unit.is_empty(),actor.abilities.cooldown<0]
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
 for key in shot_records.keys():
  if str(key).begins_with(str(actor.actor_id)+":"):shot_records.erase(key)
func consequences(actor,event:String):
 if event in ["stagger","daze","stun","clash","clashWin","shieldBreak","partBreak","death"]:revisions[actor.actor_id]=revision(actor)+1
func record(actor,event:String,detail:Dictionary):
 if receiving or not local(actor) or not initialized or not event in FEEDBACK:return
 queue(["fx",event,net.Codec.clean(detail)])
func queue(event:Array):
 if outbox.size()>=128:return
 local_events+=1;outbox.append([local_events,event])
 if event[0] in ["shot","hit","melee_hit","melee_pair","tackle_start","tackle_wall","clash_press","clash_finish"] or (event[0]=="fx" and event[1] in ["evasion","boostStart","switchMelee","switchRanged"]):
  net.input_clock=maxf(net.input_clock,0.05)
# Reference only unmodified slot definitions shared with the host. Charged,
# scoped, indirect and alternate-mode payloads fall back to the complete shot.
func shot_payload(actor, weapon: Dictionary):
 if net.compact_inputs and weapon.has("runtime_slot") and not weapon.has("mortar"):
  var slot := int(weapon.runtime_slot)
  if slot >= 0 and slot < actor.model.weapons.size() and (slot in actor.model.main_slots or slot in actor.model.secondary_slots):
   var source := weapon.duplicate()
   source.erase("runtime_slot")
   source.erase("guidance_target")
   source.erase("wrist_barrel")
   source.erase("wire_barrel")
   source.erase("fixed_barrel")
   # Linked muzzles share one sound. Preserve the silent shot in the compact reference.
   var silent:bool = bool(source.get("simultaneousMounts",false)) and not source.has("sound") and actor.model.weapons[slot].has("sound")
   if silent:source.sound=actor.model.weapons[slot].sound
   if source == actor.model.weapons[slot] or actor.model.weapons[slot].has("irradiation"):
    var ref := [slot,weapon.id,int(weapon.get("fixed_barrel",weapon.get("wrist_barrel",weapon.get("wire_barrel",0))))%2]
    if silent:ref[2]=1
    if Throws.applies(weapon):ref.append_array([weapon.get("runtime_ground_target",actor.order_target),actor.position])
    return ref
 var payload:Dictionary=net.Codec.clean(weapon)
 if Throws.applies(weapon):
  payload["runtime_ground_target"]=weapon.get("runtime_ground_target",actor.order_target)
  payload["runtime_throw_origin"]=actor.position
 payload.erase("guidance_target");payload.erase("hit_ids")
 payload.owner_event=local_events+1
 return payload

static func resolve_shot(actor, ref: Variant, serial: int) -> Dictionary:
 if ref is Dictionary:return ref
 if not ref is Array or ref.size() not in [3,5] or not ref[0] is int or not ref[1] is String or not ref[2] is int:return {}
 var slot:int=ref[0]
 if slot<0 or slot>=actor.model.weapons.size() or ref[2]<0 or ref[2]>1:return {}
 if slot not in actor.model.main_slots and slot not in actor.model.secondary_slots:return {}
 var template:Dictionary=actor.model.weapons[slot]
 if template.id!=ref[1] or not template.has("projectile") or template.has("mortar"):return {}
 var result:=template.duplicate()
 if ref.size()==5:
  if not Throws.applies(template) or not ref[3] is Vector2 or not ref[4] is Vector2 or not ref[3].is_finite() or not ref[4].is_finite():return {}
  result["runtime_ground_target"]=ref[3]
  result["runtime_throw_origin"]=ref[4]
 result["runtime_slot"]=slot
 result["owner_event"]=serial
 if result.get("simultaneousMounts",false) and ref[2]==1:result.erase("sound")
 if result.get("symmetricWrist",false):result["wrist_barrel"]=ref[2]
 if result.get("volley",{}).get("fixedBarrels",false):result.fixed_barrel=ref[2]
 if result.get("delivery",{}).get("kind")=="wire":result.wire_barrel=ref[2]
 return result

func shot(actor,origin:Vector2,direction:Vector2,weapon:Dictionary):
 if weapon.has("melee_stage"):
  net.melee.swing(actor,direction,weapon);return
 var payload=shot_payload(actor,weapon)
 var guided=weapon.get("guidance_target")
 var target_id:int=guided.actor_id if is_instance_valid(guided) else -1
 queue(["shot",origin,direction,payload,target_id])
 # The owner predicts projectile collisions against locally displayed targets.
 if not weapon.has("melee_stage"):
  var visual_weapon:Dictionary=weapon.duplicate(true);visual_weapon.owner_event=local_events;visual_weapon.client_authoritative=not weapon.has("mortar")
  net.world.projectile_system.fire(actor,origin,direction,visual_weapon)
func queue_hit(actor,projectile,victim,point:Vector2,shield_hit:bool,device_id:int=-1) -> void:
 if not local(actor) or not initialized or not point.is_finite():return
 var shot_id:int=int(projectile.weapon.get("owner_event",-1))
 if shot_id<0:return
 var pellet:int=projectile.get("pellet_index",0) if projectile is Dictionary else projectile.pellet_index
 var ordinal:int=projectile.get("hit_ordinal",0) if projectile is Dictionary else projectile.hit_ordinal
 queue(["hit",shot_id,pellet,victim.actor_id if is_instance_valid(victim) else device_id,point,shield_hit,ordinal])
 net.world.projectile_system.play_impact(projectile,projectile.weapon,victim)

static func _hit_window(weapon: Dictionary) -> float:
 var lifetime := preload("res://scripts/core/launcher_rules.gd").flight_lifetime(weapon)
 if weapon.has("mortar"):
  lifetime = maxf(lifetime, preload("res://scripts/core/launcher_rules.gd").mortar_duration(weapon.mortar))
 return maxf(4.0,lifetime+2.0)

func intercepted(projectile) -> void:
 var actor=projectile.owner
 var key:=str(actor.actor_id)+":"+str(epoch(actor))+":"+str(projectile.weapon.get("owner_event",-1))
 if shot_records.has(key):
  var shot:Dictionary=shot_records[key]
  for ordinal in maxi(1,int(shot.weapon.get("penetrationCount",1))):
   shot.used[str(projectile.pellet_index)+":"+str(ordinal)]=true

func _accept_hit(actor,event:Array) -> void:
 if not event.size() in [6,7] or not event[1] is int or not event[2] is int or not event[3] is int or not event[4] is Vector2 or not event[5] is bool:return
 var key:=str(actor.actor_id)+":"+str(epoch(actor))+":"+str(event[1])
 var shot:Dictionary=shot_records.get(key,{})
 if shot.is_empty() or not event[4].is_finite():return
 var pellet:int=int(event[2]);var weapon:Dictionary=shot.weapon
 var ordinal:int=int(event[6]) if event.size()==7 else 0
 var hit_key:=str(pellet)+":"+str(ordinal)
 if pellet<0 or pellet>=maxi(1,int(weapon.get("pellets",1))) or ordinal<0 or ordinal>=maxi(1,int(weapon.get("penetrationCount",1))) or shot.used.has(hit_key):return
 weapon=preload("res://scripts/core/developer_weapon_rules.gd").attenuate(weapon,ordinal)
 var age:float=(Time.get_ticks_msec()-int(shot.started))/1000.0
 if age>_hit_window(weapon):return
 if Vector2(event[4]).distance_to(shot.origin)>float(weapon.get("tuning",{}).get("range",1500))*1.8+300.0:return
 var victim_id:int=int(event[3]);var victim=null
 if victim_id>=0:
  if victim_id>=net.world.actors.size():return
  victim=net.world.actors[victim_id]
  if victim.team==actor.team or victim.awaiting_deployment or victim.exploded:return
 var device=null
 if victim_id < -1:
  if net.world.strategic==null:return
  device=net.world.strategic.find_device(victim_id)
  if device==null or device.carrier!=null or device.position.distance_to(event[4])>device.RADIUS+2:return
  if not net.world.line_clear(shot.origin,event[4]):return
 shot.used[hit_key]=true
 var height:=1.0
 for index in range(net.world.projectiles.size()-1,-1,-1):
  var active=net.world.projectiles[index]
  if active.owner==actor and int(active.weapon.get("owner_event",-1))==int(event[1]) and int(active.pellet_index)==pellet:
   height=active.elevation
   net.world.projectiles.remove_at(index);break
 var hit:Dictionary={"owner":actor,"weapon":shot.weapon,"position":event[4],"direction":shot.direction,"shield_hit":bool(event[5]),"client_confirmed":true}
 hit.id=weapon.id
 hit.start=shot.origin
 hit.initial_elevation=shot.get("elevation",1.0)
 if actor.relief!=null:
  hit.firing_point=shot.get("firing_point",shot.origin)
  hit.firing_height=shot.get("firing_height",INF)
  hit.fired_airborne=shot.get("fired_airborne",false)
 hit.speed=float(weapon.get("tuning",{}).get("speed",1000))
 hit.age=Vector2(shot.origin).distance_to(event[4])/maxf(hit.speed,1.0)
 hit.hit_ordinal=ordinal
 hit.elevation=height
 if device!=null:
  device.strike(actor,weapon)
 elif victim==null:
  for building in net.world.city.nearby_buildings(event[4],40):
   if building.hp<=0 or (building.headquarters or building.has("parent_hq")) and building.owner==actor.team:continue
   if Vector2(event[4]).distance_to(Vector2(event[4]).clamp(building.wall.position,building.wall.end))>24:continue
   hit.direct_building=building.body
   net.world.city.damage_building(building.body,weapon,actor)
   break
 net.shot_effect_owner=actor.owner_peer
 net.world.projectile_system.impact(hit,victim,shot.origin)
 net.shot_effect_owner=0
 if shot.used.size()>=maxi(1,int(weapon.get("pellets",1)))*maxi(1,int(weapon.get("penetrationCount",1))):shot_records.erase(key)

func capture(actor) -> Dictionary:
 # The existing system lane also identifies the irreversible hull after its
 # startup has ended. A delayed first sample can still change weapon counts.
 var system:String=actor.abilities.active.get("id","")
 if system.is_empty() and actor.model.has("purge_source"):system=actor.model.purge_source.id
 return {"epoch":epoch(actor),"revision":revision(actor),"position":actor.position,"motor":net.values(actor.motor,MOTOR),"motion":net.values(actor,MOTION),"weapons":net.values(actor.arsenal,WEAPONS),"visual":net.values(actor.visual,net.VISUAL_FIELDS),"skills":net.values(actor.abilities,SKILLS),"system":system,"transformed":actor.abilities.transformed,"events":outbox.duplicate(true)}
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
 if actor.exit_remaining>0:return
 if not valid(state) or int(state.get("epoch",-1))!=epoch(actor):return
 if actor.hp<=0 or actor.entry_remaining>0:
  _accept_events(actor,state,true,true)
  return
 var fresh:=int(state.get("revision",-1))==revision(actor)
 # The finisher is a shared, timed consequence. A delayed owner must
 # neither rewind it nor prevent the host from reaching the hit frame.
 if not fresh or actor.arsenal.clash_finishing():
  _accept_events(actor,state,true,true)
  return
 # Do not let an in-flight owner update restore a damaged form.
 if bool(state.get("transformed",false))!=bool(state.skills[SKILLS.find("transformed")]):return
 if not actor.broken_parts.is_empty() and (state.get("transformed",false) or state.skills[SKILLS.find("flying")]):return
 if actor.emergency_return_remaining>=0 and state.skills[SKILLS.find("flying")]:return
 if not actor.sfs_unit.is_empty():
  if state.skills[SKILLS.find("evasion")]>0 or state.skills[SKILLS.find("flying")] or state.get("transformed",false):return
  if state.weapons[WEAPONS.find("artillery_slot")]>=0:return
  if state.motion[MOTION.find("tackle_remaining")]>0 and net.world.melee_system.tackle_grade(actor)<=0:return
 if state.has("motor"):
  for i in range(MOTOR.size()):
   if typeof(actor.motor.get(MOTOR[i]))!=typeof(state.motor[i]):return
 var incoming_system:=str(state.get("system",""))
 if incoming_system=="EXAM" and (actor.broken_parts.has("head") or actor.abilities.cooldown<0):return
 var stage:String=actor.config.get("authored_form","")
 if actor.model.has("purge_source") and incoming_system!=stage and not (stage=="armor_purge" and incoming_system=="ejection"):return
 if incoming_system in ["armor_purge","ejection"] and incoming_system!=stage:
  var purge:Dictionary=actor.abilities.ejection_spec if incoming_system=="ejection" else actor.abilities.system_spec()
  if purge.get("type")!=incoming_system or not actor.abilities.can_start(purge) or state.get("transformed",false):return
  var target_config:Dictionary=actor.config.duplicate()
  target_config.authored_form=purge.id
  var next:=Session.model(target_config)
  if next.get("purge_source",{}).get("id")!=incoming_system or not compatible(actor,state,next.weapons.size()):return
  if not actor.abilities.purge_armor(purge):return
  net.snapshot_clock=maxf(net.snapshot_clock,0.1)
 var changing_form:bool=bool(state.get("transformed",false))!=actor.abilities.transformed
 if incoming_system in ["armor_purge","ejection"]:
  var remaining=state.skills[SKILLS.find("remaining")]
  if not remaining is float:return
  if remaining<=0:incoming_system=""
 if not incoming_system.is_empty() and not actor.abilities.by_id.has(incoming_system):return
 # A custom form can change the number of slots. Validate against the destination
 # before touching the current loadout, including on return to the base kit.
 var count:=-1
 var config:Dictionary=actor.form_config(state.transformed) if changing_form else actor.config
 if changing_form:count=Session.model(config).weapons.size()
 if incoming_system!=actor.abilities.active.get("id","") and not actor.model.has("purge_source"):
  var form:Dictionary=actor.abilities.by_id.get(incoming_system,{}).get("form",{})
  if form.has("weapons"):count=form.weapons.size()
  elif actor.get_meta("authored_system_form",false):count=Session.model(config).weapons.size()
 if not compatible(actor,state,count):return
 # Rebuilding a form resets the arsenal. Apply the received ammo and timers last.
 if changing_form:actor.change_form(state.transformed)
 actor.abilities.replicate_system(incoming_system)
 var locked:bool=actor.stun_remaining>0 or not actor.clash.is_empty()
 if not locked:actor.position=state.position.clamp(Vector2(32,32),actor.motor.bounds)
 _apply_motion(actor,state.motion)
 if actor.emergency_return_remaining >= 0 and (actor.order_move.length_squared()>0.0001 or actor.order_fire or actor.order_secondary or actor.order_boost):actor.cancel_emergency_return()
 if state.has("motor"):net.assign_values(actor.motor,MOTOR,state.motor)
 # A tap and the owner's predicted finisher can arrive together. Only the
 # authority resolving the pair may start that attack or advance its serial.
 if actor.clash.is_empty():net.assign_values(actor.arsenal,WEAPONS,state.weapons)
 if actor.clash.is_empty() and actor.emergency_return_remaining<0:net.assign_values(actor.visual,net.VISUAL_FIELDS,state.visual)
 net.assign_values(actor.abilities,SKILLS,state.skills)
 if locked:
  actor.boosting=false;actor.guarding=false;actor.arsenal.clear_pending();actor.arsenal.combo=-1;actor.arsenal.special_stage={}
 if not actor.clash.is_empty():net.world.melee_system.hold(actor)
 if actor.stun_remaining>0:actor.visual.state_clip="Common_Stagger" if actor.health.knocked_down else "Common_Daze"
 elif actor.visual.state_clip in ["Common_Daze","Common_Stagger","Common_Stun"]:
  actor.visual.state_clip="";actor.visual.reset_idle()
 remote_age[actor.actor_id]=0.0
 _accept_events(actor,state,locked)
func _accept_events(actor,state:Dictionary,locked:bool,combat_only:bool=false)->void:
 for envelope in state.get("events",[]):
  if not envelope is Array or envelope.size()!=2 or not envelope[0] is int or not envelope[1] is Array:continue
  if int(envelope[0])<=int(seen_events.get(actor.actor_id,-1)):continue
  seen_events[actor.actor_id]=int(envelope[0]);var e:Array=envelope[1]
  if e.is_empty():continue
  if e[0]=="weld" and not locked and not combat_only and actor.on_foot() and actor.weapon_data().id=="Pilot_Welder":
   # Allow delayed pulses in a single packet, never a client-specified heal or target.
   var now:float=net.world.elapsed
   var due:=maxf(float(next_weld.get(actor.actor_id,now)),now-0.2)
   if due<=now+0.001:
    next_weld[actor.actor_id]=due+preload("res://scripts/components/pilot_welder.gd").PERIOD
    net.world._fire(actor,actor.position,Vector2.ZERO,actor.weapon_data())
   continue
  if e[0]=="shot" and e.size()==5 and (not locked or combat_only) and e[1] is Vector2 and e[2] is Vector2:
   if actor.cargo!=null:continue
   var weapon:=resolve_shot(actor,e[3],envelope[0])
   if weapon.is_empty():continue
   if not actor.sfs_unit.is_empty() and weapon.has("mortar"):continue
   var weapon_index:int=weapon.runtime_slot if e[3] is Array else actor.weapon_ids.find(weapon.get("id",""))
   if weapon_index<0 or actor.arsenal.damage_blocked(weapon_index) or weapon.get("id")=="Pilot_Welder":continue
   const Modules=preload("res://scripts/core/weapon_modules.gd")
   var authored:Dictionary=actor.weapon_data(weapon_index)
   if authored.get("volley",{}).get("fixedBarrels",false) and actor.arsenal.barrel_blocked(authored,int(weapon.get("fixed_barrel",-1))):continue
   if Modules.blocked(authored,actor) or weapon.has("module_child"):continue
   if Modules.kind(authored) in Modules.LAUNCHERS:
    if weapon_index not in actor.model.main_slots and weapon_index not in actor.model.secondary_slots:continue
    if Modules.kind(authored)=="sonar" and not (actor.over_water or actor.submerged):continue
    var request:=weapon
    weapon=authored.duplicate()
    if Throws.item(authored):
     weapon["runtime_ground_target"]=request.get("runtime_ground_target",actor.order_target)
     weapon["runtime_throw_origin"]=request.get("runtime_throw_origin",actor.position)
     weapon["owner_event"]=envelope[0]
    weapon.runtime_slot=weapon_index
   else:
    for key in ["delivery","warhead","statusBurn","statusStun"]:
     if authored.has(key):weapon[key]=authored[key]
     else:weapon.erase(key)
   if actor.weapon_data(weapon_index).has("irradiation"):
    weapon=preload("res://scripts/core/developer_weapon_rules.gd").charged_weapon(actor.weapon_data(weapon_index))
    weapon.runtime_slot=weapon_index
   elif weapon.has("irradiation"):continue
   if int(e[4])>=0 and int(e[4])<net.world.actors.size():weapon.guidance_target=net.world.actors[int(e[4])]
   if int(e[4]) < -1 and net.world.strategic!=null:weapon.guidance_target=net.world.strategic.find_device(int(e[4]))
   if weapon.has("melee_stage"):
    var key=str(epoch(actor))+":"+str(weapon.get("attack_id",actor.arsenal.serial))
    var cache:Dictionary=melee_hits.get(actor.actor_id,{})
    if cache.get("key","")!=key:cache={"key":key,"hits":{}}
    melee_hits[actor.actor_id]=cache;weapon.hit_ids=cache.hits
   actor.invulnerable=0
   # Only client-resolved shots need a record to match later hit reports.
   if not weapon.has("mortar") and not weapon.has("irradiation") and Modules.kind(weapon) not in Modules.LAUNCHERS:
    var shot_key:=str(actor.actor_id)+":"+str(epoch(actor))+":"+str(envelope[0])
    shot_records[shot_key]={"weapon":weapon.duplicate(true),"origin":e[1],"direction":e[2],"elevation":actor.elevation,"started":Time.get_ticks_msec(),"used":{}}
    if actor.relief!=null:
     shot_records[shot_key].firing_point=actor.position
     shot_records[shot_key].firing_height=actor.relief.combat_height(actor)
     shot_records[shot_key].fired_airborne=actor.UnitEnvironment.airborne(actor)
    if shot_records.size()>1024:
     for old_key in shot_records.keys():
      var old:Dictionary=shot_records[old_key]
      if Time.get_ticks_msec()-int(old.started)>maxf(5000.0,1000.0*_hit_window(old.weapon)):shot_records.erase(old_key)
   net.world._fire(actor,e[1],e[2],weapon)
  elif e[0] in ["melee_hit","melee_pair","tackle_start","tackle_wall","clash_press","clash_finish"]:
   net.melee.accept(actor,e);net.snapshot_clock=maxf(net.snapshot_clock,0.1)
  elif e[0]=="hit":_accept_hit(actor,e)
  elif not combat_only and e[0]=="fx" and e.size()==3 and e[1] in FEEDBACK and e[2] is Dictionary:
   if e[1]=="systemStart" and not actor.model.has("purge_source"):actor.hp=minf(actor.attributes.hp,actor.hp+actor.attributes.hp*float(actor.abilities.active.get("heal",0)))
   if e[1]=="evasion":
    actor.dp=0;actor.stun_remaining=0;actor.health.knocked_down=false;actor.health.dp_delay=0;actor.visual.state_clip=""
    # The owner sample already includes the elapsed roll. Do not restart it on feedback.
   net.world._feedback(actor,e[1],e[2])
func step_remote(actor,delta:float):
 var age:float=remote_age.get(actor.actor_id,0.0);remote_age[actor.actor_id]=age+delta
 if actor.arsenal.clash_finishing():
  actor.tick(delta)
  # Invalidate the previous attack before the next inbound owner sample.
  if not actor.arsenal.clash_finishing():refresh_consequences(actor)
  return
 actor.state_kernel.advance_replica(delta)
 actor.health.step(delta)
 if actor.hp<=0:return
 actor.abilities.evasion=maxf(0.0,actor.abilities.evasion-delta)
 actor.abilities.update_system(delta,false)
 if actor.stun_remaining>0:
  if actor.knockback.length_squared()>1:
   actor.velocity=actor.knockback;actor.knockback=actor.knockback.move_toward(Vector2.ZERO,525*delta)
  actor.motor.brake(delta)
 elif age<0.15 and actor.clash.is_empty():
  var start:Vector2=actor.position
  actor.move_and_slide();actor.position=actor.position.clamp(Vector2(32,32),actor.motor.bounds)
  if actor.relief!=null:actor.relief.after_move(actor,start)
 actor.visual.position=Vector2(0,-actor.elevation)
 if actor.relief == null: actor.visual.scale=Vector2.ONE*actor.visual.scale_at_height(actor.elevation)
 actor.visual.shield_visible=actor.shield_hp>0
 actor.visual.rotation=actor.body_facing()+actor.abilities.evasion_rotation()
 actor.visual.advance_animation(delta,true)
# Build/repair contacts and supply ticks are evaluated by the authority.
# Owner prediction can replace normal ammo but never these resources.
func _apply_motion(actor,motion:Array):
 var slot:int=actor.arsenal.resource_slot
 var remaining:int=actor.ammo[slot] if slot>=0 else 0
 net.assign_values(actor,MOTION,motion)
 if slot>=0:
  actor.ammo=actor.ammo.duplicate()
  actor.ammo[slot]=remaining

func compatible(actor,state:Dictionary,next_count:int=-1) -> bool:
 for pair in [[actor,MOTION,"motion"],[actor.arsenal,WEAPONS,"weapons"],[actor.visual,net.VISUAL_FIELDS,"visual"],[actor.abilities,SKILLS,"skills"]]:
  for i in range(pair[1].size()):
   var expected=pair[0].get(pair[1][i]);var incoming=state[pair[2]][i]
   if typeof(expected)!=typeof(incoming):return false
   if expected is Array:
    var count:int=next_count if next_count>=0 and (pair[2]=="weapons" or pair[1][i]=="ammo") else expected.size()
    if count!=incoming.size():return false
 var slot:int=state.motion[MOTION.find("slot")]
 var secondary:int=state.motion[MOTION.find("secondary_slot")]
 var size:int=next_count if next_count>=0 else actor.weapon_ids.size()
 return slot>=0 and slot<size and secondary>=-1 and secondary<size
func save_local(actor) -> Dictionary:
 return {"position":actor.position,"motor":net.values(actor.motor,MOTOR),"motion":net.values(actor,MOTION),"weapons":net.values(actor.arsenal,WEAPONS),"visual":net.values(actor.visual,net.VISUAL_FIELDS),"skills":net.values(actor.abilities,SKILLS),"system":actor.abilities.active,"jobs":actor.arsenal.jobs.duplicate(),"targets":actor.arsenal.lock_targets.duplicate()}
func restore_local(actor,saved:Dictionary):
 actor.position=saved.position
 net.assign_values(actor.motor,MOTOR,saved.motor)
 _apply_motion(actor,saved.motion);net.assign_values(actor.arsenal,WEAPONS,saved.weapons)
 net.assign_values(actor.visual,net.VISUAL_FIELDS,saved.visual);net.assign_values(actor.abilities,SKILLS,saved.skills)
 actor.arsenal.jobs=saved.jobs;actor.arsenal.lock_targets=saved.targets
 actor.abilities.active=saved.system
 actor.visual.shield_visible=actor.shield_hp>0
