extends Node
const Codec=preload("res://scripts/network/battle_codec.gd")
const Schema=preload("res://scripts/network/snapshot_schema.gd")
const ACTOR_FIELDS=Schema.ACTOR_FIELDS
const ARSENAL_FIELDS=Schema.ARSENAL_FIELDS
const VISUAL_FIELDS=Schema.VISUAL_FIELDS
const ABILITY_FIELDS=Schema.ABILITY_FIELDS
var world
var owners=preload("res://scripts/network/owner_replication.gd").new(self)
var authority:=false
var phase:="loading"
var countdown:=10.0
var intro_age:=0.0
var entry_landed:=false
var snapshot_clock:=0.0
var snapshot_encoder=preload("res://scripts/network/snapshot_encoder.gd").new()
var snapshot_receiver=preload("res://scripts/network/snapshot_delta.gd").new()
var snapshot_count:=0
var snapshot_serial:=0
var interest_ids:Dictionary={}
var spatial_clock:=0.0
var input_clock:=0.0
const OwnerDelta=preload("res://scripts/network/owner_delta.gd")
var owner_encoder=OwnerDelta.new()
var owner_decoders:Dictionary={}
var sequence:=0
var received_sequence:=-1
var pending:Dictionary={}
var events:Array=[]
var shot_effect_owner := 0
var client_hit_ray := PhysicsRayQueryParameters2D.new()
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
var released_peers:Dictionary={}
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
   var initial_spawns:Array=world.deployment_choices(actor.team)
   var initial_spawn_id:String=str(initial_spawns[0].id) if not initial_spawns.is_empty() else ""
   selections[actor.owner_peer]={"slot":active_slots[actor.owner_peer],"base":0,"spawn_id":initial_spawn_id}
 world.combat_event.connect(owners.record)
 if authority:_enable_authority()
 LobbyClient.battle_send("battle_loaded")
func _enable_authority()->void:
 for actor in world.actors:
  if not actor.destroyed.is_connected(record_death):actor.destroyed.connect(record_death)
 if not world.combat_event.is_connected(record_event):world.combat_event.connect(record_event)
 if not world.match_finished.is_connected(_authority_match_finished):world.match_finished.connect(_authority_match_finished)
 if not world.visual_effect.is_connected(_authority_visual_effect):world.visual_effect.connect(_authority_visual_effect)
func _authority_visual_effect(id,point,angle)->void:
 if events.size()<256:events.append(["effect",id,point,angle,shot_effect_owner])
func _authority_match_finished(result:Dictionary)->void:
 events.append(["result",result]);phase="finished"
func release_peer(peer:int)->void:
 var actor=actor_for(peer)
 if actor==null:return
 released_peers[peer]=actor.actor_id;actor.owner_peer=0;actor.is_player=false
 world.ai_formations[actor.actor_id]={"slots":world.ai.make_formation(actor.team,actor.spawn_index),"ready":[world.elapsed,world.elapsed,world.elapsed,world.elapsed],"active":0}
 input_times.erase(peer)
func restore_peer(peer:int)->void:
 if not released_peers.has(peer):return
 var actor=world.actors[int(released_peers[peer])]
 actor.owner_peer=peer;actor.is_player=actor==world.player
 world.ai_formations.erase(actor.actor_id);released_peers.erase(peer)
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
 var latched_return:bool=pending.get("emergency_return",false)
 var latched_destination:String=str(pending.get("return_destination",""))
 if value.get("emergency_return",false) or value.has("return_destination"):
  for key in ["fire","secondary","tackle","boost"]:pending.erase(key)
  pending.move=Vector2.ZERO
 if pending.get("reload",false):value["reload_secondary"]=pending.get("reload_secondary",false)
 for key in ["fire","secondary","reload","cycle_secondary","evade","tackle"]:
  if pending.get(key,false):value[key]=true
 pending.merge(value,true)
 if latched_return:pending.emergency_return=true
 if not latched_destination.is_empty() and not value.has("return_destination"):pending.return_destination=latched_destination
func deploy(slot:int,base:int,spawn_id:String=""):
 LobbyClient.battle_send("battle_deploy",{"slot":slot,"base":base,"spawn_id":spawn_id})
func receive(packet:Dictionary):
 var kind=packet.type
 if kind=="battle_authority":
  owner_encoder.reset()
  authority=int(packet.authority)==LobbyClient.peer_id
  world.is_authority=authority
  if authority:_enable_authority()
  return
 if kind=="battle_takeover":
  if not str(packet.snapshot).is_empty():
   received_sequence=-1
   apply_snapshot(Codec.unpack(packet.snapshot))
  authority=true;world.is_authority=true;world.suspended=phase!="playing"
  _restore_simulation(Codec.unpack(packet.snapshot))
  _enable_authority()
  for peer in packet.get("departed",[]):release_peer(int(peer))
  return
 if kind=="battle_peer_left":release_peer(int(packet.peer));return
 if kind=="battle_peer_returned":restore_peer(int(packet.peer));return
 if kind=="battle_go" and authority:
  if phase=="loading":phase="countdown"
  return
 var data=Codec.unpack(packet.get("data",""))
 if data.is_empty():return
 if kind=="battle_snapshot" and not authority:
  snapshot_bytes=str(packet.get("data","")).length()
  var decoded:Dictionary=snapshot_receiver.decode(data)
  if not decoded.is_empty():apply_snapshot(decoded)
 elif authority and kind=="battle_input":
  var peer=int(packet.get("peer",0));var actor=actor_for(peer)
  if actor==null or phase!="playing" or not data.get("command") is Dictionary or not data.get("seq") is int:return
  var seq=int(data.get("seq",0))
  if seq<=int(input_sequences.get(peer,-1)):return
  input_sequences[peer]=seq;input_times[peer]=Time.get_ticks_msec()
  var return_transition:bool=data.command.get("emergency_return",false) or data.command.has("return_destination")
  if return_transition:world.transport.submit_command(actor.actor_id,data.command)
  if data.get("owner_delta") is Dictionary:
   if not owner_decoders.has(peer):owner_decoders[peer]=OwnerDelta.new()
   var state:Dictionary=owner_decoders[peer].decode(data.owner_delta)
   if not state.is_empty() and not actor.awaiting_deployment and not return_transition:owners.accept(actor,state)
  elif data.get("owner") is Dictionary:
   if not actor.awaiting_deployment and not return_transition:owners.accept(actor,data.owner)
  elif not return_transition:world.transport.submit_command(actor.actor_id,data.command)
 elif authority and kind=="battle_deploy":
  var peer=int(packet.get("peer",0));var actor=actor_for(peer)
  if actor==null or not (data.get("slot") is int) or not (data.get("base") is int):return
  var slot=int(data.slot);var member=member_for(peer)
  if slot<0 or slot>=4 or not member.formation[slot].enabled:return
  if not Session.formation_eligibility(member.formation,Session.room,int(member.team)).entries[slot].allowed:return
  if phase in ["loading","countdown"]:selections[peer]=data;return
  if actor.hp>0 or actor.respawn_remaining>0 or float(slot_ready[peer][slot])>world.elapsed:return
  var transition:Dictionary=actor.model.presentation.get("deathTransition",{})
  var delay=float(actor.model.presentation.get("deathDelay",2))+float(transition.get("duration",0))/1.25+float(transition.get("hold",0))+float(transition.get("fade",0))+5.0
  if actor.death_age<delay:return
  spawn(actor,data)
func spawn(actor,selection:Dictionary):
 var member=member_for(actor.owner_peer);var slot=int(selection.slot)
 if slot<0 or slot>=member.formation.size() or not Session.formation_eligibility(member.formation,Session.room,int(member.team)).entries[slot].allowed:return
 var choices:Array=world.deployment_choices(actor.team)
 if choices.is_empty():return
 var index=clampi(int(selection.base),0,choices.size()-1)
 if not str(selection.get("spawn_id", "")).is_empty():
  index=choices.find_custom(func(point):return str(point.id)==str(selection.spawn_id))
  if index<0:return
 owners.spawned(actor)
 world.commands.erase(actor.actor_id)
 actor.configure(member.formation[slot]);active_slots[actor.owner_peer]=slot
 actor.position=world.deployment_position(actor.team,actor.spawn_index,choices[index])
 world.city.allow_roof_exit(actor);actor.path=PackedVector2Array();actor.order_move=Vector2.ZERO;actor.order_fire=false
 actor.set_deployment_pending(false)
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
 var encoded:String=snapshot_encoder.poll()
 if authority and not encoded.is_empty() and not LobbyClient.battle.is_empty():
  LobbyClient.send({"type":"battle_snapshot","battle_id":LobbyClient.battle.id,"data":encoded})
  snapshot_bytes=encoded.length()
 if LobbyClient.state=="reconnecting":return
 if LobbyClient.battle.is_empty():return
 input_clock+=delta
 if input_clock>=0.05 and (authority or LobbyClient.wire==null or LobbyClient.wire.outgoing.size()<16384):
  input_clock=0
  if not pending.is_empty() or not authority:
   sequence+=1
   if authority:
    var actor=world.player
    if actor.owner_peer==LobbyClient.peer_id and phase=="playing":
     world.transport.submit_command(actor.actor_id,pending);input_times[actor.owner_peer]=Time.get_ticks_msec()
   else:
    var packet={"seq":sequence,"command":pending}
    if owners.initialized and phase=="playing":packet.owner_delta=owner_encoder.encode(owners.capture(world.player),sequence,sequence%10==0)
    packet.view=Rect2(world.camera.position+world.camera.offset-world.get_viewport_rect().size/world.camera.zoom/2,world.get_viewport_rect().size/world.camera.zoom)
    LobbyClient.battle_send("battle_input",packet);owners.outbox.clear()
   pending={}
 if not authority:return
 if phase=="countdown":
  countdown=maxf(0,countdown-delta)
  if countdown<=0:
   for actor in world.actors:
    if actor.owner_peer>0:spawn(actor,selections[actor.owner_peer])
    else:
     actor.position=actor.initial_position;actor.set_deployment_pending(false)
     actor.entry_remaining=actor.Entry.DROP+actor.Entry.SETTLE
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
 if snapshot_clock>=(1.0 if phase=="finished" else 0.1) and not snapshot_encoder.busy() and (LobbyClient.wire==null or LobbyClient.wire.outgoing.size()<=65536):
  snapshot_clock=0
  var snapshot=make_snapshot()
  snapshot_count+=1
  snapshot_encoder.submit(snapshot,snapshot_count%20==0,true)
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
# Weapon definitions are JSON values; guidance_target is their sole runtime Node.
# Duplicate in native code rather than recursively visiting every tuning scalar.
func recovery_jobs(jobs:Array) -> Array:
 var result:Array=jobs.duplicate(true)
 for job in result:
  var target=job.payload.get("guidance_target")
  job.payload.erase("guidance_target")
  job["guidance_id"]=target.actor_id if is_instance_valid(target) else -1
 return result
func make_snapshot() -> Dictionary:
 snapshot_serial+=1
 var actors:Array=[]
 var owner_actions:Dictionary={}
 var authority_actions:Dictionary={}
 for a in world.actors:
  if a.owner_peer>0:owners.refresh_consequences(a)
  # Finished attacks retain their local payload for reuse/debugging, but cannot resume.
  var melee_payload:Dictionary=a.arsenal.melee_payload.duplicate(true) if a.arsenal.melee_active() or not a.clash.is_empty() else {}
  authority_actions[a.actor_id]={"jobs":recovery_jobs(a.arsenal.jobs),"payload":melee_payload,"target":a.arsenal.channel_target,"motor":[a.motor.boost_age,a.motor.boost_held,a.motor.boost_initial_speed,a.motor.boost_cooldown,a.motor.foot_clock],"clash_ready":a.clash_ready,"health":[a.health.dp_delay,a.health.burn_tick,a.health.protection,a.health.knocked_down],"burn_weapon":a.health.burn_weapon.duplicate(true),"burn_owner":a.health.burn_owner.actor_id if is_instance_valid(a.health.burn_owner) else -1,"environment":[a.knockback,a.vertical_speed,a.landing_peak,a.fire_held]}
  if a.owner_peer>0:owner_actions[a.actor_id]={"payload":melee_payload,"target":a.arsenal.channel_target}
  actors.append([a.actor_id,a.position,a.config.duplicate(true),Schema.actor_values(a),Schema.arsenal_values(a.arsenal),Schema.visual_values(a.visual),Schema.ability_values(a.abilities),a.abilities.active.get("id",""),a.health.knocked_down,a.motor.boost_age])
 var artillery:Dictionary={}
 for a in world.actors:
  if a.arsenal.artillery_slot>=0:artillery[a.actor_id]=[a.arsenal.artillery_slot,a.arsenal.artillery_age]
 var shots:Array=[]
 var live_owner_shots:Dictionary={}
 var render_weapons:Dictionary={}
 for p in world.projectiles:
  var event_id:int=int(p.weapon.get("owner_event",-1))
  if event_id>=0:
   if not live_owner_shots.has(p.owner.actor_id):live_owner_shots[p.owner.actor_id]=[]
   if not event_id in live_owner_shots[p.owner.actor_id]:live_owner_shots[p.owner.actor_id].append(event_id)
  var render_key=hash([p.id,p.weapon.projectile,p.weapon.get("mortar",{}),p.weapon.get("damageComponents",{}),p.weapon.get("tuning",{}),p.weapon.get("nativePayload",{})])
  if not render_weapons.has(render_key):
   var render_weapon:Dictionary=p.weapon.duplicate()
   render_weapon.erase("guidance_target");render_weapon.erase("hit_ids");render_weapon.erase("owner_event")
   render_weapons[render_key]=render_weapon.duplicate(true)
  shots.append([p.owner.actor_id,p.id,p.position,p.direction,p.speed,p.age,p.life,p.elevation,p.get("ground",false),p.get("destination",Vector2.ZERO),p.get("flight",1.0),render_key,{"owner_event":p.weapon.get("owner_event",-1),"remaining":p.get("remaining",p.speed*p.life),"hp":p.get("hp",0.0),"start":p.get("start",p.position),"initial_elevation":p.get("initial_elevation",p.elevation),"target":p.target.actor_id if is_instance_valid(p.get("target")) else -1,"bomb_height":p.get("bomb_height",0.0)}])
 var flames:Array=[]
 for flame in world.projectile_system.flames:flames.append([flame.owner.actor_id,flame.weapon.id,flame.age,flame.position,flame.direction])
 var tethers:Array=[]
 for tether in world.projectile_system.tethers:tethers.append([tether.owner.actor_id,tether.weapon.id,tether.age,tether.angle])
 var headquarters:Dictionary={}
 for key in world.city.buildings:
  if world.city.buildings[key].headquarters:headquarters[key]=world.city.buildings[key].hp
 var dead_buildings:Array=[]
 for key in world.city.buildings:
  if world.city.buildings[key].hp<=0:dead_buildings.append(key)
 var active_owners:Array=[]
 for actor in world.actors:active_owners.append(actor.owner_peer)
 # Formation loadouts are immutable after creation; only ready timers and active slot vary.
 var formations:Dictionary={}
 for id in world.ai_formations:
  var formation:Dictionary=world.ai_formations[id]
  formations[id]={"slots":formation.slots,"ready":formation.ready.duplicate(),"active":formation.active}
 return {"authority_state":{"actions":authority_actions,"formations":formations,"stats":world.match_stats.duplicate(true),"contributors":world.damage_contributors.duplicate(true),"threats":world.base_threat_until.duplicate(true),"supply":world.supply_idle.duplicate(true),"seen_events":owners.seen_events.duplicate()},"headquarters":headquarters,"live_owner_shots":live_owner_shots,"owner_event_ack":owners.seen_events.duplicate(true),"active_owners":active_owners,"released_peers":released_peers.duplicate(true),"owner_actions":owner_actions,"owner_epochs":owners.epochs.duplicate(true),"owner_revisions":owners.revisions.duplicate(true),"artillery":artillery,"selections":selections.duplicate(true),"intro_age":intro_age,"supplying":world.actors.filter(func(a):return a.supplying).map(func(a):return a.actor_id),"render_weapons":render_weapons,"flames":flames,"ai_updates":world.ai_updates,"tethers":tethers,"seq":snapshot_serial,"phase":phase,"countdown":countdown,"time":world.elapsed,"remaining":world.remaining,"score":world.score.duplicate(true),"gauge":world.gauge.duplicate(true),"points":world.control_points.duplicate(true),"actors":actors,"shots":shots,"events":events.duplicate(true),"buildings":dead_buildings,"ready":slot_ready.duplicate(true),"active":active_slots.duplicate(true),"result":Session.last_result.duplicate(true) if world.ended else {}}
func apply_snapshot(data:Dictionary):
 if not data.get("actors") is Array or data.actors.size()>world.actors.size() or not data.get("seq") is int:return
 if int(data.seq)<=received_sequence:return
 for row in data.actors:
  if not row is Array or row.size()!=10 or not row[1] is Vector2 or not row[2] is Dictionary or not row[3] is Array or row[3].size()!=ACTOR_FIELDS.size():return
 received_sequence=int(data.seq);target_age=0;remote_ai_updates=int(data.get("ai_updates",0))
 interest_ids.clear()
 for id in data.get("interest",range(world.actors.size())):interest_ids[int(id)]=true
 phase=str(data.get("phase","loading"));countdown=float(data.get("countdown",10))
 intro_age=float(data.get("intro_age",0))
 selections=data.get("selections",{})
 world.suspended=phase in ["loading","countdown","deployment"]
 world.elapsed=float(data.time);world.remaining=float(data.remaining);world.score.assign(data.score);world.gauge.assign(data.gauge)
 world.control_points.assign(data.points);slot_ready=data.ready;active_slots=data.active
 var active_owners:Array=data.get("active_owners",[])
 for index in range(mini(active_owners.size(),world.actors.size())):
  var actor=world.actors[index];actor.owner_peer=int(active_owners[index]);actor.is_player=actor==world.player
 released_peers=data.get("released_peers",{})
 for peer_key in released_peers:
  var released_actor=world.actors[int(released_peers[peer_key])]
  if not world.ai_formations.has(released_actor.actor_id):
   world.ai_formations[released_actor.actor_id]={"slots":world.ai.make_formation(released_actor.team,released_actor.spawn_index),"ready":[world.elapsed,world.elapsed,world.elapsed,world.elapsed],"active":0}
 world.city.coverage.queue_redraw()
 for row in data.actors:
  var id=int(row[0])
  if id<0 or id>=world.actors.size():continue
  var a=world.actors[id]
  a.supplying=id in data.get("supplying",[])
  var owned:bool=owners.local(a)
  var incoming_epoch:int=int(data.get("owner_epochs",{}).get(id,0))
  var incoming_revision:int=int(data.get("owner_revisions",{}).get(id,0))
  var new_life:bool=incoming_epoch!=owners.epoch(a)
  var same_life:bool=owned and owners.initialized and not new_life and phase=="playing" and a.hp>0
  var local_position:Vector2=a.position
  var local_velocity:Vector2=a.velocity
  var local_return_remaining:float=a.emergency_return_remaining
  var local_return_ready:bool=a.emergency_return_ready
  var local_return_pending:bool=a.awaiting_deployment
  var local_motor:Array=values(a.motor,owners.MOTOR) if same_life else []
  var preserve:bool=owned and owners.initialized and phase=="playing" and incoming_epoch==owners.epoch(a) and incoming_revision==owners.revision(a) and a.hp>0
  var saved:Dictionary=owners.save_local(a) if preserve else {}
  owners.epochs[id]=incoming_epoch;owners.revisions[id]=incoming_revision
  var was_dead:bool=a.hp<=0
  # A deployment epoch is a complete initialization even for an identical loadout.
  # Never keep a previous life/system's cached motor, weapon or animation state.
  if new_life or (a.config!=row[2] and not preserve):a.configure(row[2])
  assign_values(a,ACTOR_FIELDS,row[3]);assign_values(a.arsenal,ARSENAL_FIELDS,row[4]);assign_values(a.visual,VISUAL_FIELDS,row[5]);assign_values(a.abilities,ABILITY_FIELDS,row[6])
  if same_life:
   if local_return_remaining>=0 and (a.emergency_return_remaining>=0 or Time.get_ticks_msec()-a.emergency_return_started_msec<750):
    a.emergency_return_remaining=minf(local_return_remaining,a.emergency_return_remaining) if a.emergency_return_remaining>=0 else local_return_remaining
    a.emergency_return_ready=local_return_ready or a.emergency_return_ready
    a.awaiting_deployment=local_return_pending or a.awaiting_deployment
   elif a.awaiting_deployment and a.emergency_return_finished_msec>0 and Time.get_ticks_msec()-a.emergency_return_finished_msec<750:
    a.awaiting_deployment=false;a.emergency_return_ready=false;a.emergency_return_remaining=-1.0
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
  if not same_life and (not targets.has(id) or was_dead and a.hp>0 or a.position.distance_squared_to(row[1])>160000):
   a.position=row[1];a.reset_physics_interpolation()
  targets[id]={"from":a.position,"to":row[1]}
  if preserve and a.hp>0:
   owners.restore_local(a,saved)
  elif owned:
   if not same_life:a.position=row[1];a.reset_physics_interpolation()
   owners.outbox.clear()
   a.arsenal.jobs.clear();a.arsenal.primary_held=false
   var action:Dictionary=data.get("owner_actions",{}).get(id,{})
   a.arsenal.melee_payload=action.get("payload",{})
   a.arsenal.channel_target=action.get("target",a.position)
  if same_life:
   # Combat revisions interrupt actions, not owner-controlled motion.
   a.position=local_position;a.velocity=local_velocity
   if owned and not a.awaiting_deployment and local_return_pending and local_position.x < -9000:a.position=row[1]
   assign_values(a.motor,owners.MOTOR,local_motor)
  if owned:
   owners.initialized=true
   if a.stun_remaining>0:
    a.visual.state_clip="Common_Stagger" if a.health.knocked_down else "Common_Daze"
   elif a.visual.state_clip in ["Common_Daze","Common_Stagger","Common_Stun"]:
    a.visual.state_clip="";a.visual.idle_hold_pose={};a.visual.idle_hold_until=0
  a.awaiting_deployment=a.awaiting_deployment or phase in ["loading","countdown"]
  if a.awaiting_deployment:
   a.visible=false;a.presentation_active=false
  a.visual.visible=not a.exploded;a.collision_layer=0 if a.exploded else 2;a.collision_mask=0
  if owned and a.hp>0:
   a.collision_layer=2;a.collision_mask=1 if a.in_space else 3
  a.visual.shield_visible=a.shield_hp>0
  if a.awaiting_deployment:
   a.collision_layer=0;a.collision_mask=0
   a.set_deferred("collision_layer",0);a.set_deferred("collision_mask",0)
  a.queue_redraw()
 for marker in data.get("map_actors",[]):
  if not marker is Array or marker.size()!=5:continue
  var id:int=int(marker[0])
  if id<0 or id>=world.actors.size() or interest_ids.has(id):continue
  var actor=world.actors[id]
  actor.position=marker[1];actor.hp=float(marker[2]);actor.exploded=bool(marker[3]);actor.facing=float(marker[4])
  actor.awaiting_deployment=actor.awaiting_deployment or phase in ["loading","countdown"]
  actor.visible=false;actor.presentation_active=false;actor.collision_layer=0
  targets.erase(id)
 if not data.get("map_actors",[]).is_empty() and MapCache.world==world:
  MapCache.refresh();MapCache.age=0.0
 var predicted:Array=[]
 for p in world.projectiles:
  if not owners.local(p.owner) or p.life<=0:continue
  var event_id:int=int(p.weapon.get("owner_event",-1))
  var acknowledged:int=int(data.get("owner_event_ack",{}).get(p.owner.actor_id,-1))
  # Keep local trajectories; authoritative removal still ends a confirmed hit.
  if not p.weapon.get("client_authoritative",false) and data.has("live_owner_shots") and event_id>=0 and event_id<=acknowledged and not event_id in data.live_owner_shots.get(p.owner.actor_id,[]):continue
  predicted.append(p)
 # Acknowledgement confirms damage; it must not rewind the owner's visual bullet.
 world.projectiles.clear()
 for row in data.get("shots",[]):
  if row.size()<12 or int(row[0])<0 or int(row[0])>=world.actors.size():continue
  var owner=world.actors[int(row[0])];var weapon:Dictionary=data.get("render_weapons",{}).get(row[11],{})
  if owners.local(owner):continue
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
 for key in data.get("headquarters",{}):
  world.city.apply_building_health(str(key),float(data.headquarters[key]))
 for key in data.get("buildings",[]):
  if world.city.buildings.has(key) and world.city.buildings[key].hp>0:world.city.apply_building_health(str(key),0)
 for event in data.get("events",[]):
  if event[0]=="effect":
   if event.size()<5 or int(event[4])!=LobbyClient.peer_id:world.asset_effect(event[1],event[2],event[3])
  elif event[0]=="impulse":
   world.actors[int(event[1])].knockback=event[2]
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
   if not (owners.local(source) and (event[2] in owners.FEEDBACK or event[2] in ["networkShot","hitConfirm"])):
    owners.receiving=true;world._feedback(source,event[2],event[3]);owners.receiving=false
 if not data.get("result",{}).is_empty() and not world.ended:
  world.ended=true;Session.last_result=data.result;world.match_finished.emit(data.result)
 world.score_changed.emit()
func _predict_owner_contact(projectile:Dictionary,start:Vector2,end:Vector2)->bool:
 var travel:float=start.distance_to(end)
 if travel<=0.0001:return false
 client_hit_ray.from=start;client_hit_ray.to=end;client_hit_ray.collision_mask=1
 client_hit_ray.exclude=world.city.friendly_base_rids(projectile.owner.team)
 var terrain:Dictionary=world.get_world_2d().direct_space_state.intersect_ray(client_hit_ray)
 var best:float=start.distance_to(terrain.position) if not terrain.is_empty() else travel+1.0
 var victim=null;var shield_hit:=false
 for candidate in world.spatial.nearby_damage((start+end)*0.5,travel*0.5+80.0):
  if candidate.team==projectile.owner.team or candidate.awaiting_deployment or candidate.exploded or not interest_ids.has(candidate.actor_id):continue
  var shield_fraction:float=world.projectile_system.shield_ray(candidate,start,end)
  if shield_fraction<=1.0 and shield_fraction*travel<best:
   best=shield_fraction*travel;victim=candidate;shield_hit=true
  var offset:Vector2=start-candidate.position
  var along:float=offset.dot(projectile.direction)
  var discriminant:float=along*along-offset.length_squared()+1600.0
  if discriminant<0.0:continue
  var distance:float=maxf(0.0,-along-sqrt(discriminant))
  if distance<=travel and distance<best and (offset.length_squared()<=1600.0 or -along+sqrt(discriminant)>=0.0):
   best=distance;victim=candidate;shield_hit=false
 if victim==null and terrain.is_empty():return false
 projectile.position=start+projectile.direction*minf(best,travel)
 projectile.life=0.0
 owners.queue_hit(projectile.owner,projectile,victim,projectile.position,shield_hit)
 return true

func present(delta:float):
 if LobbyClient.state=="reconnecting":return
 target_age+=delta
 if phase=="deployment":intro_age=minf(world.player.Entry.INTRO,intro_age+delta)
 var blend=clampf(target_age/0.1,0,1)
 spatial_clock+=delta
 world.render_rect=Rect2(world.camera.position+world.camera.offset-world.get_viewport_rect().size/world.camera.zoom/2,world.get_viewport_rect().size/world.camera.zoom)
 for a in world.actors:
  if not interest_ids.has(a.actor_id):
   a.presentation_active=false;a.visible=false;continue
  var locally_driven:bool=owners.local(a) and owners.initialized and phase=="playing" and a.hp>0
  if not locally_driven and targets.has(a.actor_id):
   a.position=targets[a.actor_id].from.lerp(targets[a.actor_id].to,blend)
   if target_age>0.1 and a.hp>0 and a.stun_remaining<=0 and a.entry_remaining<=0:a.position+=a.velocity*minf(target_age-0.1,0.15)
  a.presentation_active=not a.awaiting_deployment and interest_ids.has(a.actor_id) and world.render_rect.grow(150).has_point(a.position);a.visible=a.presentation_active
  if not a.presentation_active:continue
  if not locally_driven:a.visual.advance_animation(delta)
  a.visual.rotation=a.facing+a.abilities.evasion_rotation(target_age)
  a.visual.weapon_slot=a.slot;a.visual.dead=a.hp<=0;a.visual.boosting=a.boosting;a.visual.guarding=a.guarding;a.visual.moving=a.velocity.length_squared()>4
  if a.arsenal.artillery_slot >= 0:a.arsenal.artillery_age += delta
  a.visual.position=Vector2(0,-a.elevation)
  a.visual.scale=Vector2.ONE*2.6*clampf(1+(a.elevation-1)*0.008,0.85,1.65)
  if a.entry_remaining>0:a.Entry.present(a,a.Entry.DROP+a.Entry.SETTLE-a.entry_remaining,90 if phase=="deployment" else 60,0)
  a.silhouette=a.UnitEnvironment.silhouette(a,world.player);a.visual.modulate=Color(0.08,0.12,0.16,0.42) if a.silhouette else Color.WHITE
  if a.role_badge!=null:a.role_badge.visible=a.hp>0 and not a.silhouette
 if phase in ["loading","countdown"]:world.camera.position=world.player.initial_position
 else:world.camera.position=world.camera_target.position if is_instance_valid(world.camera_target) and world.camera_target.hp>0 else world.player.position
 if spatial_clock>=1.0/60.0:
  spatial_clock=fmod(spatial_clock,1.0/60.0)
  world.spatial.rebuild(world.actors)
 for p in world.projectiles:
  if target_age<=0.15 or owners.local(p.owner):
   var previous:Vector2=world.projectile_system.visual_position(p)
   var start:Vector2=p.position
   var drift := 0.5 if p.get("in_space",false) and p.weapon.get("parameters",{}).get("kind","")=="grenade" else 1.0
   p.age+=delta;p.life=maxf(0,p.life-delta)
   if owners.local(p.owner) and p.get("ground",false):
    if p.get("in_space",false) and p.weapon.get("parameters",{}).get("kind","")=="grenade":p.position+=p.direction*p.speed*delta*drift
    else:p.position=p.start.lerp(p.destination,clampf(p.age/maxf(0.01,float(p.flight)),0,1))
    if p.life<=0:owners.queue_hit(p.owner,p,null,p.position,false)
   else:
    if owners.local(p.owner) and is_instance_valid(p.get("target")) and p.age<float(p.weapon.projectile.get("trackingSeconds",0)):
     p.direction=Vector2.from_angle(rotate_toward(p.direction.angle(),p.position.direction_to(p.target.position).angle(),float(p.weapon.projectile.get("homingTurnRate",0))*delta))
    p.position+=p.direction*p.speed*delta*drift
    if owners.local(p.owner) and p.weapon.get("client_authoritative",false):
     if not _predict_owner_contact(p,start,p.position) and p.life<=0:
      if float(p.weapon.get("nativePayload",{}).get("ProjectileBlastRange",0))>0:owners.queue_hit(p.owner,p,null,p.position,false)
      else:world.asset_effect(str(p.weapon.get("hitEffect","Explosion_Hit_1")),p.position,p.direction.angle(),true)
   var spec:Dictionary=p.weapon.projectile
   if p.ground and p.weapon.get("parameters",{}).get("kind","")=="grenade":
    if Session.settings.particles and world.projectile_system.trails.size()<1600 and world.presentation_contains(p.position):
     world.projectile_system.trails.append({"from":previous,"to":world.projectile_system.visual_position(p),"data":{"lifetime":0.35,"alpha":0.5},"life":0.35})
   if Session.settings.particles and spec.has("trail") and world.projectile_system.trails.size()<1600 and world.presentation_contains(p.position):
    world.projectile_system.trails.append({"from":previous,"to":p.position,"data":spec.trail,"life":float(spec.trail.get("lifetime",0.1))})
 for i in range(world.projectiles.size()-1,-1,-1):
  if world.projectiles[i].life<=0:world.projectiles.remove_at(i)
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
  owner_encoder.reset();snapshot_encoder.reset()
  world.suspended=true;pending.clear();owners.initialized=false;owners.outbox.clear()
  for actor in world.actors:
   if actor.owner_peer>0:world._apply_command(actor,{})
 elif LobbyClient.state=="connected":
  authority=int(LobbyClient.battle.get("authority",0))==LobbyClient.peer_id
  world.is_authority=authority
  if authority:_enable_authority()
  world.suspended=phase!="playing"

func _restore_simulation(snapshot:Dictionary)->void:
 # Full global recovery is only delivered to the new authority.
 world.projectiles.clear()
 for row in snapshot.get("shots",[]):
  if row.size()<13:continue
  var extra:Dictionary=row[12].duplicate(true)
  var target_id:int=int(extra.get("target",-1))
  extra.merge({"owner":world.actors[int(row[0])],"id":row[1],"weapon":snapshot.render_weapons[row[11]],"position":row[2],"direction":row[3],"speed":row[4],"age":row[5],"life":row[6],"elevation":row[7],"ground":row[8],"destination":row[9],"flight":row[10],"trail_clock":0.0,"in_space":Session.city.get("environment", "")=="space","target":world.actors[target_id] if target_id>=0 and target_id<world.actors.size() else null},true)
  extra.weapon=extra.weapon.duplicate(true)
  if int(extra.get("owner_event",-1))>=0:extra.weapon.owner_event=int(extra.owner_event)
  world.projectiles.append(extra)
 for flame in world.projectile_system.flames:
  flame.pulses=0;flame.hits={};flame.fx=0.0
 var recovery:Dictionary=snapshot.get("authority_state",{})
 world.ai_formations=recovery.get("formations",world.ai_formations)
 world.match_stats=recovery.get("stats",world.match_stats)
 world.damage_contributors=recovery.get("contributors",{})
 world.base_threat_until=recovery.get("threats",{})
 world.supply_idle=recovery.get("supply",{})
 owners.seen_events=recovery.get("seen_events",{})
 world.melee_system.clashes.clear()
 var clashes_seen:Dictionary={}
 for actor in world.actors:
  var action:Dictionary=recovery.get("actions",{}).get(actor.actor_id,{})
  actor.arsenal.jobs=action.get("jobs",[]).duplicate(true)
  for job in actor.arsenal.jobs:
   var guidance_id:int=int(job.get("guidance_id",-1))
   job.payload["guidance_target"]=world.actors[guidance_id] if guidance_id>=0 and guidance_id<world.actors.size() else null
   job.erase("guidance_id")
  actor.arsenal.melee_payload=action.get("payload",{})
  actor.arsenal.channel_target=action.get("target",actor.position)
  if action.has("motor"):assign_values(actor.motor,owners.MOTOR,action.motor)
  actor.clash_ready=float(action.get("clash_ready",0))
  if action.has("health"):assign_values(actor.health,["dp_delay","burn_tick","protection","knocked_down"],action.health)
  if action.has("environment"):assign_values(actor,["knockback","vertical_speed","landing_peak","fire_held"],action.environment)
  actor.health.burn_weapon=action.get("burn_weapon",{})
  var burn_owner:int=int(action.get("burn_owner",-1))
  actor.health.burn_owner=world.actors[burn_owner] if burn_owner>=0 and burn_owner<world.actors.size() else null
  if not actor.clash.is_empty():
   var record:Dictionary=actor.clash.record
   var key:int=mini(record.a.actor_id,record.b.actor_id)
   if not clashes_seen.has(key):clashes_seen[key]=record;world.melee_system.clashes.append(record)
   else:actor.clash.record=clashes_seen[key]
  actor.collision_mask=0 if actor.exploded or actor.awaiting_deployment else (1 if actor.in_space else 3)
  actor.set_deferred("collision_mask",actor.collision_mask)
 snapshot_serial=int(snapshot.get("seq",snapshot_serial))
 snapshot_encoder.reset()

func _exit_tree():
 snapshot_encoder.reset()
