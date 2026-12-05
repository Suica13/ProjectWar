extends Node
const Codec=preload("res://scripts/network/battle_codec.gd")
const ACTOR_FIELDS=["heat","overheated","velocity","facing","hp","energy","shield_hp","dp","boost_heat","boost_exhausted","slot","secondary_slot","ammo","cooldown","reload_remaining","reload_slot","respawn_remaining","death_age","exploded","entry_remaining","elevation","submerged","over_water","in_space","boosting","guarding","stun_remaining","burn_remaining","broken_parts","turret_angles","invulnerable","clash","order_target","order_aim","order_zoom","order_scoped"]
const ARSENAL_FIELDS=["weapon_ready","jobs","lock_targets","reserves","reloads","heats","locked","lock_progress","switch_remaining","charge","charge_slot","secondary_charge","secondary_charge_slot","combo","combo_slot","combo_age","serial","special_stage","counter_stance","channel_remaining"]
const VISUAL_FIELDS=["clock","attack_clip","attack_time","attack_rate","state_clip","dead","moving","boosting","guarding","weapon_slot","shield_visible"]
const ABILITY_FIELDS=["age","remaining","cooldown","charge","charging_id","detonation_remaining","flying","transformed","evasion"]
var world
var owners=preload("res://scripts/network/owner_replication.gd").new(self)
var authority:=false
var phase:="loading"
var countdown:=10.0
var intro_age:=0.0
var entry_landed:=false
var snapshot_clock:=0.0
var input_clock:=0.0
var sequence:=0
var received_sequence:=-1
var pending:Dictionary={}
var events:Array=[]
var input_sequences:Dictionary={}
var input_times:Dictionary={}
var selections:Dictionary={}
var slot_ready:Dictionary={}
var active_slots:Dictionary={}
var targets:Dictionary={}
var target_age:=0.0
var result_sent:=false
var remote_ai_updates:=0
var snapshot_bytes:=0
static func configure_session():
 var battle:Dictionary=LobbyClient.battle
 Session.room=battle.room.duplicate(true)
 Session.room.online=true
 Session.room.capacity=int(battle.capacity)/2
 Session.room.team_size=battle.members.filter(func(m):return int(m.team)==0).size()
 Session.room.enemies=battle.members.filter(func(m):return int(m.team)==1).size()
 Session.room.player_team=0;Session.room.is_host=false;Session.room.ready=false
 for m in battle.members:
  if int(m.id)==LobbyClient.peer_id:
   Session.room.player_team=int(m.team);Session.formation=m.formation.duplicate(true);Session.pilot_name=m.name
 Session.select_map(Session.room.get("map","NEWCITY_01"))
func _ready():
 authority=int(LobbyClient.battle.authority)==LobbyClient.peer_id
 world.is_authority=authority;world.suspended=true
 LobbyClient.battle_packet.connect(receive)
 LobbyClient.changed.connect(_connection_changed)
 for actor in world.actors:
  if actor.owner_peer>0:
   slot_ready[actor.owner_peer]=[0.0,0.0,0.0,0.0]
   var member=member_for(actor.owner_peer)
   active_slots[actor.owner_peer]=member.formation.find_custom(func(slot):return slot.enabled)
   selections[actor.owner_peer]={"slot":active_slots[actor.owner_peer],"base":0}
  if authority:actor.destroyed.connect(record_death)
 world.combat_event.connect(owners.record)
 if authority:
  world.combat_event.connect(record_event)
  world.visual_effect.connect(func(id,point,angle):
   if events.size()<256:events.append(["effect",id,point,angle]))
  world.match_finished.connect(func(result):
   events.append(["result",result]);phase="finished")
 LobbyClient.battle_send("battle_loaded")
func member_for(peer:int) -> Dictionary:
 for m in LobbyClient.battle.members:
  if int(m.id)==peer:return m
 return {}
func actor_for(peer:int):
 for actor in world.actors:
  if actor.owner_peer==peer:return actor
 return null
func command(value:Dictionary):
 # The host remains responsive at the physics rate; remote commands are sampled.
 if authority and phase=="playing" and world.player.owner_peer==LobbyClient.peer_id:
  world.transport.submit_command(world.player.actor_id,value)
  input_times[world.player.owner_peer]=Time.get_ticks_msec()
  return
 if not authority and phase=="playing" and owners.initialized and not world.suspended:
  world.transport.submit_command(world.player.actor_id,value)
 # Preserve short fire/secondary pulses as well as one-shot controls between samples.
 if pending.get("reload",false):value["reload_secondary"]=pending.get("reload_secondary",false)
 for key in ["fire","secondary","reload","cycle_secondary","evade"]:
  if pending.get(key,false):value[key]=true
 pending.merge(value,true)
func deploy(slot:int,base:int,spawn_id:String=""):
 LobbyClient.battle_send("battle_deploy",{"slot":slot,"base":base,"spawn_id":spawn_id})
func receive(packet:Dictionary):
 var kind=packet.type
 if kind=="battle_go" and authority:
  if phase=="loading":phase="countdown"
  return
 var data=Codec.unpack(packet.get("data",""))
 if data.is_empty():return
 if kind=="battle_snapshot" and not authority:apply_snapshot(data)
 elif authority and kind=="battle_input":
  var peer=int(packet.get("peer",0));var actor=actor_for(peer)
  if actor==null or phase!="playing" or not data.get("command") is Dictionary or not data.get("seq") is int:return
  var seq=int(data.get("seq",0))
  if seq<=int(input_sequences.get(peer,-1)):return
  input_sequences[peer]=seq;input_times[peer]=Time.get_ticks_msec()
  if data.get("owner") is Dictionary:
   owners.accept(actor,data.owner)
  else:world.transport.submit_command(actor.actor_id,data.command)
 elif authority and kind=="battle_deploy":
  var peer=int(packet.get("peer",0));var actor=actor_for(peer)
  if actor==null or not (data.get("slot") is int) or not (data.get("base") is int):return
  var slot=int(data.slot);var member=member_for(peer)
  if slot<0 or slot>=4 or not member.formation[slot].enabled:return
  if phase in ["loading","countdown"]:selections[peer]=data;return
  if actor.hp>0 or actor.respawn_remaining>0 or float(slot_ready[peer][slot])>world.elapsed:return
  var transition:Dictionary=actor.model.presentation.get("deathTransition",{})
  var delay=float(actor.model.presentation.get("deathDelay",2))+float(transition.get("duration",0))/1.25+float(transition.get("hold",0))+float(transition.get("fade",0))+5.0
  if actor.death_age<delay:return
  spawn(actor,data)
func spawn(actor,selection:Dictionary):
 var member=member_for(actor.owner_peer);var slot=int(selection.slot)
 var choices:Array=world.deployment_choices(actor.team)
 if choices.is_empty():return
 var index=clampi(int(selection.base),0,choices.size()-1)
 if not str(selection.get("spawn_id", "")).is_empty():
  index=choices.find_custom(func(point):return str(point.id)==str(selection.spawn_id))
  if index<0:return
 owners.spawned(actor)
 actor.configure(member.formation[slot]);active_slots[actor.owner_peer]=slot
 actor.position=world.deployment_position(actor.team,actor.spawn_index,choices[index])
 world.city.allow_roof_exit(actor);actor.path=PackedVector2Array();actor.order_move=Vector2.ZERO;actor.order_fire=false
 actor.entry_remaining=actor.Entry.DROP+actor.Entry.SETTLE;actor.reset_physics_interpolation()
func record_death(actor,attacker):
 owners.consequences(actor,"death")
 if actor.owner_peer>0:slot_ready[actor.owner_peer][int(active_slots[actor.owner_peer])]=world.elapsed+Session.loadout_cost(actor.config)/5.0
 events.append(["death",actor.actor_id,attacker.actor_id if is_instance_valid(attacker) else -1,actor.defeat_weapon.duplicate()])
func record_event(actor,event:String,details:Dictionary):
 owners.consequences(actor,event)
 if events.size()>=256 or event in ["footstep","boost"]:return
 if not is_instance_valid(actor):return
 var detail=details.duplicate();detail.erase("weapon")
 events.append(["event",actor.actor_id,event,Codec.clean(detail)])
func _physics_process(delta:float):
 if LobbyClient.state=="reconnecting":return
 if LobbyClient.battle.is_empty():return
 input_clock+=delta
 if input_clock>=0.05:
  input_clock=0
  if not pending.is_empty():
   sequence+=1
   if authority:
    var actor=world.player
    if actor.owner_peer==LobbyClient.peer_id and phase=="playing":
     world.transport.submit_command(actor.actor_id,pending);input_times[actor.owner_peer]=Time.get_ticks_msec()
   else:
    var packet={"seq":sequence,"command":pending}
    if owners.initialized and phase=="playing":packet.owner=owners.capture(world.player)
    LobbyClient.battle_send("battle_input",packet);owners.outbox.clear()
   pending={}
 if not authority:return
 if phase=="countdown":
  countdown=maxf(0,countdown-delta)
  if countdown<=0:
   for actor in world.actors:
    if actor.owner_peer>0:spawn(actor,selections[actor.owner_peer])
    else:actor.entry_remaining=actor.Entry.DROP+actor.Entry.SETTLE
   for actor in world.actors:actor.invulnerable=0
   phase="deployment";intro_age=0;entry_landed=false;world.suspended=true
 elif phase=="deployment":
  intro_age+=delta
  world.propulsion_fx.step(delta);world.environment_fx.step(delta)
  for actor in world.actors:
   actor.entry_remaining=maxf(0,actor.Entry.DROP-intro_age)
   actor.Entry.present(actor,intro_age,90,delta)
  if not entry_landed and intro_age>=world.player.Entry.DROP:
   entry_landed=true
   for actor in world.actors:actor.feedback.emit(actor,"landing",{"height":89.0})
  if intro_age>=world.player.Entry.INTRO:
   for actor in world.actors:actor.Entry.reset(actor);actor.entry_remaining=0;actor.invulnerable=0
   phase="playing";world.suspended=false
 for actor in world.actors:
  if actor.owner_peer>0 and Time.get_ticks_msec()-int(input_times.get(actor.owner_peer,0))>350:
   world._apply_command(actor,{})
 snapshot_clock+=delta
 if snapshot_clock>=0.1:
  snapshot_clock=0
  var snapshot=make_snapshot()
  LobbyClient.battle_send("battle_snapshot",snapshot)
  snapshot_bytes=LobbyClient.snapshot_bytes
  events.clear()
  if phase=="finished" and not result_sent:result_sent=true;LobbyClient.battle_send("battle_end")
func values(node,keys:Array) -> Array:
 var result:Array=[]
 for key in keys:
  var value=node.get(key)
  if key=="lock_targets":value=value.map(func(target):return target.actor_id if is_instance_valid(target) else -1)
  elif key=="jobs":value=value.map(func(job):return {"payload":{"locksActions":job.get("payload",{}).get("locksActions",false)}})
  if key=="clash" and not value.is_empty():
   value=value.duplicate(true)
   value.record.a=value.record.a.actor_id;value.record.b=value.record.b.actor_id
  result.append(Codec.clean(value))
 return result
func assign_values(node,keys:Array,data:Array):
 if data.size()!=keys.size():return
 for i in range(keys.size()):node.set(keys[i],data[i])
func make_snapshot() -> Dictionary:
 var actors:Array=[]
 var owner_actions:Dictionary={}
 for a in world.actors:
  owners.refresh_consequences(a)
  if a.owner_peer>0:owner_actions[a.actor_id]={"payload":Codec.clean(a.arsenal.melee_payload),"target":a.arsenal.channel_target}
  actors.append([a.actor_id,a.position,a.config,values(a,ACTOR_FIELDS),values(a.arsenal,ARSENAL_FIELDS),values(a.visual,VISUAL_FIELDS),values(a.abilities,ABILITY_FIELDS),a.abilities.active.get("id",""),a.health.knocked_down,a.motor.boost_age])
 var artillery:Dictionary={}
 for a in world.actors:
  if a.arsenal.artillery_slot>=0:artillery[a.actor_id]=[a.arsenal.artillery_slot,a.arsenal.artillery_age]
 var shots:Array=[]
 var render_weapons:Dictionary={}
 for p in world.projectiles:
  var render_key=hash([p.id,p.weapon.projectile,p.weapon.get("mortar",{})])
  if not render_weapons.has(render_key):
   var render_weapon={}
   for field in ["id","projectile","mortar","parameters","airBomb","tuning"]:
    if p.weapon.has(field):render_weapon[field]=p.weapon[field]
   render_weapons[render_key]=render_weapon
  shots.append([p.owner.actor_id,p.id,p.position,p.direction,p.speed,p.age,p.life,p.elevation,p.get("ground",false),p.get("destination",Vector2.ZERO),p.get("flight",1.0),render_key])
 var flames:Array=[]
 for flame in world.projectile_system.flames:flames.append([flame.owner.actor_id,flame.weapon.id,flame.age,flame.position,flame.direction])
 var tethers:Array=[]
 for tether in world.projectile_system.tethers:tethers.append([tether.owner.actor_id,tether.weapon.id,tether.age,tether.angle])
 var dead_buildings:Array=[]
 for key in world.city.buildings:
  if world.city.buildings[key].hp<=0:dead_buildings.append(key)
 return {"owner_event_ack":owners.seen_events,"owner_actions":owner_actions,"owner_epochs":owners.epochs,"owner_revisions":owners.revisions,"artillery":artillery,"selections":selections,"intro_age":intro_age,"supplying":world.actors.filter(func(a):return a.supplying).map(func(a):return a.actor_id),"render_weapons":render_weapons,"flames":flames,"ai_updates":world.ai_updates,"tethers":tethers,"seq":Engine.get_physics_frames(),"phase":phase,"countdown":countdown,"time":world.elapsed,"remaining":world.remaining,"score":world.score,"gauge":world.gauge,"points":world.control_points,"actors":actors,"shots":shots,"events":events,"buildings":dead_buildings,"ready":slot_ready,"active":active_slots,"result":Session.last_result if world.ended else {}}
func apply_snapshot(data:Dictionary):
 if not data.get("actors") is Array or data.actors.size()!=world.actors.size() or not data.get("seq") is int:return
 if int(data.seq)<=received_sequence:return
 for row in data.actors:
  if not row is Array or row.size()!=10 or not row[1] is Vector2 or not row[2] is Dictionary or not row[3] is Array or row[3].size()!=ACTOR_FIELDS.size():return
 received_sequence=int(data.seq);target_age=0;remote_ai_updates=int(data.get("ai_updates",0))
 phase=str(data.get("phase","loading"));countdown=float(data.get("countdown",10))
 intro_age=float(data.get("intro_age",0))
 selections=data.get("selections",{})
 world.suspended=phase in ["loading","countdown","deployment"]
 world.elapsed=float(data.time);world.remaining=float(data.remaining);world.score.assign(data.score);world.gauge.assign(data.gauge)
 world.control_points.assign(data.points);slot_ready=data.ready;active_slots=data.active
 world.city.coverage.queue_redraw()
 for row in data.actors:
  var id=int(row[0])
  if id<0 or id>=world.actors.size():continue
  var a=world.actors[id]
  a.supplying=id in data.get("supplying",[])
  var owned:bool=owners.local(a)
  var incoming_epoch:int=int(data.get("owner_epochs",{}).get(id,0))
  var incoming_revision:int=int(data.get("owner_revisions",{}).get(id,0))
  var preserve:bool=owned and owners.initialized and phase=="playing" and incoming_epoch==owners.epoch(a) and incoming_revision==owners.revision(a) and a.hp>0
  var saved:Dictionary=owners.save_local(a) if preserve else {}
  owners.epochs[id]=incoming_epoch;owners.revisions[id]=incoming_revision
  var was_dead:bool=a.hp<=0
  if a.config!=row[2] and not preserve:a.configure(row[2])
  assign_values(a,ACTOR_FIELDS,row[3]);assign_values(a.arsenal,ARSENAL_FIELDS,row[4]);assign_values(a.visual,VISUAL_FIELDS,row[5]);assign_values(a.abilities,ABILITY_FIELDS,row[6])
  a.arsenal.artillery_slot=-1;a.arsenal.artillery_age=0
  var mortar=data.get("artillery",{}).get(id,[])
  if mortar is Array and mortar.size()==2 and (mortar[0] is int) and (mortar[1] is float or mortar[1] is int):
   if mortar[0]>=0 and mortar[0]<a.model.weapons.size() and a.weapon_data(mortar[0]).has("mortar") and is_finite(float(mortar[1])):
    a.arsenal.artillery_slot=mortar[0];a.arsenal.artillery_age=maxf(0,float(mortar[1]))
  a.arsenal.lock_targets=a.arsenal.lock_targets.map(func(id):return world.actors[int(id)] if int(id)>=0 and int(id)<world.actors.size() else null)
  if not a.clash.is_empty():
   var record:Dictionary=a.clash.record
   if int(record.a)<0 or int(record.a)>=world.actors.size() or int(record.b)<0 or int(record.b)>=world.actors.size():a.clash={}
   else:record.a=world.actors[int(record.a)];record.b=world.actors[int(record.b)]
  a.abilities.active=a.abilities.by_id.get(str(row[7]),{});a.health.knocked_down=row[8];a.motor.boost_age=row[9]
  if not targets.has(id) or was_dead and a.hp>0 or a.position.distance_squared_to(row[1])>160000:
   a.position=row[1];a.reset_physics_interpolation()
  targets[id]={"from":a.position,"to":row[1]}
  if preserve and a.hp>0:
   owners.restore_local(a,saved)
  elif owned:
   a.position=row[1];a.reset_physics_interpolation();owners.outbox.clear()
   a.arsenal.jobs.clear();a.arsenal.primary_held=false
   var action:Dictionary=data.get("owner_actions",{}).get(id,{})
   a.arsenal.melee_payload=action.get("payload",{})
   a.arsenal.channel_target=action.get("target",a.position)
  if owned:owners.initialized=true
  a.visual.visible=not a.exploded;a.collision_layer=0 if a.exploded else 2;a.collision_mask=0
  if owned and a.hp>0:
   a.collision_layer=2;a.collision_mask=1 if a.in_space else 3
  a.visual.shield_visible=a.shield_hp>0
  a.queue_redraw()
 var predicted:Array=world.projectiles.filter(func(p):return owners.local(p.owner) and int(p.weapon.get("owner_event",-1))>int(data.get("owner_event_ack",{}).get(p.owner.actor_id,-1)))
 world.projectiles.clear()
 for row in data.get("shots",[]):
  if row.size()!=12 or int(row[0])<0 or int(row[0])>=world.actors.size():continue
  var owner=world.actors[int(row[0])];var weapon:Dictionary=data.get("render_weapons",{}).get(row[11],{})
  if weapon.is_empty() or not weapon.has("projectile"):continue
  world.projectiles.append({"owner":owner,"id":row[1],"weapon":weapon,"position":row[2],"direction":row[3],"speed":row[4],"age":row[5],"life":row[6],"elevation":row[7],"ground":row[8],"destination":row[9],"flight":row[10],"in_space":Session.city.get("environment", "")=="space"})
 world.projectiles.append_array(predicted)
 world.projectile_system.flames.clear()
 for row in data.get("flames",[]):
  if row.size()!=5 or int(row[0])<0 or int(row[0])>=world.actors.size():continue
  var owner=world.actors[int(row[0])]
  for weapon in owner.model.weapons:
   if weapon.id==row[1] and weapon.has("flame"):world.projectile_system.flames.append({"owner":owner,"weapon":weapon,"age":row[2],"position":row[3],"direction":row[4]});break
 world.projectile_system.tethers.clear()
 for row in data.get("tethers",[]):
  if row.size()!=4 or int(row[0])<0 or int(row[0])>=world.actors.size():continue
  var owner=world.actors[int(row[0])]
  for weapon in owner.model.weapons:
   if weapon.id==row[1]:world.projectile_system.tethers.append({"owner":owner,"weapon":weapon,"age":row[2],"angle":row[3]});break
 for key in data.get("buildings",[]):
  if world.city.buildings.has(key) and world.city.buildings[key].hp>0:world.city.damage_building(world.city.buildings[key].body,{"damageComponents":{"shell":1e15}})
 for event in data.get("events",[]):
  if event[0]=="effect":world.asset_effect(event[1],event[2],event[3])
  elif event[0]=="supply":
   var recipient=world.actors[int(event[1])]
   if owners.local(recipient):
    for i in range(mini(recipient.arsenal.reserves.size(),event[2].size())):
     recipient.arsenal.reserves[i]=mini(recipient.arsenal.reserve_capacity(i),recipient.arsenal.reserves[i]+int(event[2][i]))
  elif event[0]=="death":
   var attacker=world.actors[int(event[2])] if int(event[2])>=0 and int(event[2])<world.actors.size() else null
   world.actors[int(event[1])].defeat_weapon = event[3].duplicate() if event.size()>3 and event[3] is Dictionary else {}
   world.actors[int(event[1])].destroyed.emit(world.actors[int(event[1])],attacker)
  elif event[0]=="event":
   var source=world.actors[int(event[1])]
   if not (owners.local(source) and (event[2] in owners.FEEDBACK or event[2]=="networkShot")):
    owners.receiving=true;world._feedback(source,event[2],event[3]);owners.receiving=false
 if not data.get("result",{}).is_empty() and not world.ended:
  world.ended=true;Session.last_result=data.result;world.match_finished.emit(data.result)
 world.score_changed.emit()
func present(delta:float):
 if LobbyClient.state=="reconnecting":return
 target_age+=delta
 if phase=="deployment":intro_age=minf(world.player.Entry.INTRO,intro_age+delta)
 var blend=clampf(target_age/0.1,0,1)
 world.render_rect=Rect2(world.camera.position-world.get_viewport_rect().size/world.camera.zoom/2,world.get_viewport_rect().size/world.camera.zoom)
 for a in world.actors:
  var locally_driven:bool=owners.local(a) and owners.initialized and phase=="playing" and a.hp>0
  if not locally_driven and targets.has(a.actor_id):
   a.position=targets[a.actor_id].from.lerp(targets[a.actor_id].to,blend)
   if target_age>0.1 and a.hp>0 and a.stun_remaining<=0 and a.entry_remaining<=0:a.position+=a.velocity*minf(target_age-0.1,0.15)
  a.presentation_active=world.render_rect.grow(150).has_point(a.position);a.visible=a.presentation_active
  a.visual.rotation=a.facing+a.abilities.evasion_rotation(target_age)
  a.visual.weapon_slot=a.slot;a.visual.dead=a.hp<=0;a.visual.boosting=a.boosting;a.visual.guarding=a.guarding;a.visual.moving=a.velocity.length_squared()>4
  if a.arsenal.artillery_slot >= 0:a.arsenal.artillery_age += delta
  if not locally_driven:a.visual.advance_animation(delta)
  a.visual.position=Vector2(0,-a.elevation)
  a.visual.scale=Vector2.ONE*2.6*clampf(1+(a.elevation-1)*0.008,0.85,1.65)
  if a.entry_remaining>0:a.Entry.present(a,a.Entry.DROP+a.Entry.SETTLE-a.entry_remaining,90 if phase=="deployment" else 60,0)
  a.silhouette=a.UnitEnvironment.silhouette(a,world.player);a.visual.modulate=Color(0.08,0.12,0.16,0.42) if a.silhouette else Color.WHITE
  if a.role_badge!=null:a.role_badge.visible=a.hp>0 and not a.silhouette
 world.camera.position=world.camera_target.position if is_instance_valid(world.camera_target) and world.camera_target.hp>0 else world.player.position
 world.spatial.rebuild(world.actors)
 for p in world.projectiles:
  if target_age<=0.15 or owners.local(p.owner):
   var previous:Vector2=world.projectile_system.visual_position(p)
   var drift := 0.25 if p.get("in_space",false) and p.weapon.get("parameters",{}).get("kind","")=="grenade" else 1.0
   p.position+=p.direction*p.speed*delta*drift;p.age+=delta;p.life=maxf(0,p.life-delta)
   var spec:Dictionary=p.weapon.projectile
   if p.ground and p.weapon.get("parameters",{}).get("kind","")=="grenade":
    if Session.settings.particles and world.projectile_system.trails.size()<1600 and world.presentation_contains(p.position):
     world.projectile_system.trails.append({"from":previous,"to":world.projectile_system.visual_position(p),"data":{"lifetime":0.35,"alpha":0.5},"life":0.35})
   if Session.settings.particles and spec.has("trail") and world.projectile_system.trails.size()<1600 and world.presentation_contains(p.position):
    world.projectile_system.trails.append({"from":previous,"to":p.position,"data":spec.trail,"life":float(spec.trail.get("lifetime",0.1))})
 for i in range(world.projectile_system.trails.size()-1,-1,-1):
  world.projectile_system.trails[i].life-=delta
  if world.projectile_system.trails[i].life<=0:world.projectile_system.trails.remove_at(i)
 for flame in world.projectile_system.flames:
  flame.age+=delta;flame.position=flame.owner.visual.muzzle_position(flame.owner.slot,0)
 for tether in world.projectile_system.tethers:tether.age+=delta
 world.projectile_system.queue_redraw()
 world.blade_trails.step(delta);world.propulsion_fx.step(delta);world.environment_fx.step(delta)
 for i in range(world.effects.size()-1,-1,-1):
  world.effects[i].life-=delta
  if world.effects[i].life<=0:world.effects.remove_at(i)

func _connection_changed() -> void:
 if LobbyClient.state=="reconnecting":
  world.suspended=true;pending.clear();owners.initialized=false;owners.outbox.clear()
  for actor in world.actors:
   if actor.owner_peer>0:world._apply_command(actor,{})
 elif LobbyClient.state=="connected" and authority:
  world.suspended=phase!="playing"
