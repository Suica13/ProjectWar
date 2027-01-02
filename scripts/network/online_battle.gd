extends Node
const Codec=preload("res://scripts/network/battle_codec.gd")
const Schema=preload("res://scripts/network/snapshot_schema.gd")
const Flights=preload("res://scripts/components/projectile_system.gd")
const ACTOR_FIELDS=Schema.ACTOR_FIELDS
const ARSENAL_FIELDS=Schema.ARSENAL_FIELDS
static var clash_field := ACTOR_FIELDS.find("clash")
static var parts_field := ACTOR_FIELDS.find("broken_parts")
static var hp_field := ACTOR_FIELDS.find("hp")
static var shield_field := ACTOR_FIELDS.find("shield_hp")
static var recall_field := ACTOR_FIELDS.find("emergency_return_remaining")
static var entry_field := ACTOR_FIELDS.find("entry_remaining")
static var pending_field := ACTOR_FIELDS.find("awaiting_deployment")
const VISUAL_FIELDS=Schema.VISUAL_FIELDS
const ABILITY_FIELDS=Schema.ABILITY_FIELDS
var world
var owners=preload("res://scripts/network/owner_replication.gd").new(self)
var melee=preload("res://scripts/network/melee_replication.gd").new(self)
var authority:=false
const OVERVIEW_DURATION := 6.8
var phase:="loading"
var countdown:=10.0
var intro_age:=0.0
var entry_landed:=false
var snapshot_clock:=0.0
var playing_link
var snapshot_encoder=preload("res://scripts/network/snapshot_encoder.gd").new()
var snapshot_receiver=preload("res://scripts/network/snapshot_delta.gd").new()
# One serial decoder per connection. The worker owns the receiver while
# running; it never reads the scene, the socket or the live weapon arrays.
class SnapshotRead:
 var state:Dictionary={}
 var refresh:=false
 var missing_base:=false
 var battle_id:int
 var started:int
 var task:=-1
 func decode(receiver,payload:Variant,compact:bool):
  var packet:=Codec.unpack(payload)
  if packet.is_empty():return
  missing_base=packet.has("base") and not receiver.anchors.has(packet.base)
  var snapshot:Dictionary=receiver.receive_stream(packet)
  if snapshot.is_empty():return
  if compact and not preload("res://scripts/network/replica_codec.gd").expand(snapshot):return
  state=snapshot
  refresh=packet.has("retain")

var reading:SnapshotRead
var snapshot_count:=0
var snapshot_serial:=0
var interest_ids:Dictionary={}
var spatial_clock:=0.0
var input_clock:=0.0
const OwnerDelta=preload("res://scripts/network/owner_delta.gd")
var owner_encoder=OwnerDelta.new()
var compact_inputs:=false
var last_view:=Rect2()
var deferred_idle:=false
var owner_decoders:Dictionary={}
var sequence:=0
var received_sequence:=-1
var death_epochs:Dictionary={}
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
var jitter_margin:=0.0
var last_sample_time:=0.0
var blend_time:=0.05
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
   Session.room.player_team=int(m.team);Session.pilot_name=m.name
   # The server strips private inventory indices. Keep them on matching local slots.
   var slots:Array=m.formation.duplicate(true)
   for i in mini(slots.size(),Session.formation.size()):
    var local:Dictionary=Session.formation[i]
    if local.has("hangar_index") and local.unit==slots[i].unit and local.get("paint_scheme","default")==slots[i].get("paint_scheme","default"):
     slots[i].hangar_index=local.hangar_index
   Session.formation=slots
 Session.select_map(Session.room.get("map","NEWCITY_01"))
func _ready():
 authority=int(LobbyClient.battle.authority)==LobbyClient.peer_id
 world.is_authority=authority;world.suspended=true
 LobbyClient.battle_packet.connect(_route_packet)
 LobbyClient.changed.connect(_connection_changed)
 for actor in world.actors:
  if actor.owner_peer>0:
   _init_slots(actor)
 world.combat_event.connect(owners.record)
 if world.operation!=null:countdown=0.1
 if authority:_enable_authority()
 for peer in LobbyClient.battle.get("departed",[]):release_peer(int(peer))
 if LobbyClient.battle.get("released",false):phase="overview"
func _init_slots(actor):
 var timers: Array=[]
 timers.resize(Session.PERSONAL_SLOTS + (Session.FACTION_SLOTS if Session.has_faction_units(Session.room) else 0))
 timers.fill(0.0)
 slot_ready[actor.owner_peer]=timers
 var member=member_for(actor.owner_peer)
 var roster:Dictionary=world.deployment_roster(member.formation,actor.team,true)
 var first:int=roster.entries.find_custom(func(entry):return entry.allowed and world.economy.affordable(actor.actor_id,entry.index,entry.cost))
 active_slots[actor.owner_peer]=maxi(0,first)
 var initial_spawns:Array=world.deployment_choices(actor.team)
 var initial_spawn_id:String=str(initial_spawns[0].id) if not initial_spawns.is_empty() else ""
 selections[actor.owner_peer]={"slot":active_slots[actor.owner_peer],"base":0,"spawn_id":initial_spawn_id}

# Actor indices are team-major, even when lobby members are interleaved.
# Replace the existing AI seat in place so snapshot and projectile IDs stay stable.
func _sync_reinforcements():
 var positions := [0, int(Session.room.team_size)]
 for member in LobbyClient.battle.members:
  var team := int(member.team)
  var index := int(positions[team])
  positions[team]+=1
  if index>=world.actors.size():continue
  var actor=world.actors[index]
  if member.get("bot",false):
   if member.has("stand_in"):continue
   if authority and world.ai_formations.has(index) and world.economy.accounts.has(index):
    # The reconnect window closed. A pilot leaving during deployment must
    # not leave the AI permanently parked off the map.
    world.economy.accounts.erase(index)
    if actor.awaiting_deployment and phase=="playing":
     actor.set_deployment_pending(false)
     world._respawn_ai(actor,0,world.spawn_position(team,actor.spawn_index))
     world.spatial.relocate(index)
   if actor.network_name!=member.name:
    actor.network_name=member.name
    world.stats_for(actor).name=member.name
   continue
  if not member.get("relief",false):continue
  var peer:=int(member.id)
  if actor.network_name!=member.name:
   actor.network_name=member.name
   world.match_stats.erase(index)
  if authority and not slot_ready.has(peer) and not peer in LobbyClient.battle.get("departed",[]):
   _admit(actor,member)

func _admit(actor,member:Dictionary):
 var id:=int(actor.actor_id)
 var peer:=int(member.id)
 for previous in released_peers.keys():
  if int(released_peers[previous])==id:
   released_peers.erase(previous)
   slot_ready.erase(previous)
   active_slots.erase(previous)
   selections.erase(previous)
 if not actor.clash.is_empty():
  var record=actor.clash.record
  world.melee_system._release(record.a)
  world.melee_system._release(record.b)
  world.melee_system.clashes.erase(record)
 world.ai_formations.erase(id)
 world.ai.memory.erase(id)
 world.reinforcements.erase(id)
 world.commands.erase(id)
 world.supply_idle.erase(id)
 world.damage_contributors.erase(id)
 for table in [world.damage_contributors,world.hq_contributions]:
  for row in table.values():row.erase(id)
 # Do not credit the new pilot for damage from the previous AI's projectiles.
 for i in range(world.projectiles.size()-1,-1,-1):
  if world.projectiles[i].owner==actor:world.projectiles.remove_at(i)
 for other in world.actors:
  if other.health.burn_owner==actor:other.health.burn_owner=null
 world.match_stats.erase(id)
 actor.owner_peer=peer
 actor.network_name=member.name
 actor.is_player=actor==world.player
 world.stats_for(actor)
 world.economy.reinforce(id,world.elapsed)
 # A new pilot inherits the actor index, never the previous pilot's event
 # sequence. spawned() below advances the life epoch to reject old packets.
 owners.seen_events.erase(id)
 owners.next_weld.erase(id)
 owners.combat_signatures.erase(id)
 owner_decoders.erase(peer)
 input_sequences.erase(peer)
 input_times.erase(peer)
 _init_slots(actor)
 owners.spawned(actor)
 world.pilots.clear_sortie(world,actor)
 actor.configure(_deployment_config(peer,active_slots[peer]))
 actor.velocity=Vector2.ZERO
 actor.path=PackedVector2Array()
 actor.order_move=Vector2.ZERO
 actor.order_fire=false
 actor.set_deployment_pending(true)
 world.spatial.relocate(id)

func _enable_authority()->void:
 for actor in world.actors:
  clear_lead(actor)
  if not actor.destroyed.is_connected(record_death):actor.destroyed.connect(record_death)
 if not world.combat_event.is_connected(record_event):world.combat_event.connect(record_event)
 if not world.match_finished.is_connected(_authority_match_finished):world.match_finished.connect(_authority_match_finished)
 if not world.visual_effect.is_connected(_authority_visual_effect):world.visual_effect.connect(_authority_visual_effect)
func _authority_visual_effect(id,point,angle,attachment:Dictionary={})->void:
 if not authority:return
 # Field absorption is decided on the authority, including the shooter's own hit.
 if events.size()<256:events.append(["effect",id,point,angle,0 if attachment.has("i_field") else shot_effect_owner,attachment])
func _authority_match_finished(result:Dictionary)->void:
 if not authority:return
 phase="finished"
 # Queue settlement before a fast return click. The last UDP frame may never arrive.
 if LobbyClient.battle.get("individual_results",false):
  result_sent=true
  LobbyClient.battle_send("battle_end",{"result":result,"events":events.filter(func(e):return e[0]=="task")})
 else:events.append(["result",result])
func release_peer(peer:int)->void:
 var actor=actor_for(peer)
 if actor==null:return
 world.reinforcements.erase(actor.actor_id)
 if actor.cargo!=null and authority:
  actor.cargo.position=actor.position
  actor.cargo.detach()
  world.strategic.refresh_map()
 # A bot writes world directions. Discard any pending keyboard steering input.
 world.commands.erase(actor.actor_id)
 actor.drive_axes=false
 actor.order_move=Vector2.ZERO
 released_peers[peer]=actor.actor_id;actor.owner_peer=0;actor.is_player=false
 world.ai_formations[actor.actor_id]={"slots":world.ai.make_formation(actor.team,actor.spawn_index),"ready":[world.elapsed,world.elapsed,world.elapsed,world.elapsed],"active":0}
 input_times.erase(peer)
func restore_peer(peer:int)->void:
 if not released_peers.has(peer):return
 var actor=world.actors[int(released_peers[peer])]
 # The returning client may have loaded a new scene with a fresh input sequence.
 input_sequences.erase(peer)
 owner_decoders.erase(peer)
 world.commands.erase(actor.actor_id)
 world.ai.memory.erase(actor.actor_id)
 world.reinforcements.erase(actor.actor_id)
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
 # Wait for the authority to confirm the return destination and start its drop.
 if not authority and phase=="playing" and owners.initialized and not world.suspended and not value.has("return_destination"):
  world.transport.submit_command(world.player.actor_id,value)
 # Preserve short fire/secondary pulses as well as one-shot controls between samples.
 if value.has("return_destination"):
  for key in ["fire","secondary","tackle","boost"]:pending.erase(key)
  pending.move=Vector2.ZERO
 if pending.get("reload",false):value["reload_secondary"]=pending.get("reload_secondary",false)
 for key in ["fire","secondary","reload","cycle_secondary","evade","tackle","interact","drop_device"]:
  if pending.get(key,false):value[key]=true
 # Boost source belongs to the latest sample, not a latched action.
 if value.has("boost"):pending.erase("stick_boost")
 if value.has("move"):pending.erase("drive_axes")
 pending.merge(value,true)
func deploy(slot:int,base:int,spawn_id:String=""):
 LobbyClient.battle_send("battle_deploy",{"slot":slot,"base":base,"spawn_id":spawn_id})
func _finish_read(wait:bool,discard:=false)->void:
 if reading==null or (not wait and not WorkerThreadPool.is_task_completed(reading.task)):return
 var job:=reading
 WorkerThreadPool.wait_for_task_completion(job.task)
 reading=null
 if discard or world.ended or authority:return
 if LobbyClient.udp==null or LobbyClient.battle.get("id")!=job.battle_id:return
 if job.state.is_empty():
  if job.missing_base:LobbyClient.udp.missing_anchor(1,job.battle_id)
  return
 LobbyClient.udp.accepted_state(1)
 if job.refresh:LobbyClient.udp.acknowledge(1,job.battle_id,job.state.seq)
 var previous:=received_sequence
 apply_snapshot(job.state)
 # The visual interpolation clock includes time spent waiting for decode.
 # Never advance weapons, collision, authority or the prediction ceiling.
 if received_sequence>previous:
  target_age=minf(blend_time,(Time.get_ticks_usec()-job.started)/1000000.0)

# Owner hits, placement and boarding can query physics. Defer their packet
# and its ordered suffix together, including a host handoff. Unrelated guest
# snapshots may still start background decoding immediately.
var _physics_inbox: Array[Dictionary] = []

func _route_packet(packet:Dictionary) -> void:
 if not _physics_inbox.is_empty():
  _physics_inbox.append(packet)
 elif (packet.type=="battle_input" or packet.type=="battle_takeover") and WarBattleWorld.physics_locked():
  _physics_inbox.append(packet)
  get_tree().physics_frame.connect(_drain_packets,CONNECT_ONE_SHOT)
 else:
  receive(packet)

func _drain_packets() -> void:
 var batch := _physics_inbox
 _physics_inbox = []
 for packet in batch:
  if not is_inside_tree() or is_queued_for_deletion(): break
  receive(packet)

func receive(packet:Dictionary):
 # Preserve wire order even when a reliable event or host handoff follows
 # immediately after a snapshot. No pending frame survives a role change.
 if reading!=null:_finish_read(true)
 if world.ended:return
 var kind=packet.type
 if kind=="battle_roster":
  _sync_reinforcements()
  return
 if kind=="battle_authority":
  received_sequence=-1;snapshot_receiver.reset();targets.clear()
  snapshot_encoder.reset();owner_encoder.reset()
  if LobbyClient.udp!=null:LobbyClient.udp.reset_stream(1)
  owner_decoders.clear();input_sequences.clear();input_times.clear()
  pending.clear();events.clear();owners.initialized=false;owners.outbox.clear()
  authority=int(packet.authority)==LobbyClient.peer_id
  world.is_authority=authority
  if authority:_enable_authority()
  return
 if kind=="battle_takeover":
  var checkpoint:=Codec.unpack(packet.snapshot)
  if not Codec.expand_salvos(checkpoint):return
  if not checkpoint.is_empty():
   received_sequence=-1
   apply_snapshot(checkpoint)
   snapshot_serial=maxi(snapshot_serial,int(checkpoint.get("seq",0)))
  authority=true;world.is_authority=true;world.suspended=phase!="playing"
  _restore_simulation(checkpoint)
  _sync_reinforcements()
  _enable_authority()
  for peer in packet.get("departed",[]):release_peer(int(peer))
  return
 if kind=="battle_peer_left":release_peer(int(packet.peer));return
 if kind=="battle_peer_returned":restore_peer(int(packet.peer));return
 if kind=="battle_go":
  if phase=="loading":phase="overview"
  return
 if kind=="battle_snapshot" and not authority and phase=="playing" and LobbyClient.udp!=null and LobbyClient.udp.streams.get(1,{}).get("delta_v3",false) and Codec.valid_payload(packet.get("data")):
  snapshot_bytes=packet.data.size() if packet.data is PackedByteArray else packet.data.length()
  reading=SnapshotRead.new()
  reading.battle_id=int(packet.battle_id)
  reading.started=Time.get_ticks_usec()
  reading.task=WorkerThreadPool.add_task(reading.decode.bind(snapshot_receiver,packet.data,LobbyClient.udp.compact_view(1)),true,"Receive combat snapshot")
  return
 var data=Codec.unpack(packet.get("data",""))
 if data.is_empty():return
 if kind=="battle_events":
  apply_events(data.get("events",[]))
  if not authority and data.get("result") is Dictionary:_receive_result(data.result)
  return
 if kind=="battle_snapshot" and not authority:
  snapshot_bytes=packet.data.size() if packet.data is PackedByteArray else packet.data.length()
  var decoded:Dictionary=LobbyClient.udp.decode_snapshot(1,packet.battle_id,snapshot_receiver,data) if LobbyClient.udp!=null else snapshot_receiver.decode(data,not data.has("full"))
  if not decoded.is_empty():apply_snapshot(decoded)
 elif authority and kind=="battle_input":
  LobbyClient.rtc_interest.view(int(packet.get("peer",0)),data.get("view"))
  var peer=int(packet.get("peer",0));var actor=actor_for(peer)
  if actor==null or phase!="playing" or not data.get("command") is Dictionary or not data.get("seq") is int:return
  var seq=int(data.get("seq",0))
  if seq<=int(input_sequences.get(peer,-1)):return
  input_sequences[peer]=seq;input_times[peer]=Time.get_ticks_msec()
  if world.operation!=null and actor.actor_id in world.operation.state.evacuated:return
  if world.strategic!=null:world.StrategicSync.receive_input(world,actor,data.command)
  var return_transition:bool=actor.cargo==null and (data.command.has("return_destination") or data.command.has("pilot"))
  if return_transition:world.transport.submit_command(actor.actor_id,data.command)
  if data.get("owner_delta") is Dictionary:
   if not owner_decoders.has(peer):owner_decoders[peer]=OwnerDelta.new()
   var state:Dictionary=owner_decoders[peer].decode(data.owner_delta)
   if not state.is_empty() and not actor.awaiting_deployment and not return_transition:owners.accept(actor,state)
  elif data.get("owner") is Dictionary:
   if not actor.awaiting_deployment and not return_transition:owners.accept(actor,data.owner)
  elif not return_transition:world.transport.submit_command(actor.actor_id,data.command)
  if not return_transition and data.command.get("interact")==true and (data.get("owner_delta") is Dictionary or data.get("owner") is Dictionary):
   world.interact(actor)
  if owners.remote(actor):world.engineering.receive(actor,data.command)
 elif authority and kind=="battle_deploy":
  var peer=int(packet.get("peer",0));var actor=actor_for(peer)
  if actor==null or not (data.get("slot") is int) or not (data.get("base") is int):return
  var slot=int(data.slot)
  if _deployment_config(peer,slot).is_empty():return
  if phase in ["loading","countdown"]:selections[peer]=data;return
  if phase!="playing" or float(slot_ready[peer][slot])>world.elapsed:return
  if world.economy.at_base(actor.actor_id) and actor.awaiting_deployment:
   spawn(actor,data)
   return
  if actor.hp>0 or actor.respawn_remaining>0:return
  var transition:Dictionary=actor.model.presentation.get("deathTransition",{})
  var delay=float(actor.model.presentation.get("deathDelay",2))+float(transition.get("duration",0))/1.25+float(transition.get("hold",0))+float(transition.get("fade",0))/1.25+11.0
  if actor.death_age<delay:return
  spawn(actor,data)
func _deployment_config(peer:int,slot:int) -> Dictionary:
 var member:Dictionary=member_for(peer)
 if member.is_empty() or slot<0 or slot>=slot_ready.get(peer,[]).size():return {}
 var roster:Dictionary=world.deployment_roster(member.formation,int(member.team),true)
 if slot>=roster.entries.size() or not roster.entries[slot].allowed:return {}
 var actor=actor_for(peer)
 if actor==null or not world.economy.affordable(actor.actor_id,slot,roster.entries[slot].cost):return {}
 return roster.configs[slot]

func spawn(actor,selection:Dictionary):
 if world.ended or world.reinforcements.has(actor.actor_id):return
 var slot=int(selection.slot)
 if _deployment_config(actor.owner_peer,slot).is_empty():return
 var choices:Array=world.deployment_choices(actor.team)
 if world.operation!=null:
  if actor.actor_id in world.operation.state.evacuated or slot in world.operation.state.lost.get(actor.actor_id,[]):return
  if phase in ["loading","countdown"] or actor.actor_id in world.operation.state.rally:choices=[world.operation.entrance()]
 if choices.is_empty():return
 var index=clampi(int(selection.base),0,choices.size()-1)
 if not str(selection.get("spawn_id", "")).is_empty():
  index=choices.find_custom(func(point):return str(point.id)==str(selection.spawn_id))
  if index<0:return
 if phase=="playing" and world.launch_reinforcement(actor,choices[index],slot):return
 complete_spawn(actor,slot,world.deployment_position(actor.team,actor.spawn_index,choices[index]))
 if phase=="countdown" and not actor.awaiting_deployment:
  actor.facing=actor.Entry.initial_facing(Session.city,actor.team,str(choices[index].id),actor.position)

func complete_spawn(actor,slot:int,landing:Vector2):
 var config:=_deployment_config(actor.owner_peer,slot)
 if config.is_empty() or not world.economy.deploy(actor.actor_id,slot,Session.loadout_cost(config)):return
 if world.operation!=null:world.operation.state.active[actor.actor_id]=slot
 owners.spawned(actor)
 world.commands.erase(actor.actor_id)
 world.pilots.clear_sortie(world,actor)
 actor.configure(config);active_slots[actor.owner_peer]=slot
 actor.position=landing
 world.city.allow_roof_exit(actor);actor.path=PackedVector2Array();actor.order_move=Vector2.ZERO;actor.order_fire=false
 actor.set_deployment_pending(false)
 actor.entry_remaining=actor.Entry.DROP+actor.Entry.SETTLE;actor.reset_physics_interpolation()
 if actor==world.player:world.camera.position=actor.position;world.camera.reset_smoothing()
func record_repair(actor,deadline:float):
 if not authority:return
 var peer:int=actor.owner_peer
 if peer<=0 and world.economy.accounts.has(actor.actor_id):
  var previous=released_peers.find_key(actor.actor_id)
  if previous!=null:peer=int(previous)
 if peer>0 and active_slots.has(peer):
  slot_ready[peer][int(active_slots[peer])]=deadline
func record_death(actor,attacker):
 if not authority:return
 owners.consequences(actor,"death")
 record_repair(actor,world.repair_deadline(actor))
 events.append(["death",actor.actor_id,attacker.actor_id if is_instance_valid(attacker) else -1,actor.defeat_weapon.duplicate(),owners.epoch(actor)])
func record_event(actor,event:String,details:Dictionary):
 if not authority:return
 owners.consequences(actor,event)
 if event in ["footstep","boost"] or (events.size()>=256 and not details.has("score")):return
 if not is_instance_valid(actor):return
 var detail=details.duplicate();detail.erase("weapon")
 events.append(["event",actor.actor_id,event,Codec.clean(detail)])
func _flush_critical_events()->void:
 if events.is_empty():return
 var reliable:Array=[]
 var visual:Array=[]
 for event in events:
  if preload("res://scripts/network/battle_events.gd").critical(event):reliable.append(event)
  else:visual.append(event)
 if reliable.is_empty():return
 LobbyClient.battle_send("battle_events",{"events":reliable})
 events=visual

# The owner state already includes movement, aim, ammo and weapon actions.
# Only send commands separately if the host actually executes them.
func input_packet(command_data: Dictionary, view: Rect2, may_defer:=false) -> Dictionary:
 var packet := {"seq":sequence,"command":command_data,"view":view}
 if not owners.initialized or phase!="playing":return packet
 var item=world.player.cargo
 if item!=null and item.local_hold>=0 and item.action=="":
  # Resend even after button-up until the host acknowledges a completed hold.
  packet.command=command_data.duplicate()
  packet.command.device_arm=[item.actor_id,item.arm_epoch,roundi(item.local_hold*1000.0)]
 var state:Dictionary=owners.capture(world.player)
 var full:bool=sequence%10==0
 if compact_inputs:
  if not (command_data.has("pilot") or command_data.has("return_destination") or command_data.has("build_kind") or command_data.has("support_point") or command_data.get("interact",false) or world.player.cargo!=null):
   var controls:Dictionary={}
   if command_data.get("fire",false):
    controls["fire"]=true
    if world.engineering.equipped(world.player) and command_data.has("target"):controls["target"]=command_data.target
   if command_data.get("secondary",false):controls["secondary"]=true
   if command_data.get("drop_device",false):controls["drop_device"]=true
   packet.command=controls
  # The relay retains the last subscription. Keep a full refresh on every
  # tenth sample, on zoom changes, and within the warm view's 20 px buffer.
  if full or owner_encoder.previous.is_empty() or view.size!=last_view.size or view.position.distance_squared_to(last_view.position)>256.0:
   last_view=view
  else:
   packet.erase("view")
  if may_defer and not packet.has("view") and packet.command.is_empty() and owner_encoder.idle(state):
   return {}
  packet.owner_delta=owner_encoder.encode_input(state,sequence,full)
 else:
  packet.owner_delta=owner_encoder.encode(state,sequence,full)
 return packet

func _physics_process(delta:float):
 if reading!=null:_finish_read(false)
 var encoded:PackedByteArray=snapshot_encoder.poll_bytes()
 if authority and not encoded.is_empty() and not LobbyClient.battle.is_empty():
  if LobbyClient.udp!=null:LobbyClient.udp.send_packet(1,{"type":"battle_snapshot","battle_id":LobbyClient.battle.id,"data":encoded},false)
  elif LobbyClient.rtc!=null:LobbyClient.rtc.send_packet(0,{"type":"battle_checkpoint","battle_id":LobbyClient.battle.id,"data":Marshalls.raw_to_base64(encoded)})
  snapshot_bytes=encoded.size()
 if LobbyClient.state=="reconnecting":return
 if LobbyClient.battle.is_empty() or (world.ended and LobbyClient.battle.get("individual_results",false)):return
 input_clock+=delta
 if input_clock>=0.05 and (authority or (LobbyClient.udp!=null and LobbyClient.udp.ready())):
  input_clock=0
  if authority and LobbyClient.udp!=null and LobbyClient.udp.ready():_flush_critical_events()
  if not pending.is_empty() or not authority:
   sequence+=1
   if authority:
    var actor=world.player
    if actor.owner_peer==LobbyClient.peer_id and phase=="playing":
     world.transport.submit_command(actor.actor_id,pending);input_times[actor.owner_peer]=Time.get_ticks_msec()
   else:
    var size:Vector2=world.get_viewport_rect().size/world.camera.zoom
    var packet:=input_packet(pending,Rect2(world.camera.position+world.camera.offset-size/2,size),not deferred_idle)
    deferred_idle=packet.is_empty()
    if deferred_idle:
     sequence-=1
    else:
     LobbyClient.battle_send("battle_input",packet);owners.outbox.clear()
   pending={}
 if not authority:return
 if phase=="overview":
  # The same host clock is sent with every snapshot, including late joins and takeovers.
  intro_age+=delta
  if intro_age>=OVERVIEW_DURATION:
   intro_age=0.0
   phase="countdown"
 elif phase=="countdown":
  countdown=maxf(0,countdown-delta)
  if countdown<=0:
   for actor in world.actors:
    if actor.owner_peer>0:spawn(actor,selections[actor.owner_peer])
    else:
     actor.position=actor.initial_position;actor.set_deployment_pending(false)
     actor.entry_remaining=actor.Entry.DROP+actor.Entry.SETTLE
   if world.operation!=null:
    for actor in world.actors:
     if actor.team==1 and actor.spawn_index>=10:actor.set_deployment_pending(true)
   for actor in world.actors:actor.invulnerable=0
   phase="deployment";intro_age=0;entry_landed=false;world.suspended=true
 elif phase=="deployment":
  intro_age+=delta
  world.propulsion_fx.step(delta);world.environment_fx.step(delta)
  var drop_age:float=world.player.Entry.drop_age(intro_age)
  for actor in world.actors:
   actor.entry_remaining=maxf(0,actor.Entry.DROP-drop_age)
   actor.Entry.present(actor,drop_age,90,delta)
  if not entry_landed and drop_age>=world.player.Entry.DROP:
   entry_landed=true
   for actor in world.actors:actor.feedback.emit(actor,"landing",{"height":89.0})
  if intro_age>=world.player.Entry.INTRO:
   for actor in world.actors:actor.Entry.reset(actor);actor.entry_remaining=0;actor.invulnerable=0
   phase="playing";world.suspended=false
 for actor in world.actors:
  if actor.owner_peer>0 and Time.get_ticks_msec()-int(input_times.get(actor.owner_peer,0))>350:
   world._apply_command(actor,{})
 snapshot_clock+=delta
 var interval:=0.05
 if phase=="finished":interval=1.0
 elif phase=="playing" and LobbyClient.udp!=null:
  var transport=LobbyClient.udp
  if transport.uplink!=null and playing_link!=transport.uplink:
   # The tiny, mostly static deployment stream cannot measure the capacity
   # needed by a moving world. A lost intro burst must not leave a host
   # pacing combat at the intro's byte rate. Retain measured RTT and loss.
   playing_link=transport.uplink
   playing_link.limit=0.0
   playing_link.congestion=0
   playing_link.healthy=0
   playing_link.mean_size=0.0
  interval=transport.state_interval()
 if snapshot_clock>=interval and not snapshot_encoder.busy() and LobbyClient.udp!=null and LobbyClient.udp.ready() and LobbyClient.udp.can_upload(snapshot_encoder) and (LobbyClient.wire==null or LobbyClient.wire.outgoing.size()<=65536):
  snapshot_clock=clampf(snapshot_clock-interval,0.0,delta*0.99)
  _flush_critical_events()
  var snapshot=make_snapshot(true)
  snapshot_count+=1
  LobbyClient.udp.submit_snapshot(1,LobbyClient.battle.id,snapshot_encoder,snapshot)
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
 var result:Array=[]
 var previous:Dictionary={}
 var frozen:Dictionary={}
 for job in jobs:
  var payload:Dictionary=job.payload
  if result.is_empty() or not is_same(previous,payload):
   previous=payload
   frozen=payload.duplicate(true)
   frozen.erase("guidance_target")
  var target=payload.get("guidance_target")
  var queued:Dictionary=job.duplicate()
  queued.payload=frozen
  queued["guidance_id"]=target.actor_id if is_instance_valid(target) else -1
  result.append(queued)
 return result
# Published packets own their data. Between ticks a loadout or melee
# payload is usually unchanged. Compare against the detached copy so that
# in-place changes (form switches, melee hit IDs) still invalidate it.
# Only the read-only transport path shares these copies; direct callers
# receive an independent snapshot for editing and takeover.
var _kits_by_actor := {}
var _strikes_by_actor := {}

static func _frozen(cache: Dictionary, slot: int, source: Dictionary) -> Dictionary:
 var previous = cache.get(slot)
 if previous != null and previous == source: return previous
 var saved := source.duplicate(true)
 cache[slot] = saved
 return saved

func make_snapshot(for_transport := false) -> Dictionary:
 snapshot_serial+=1
 var actors:Array=[]
 var owner_actions:Dictionary={}
 var fields:Dictionary={}
 var authority_actions:Dictionary={}
 var artillery:Dictionary={}
 var active_owners:Array=[]
 var supplying:Array=[]
 var include_engineering:bool=world.engineering.serial>world.engineering.FIRST_ID or not world.engineering.jobs.is_empty()
 for a:WarCombatActor in world.actors:
  if not include_engineering and a.arsenal.resource_slot>=0:include_engineering=world.engineering.equipped(a)
  active_owners.append(a.owner_peer)
  if a.supplying:supplying.append(a.actor_id)
  if a.arsenal.artillery_slot>=0:artillery[a.actor_id]=[a.arsenal.artillery_slot,a.arsenal.artillery_age]
  if a.owner_peer>0:owners.refresh_consequences(a)
  # Finished attacks retain their local payload for reuse/debugging, but cannot resume.
  var melee_payload:Dictionary={}
  if a.arsenal.melee_active():
   melee_payload=_frozen(_strikes_by_actor,a.actor_id,a.arsenal.melee_payload) if for_transport else a.arsenal.melee_payload.duplicate(true)
  elif for_transport and not _strikes_by_actor.is_empty():
   _strikes_by_actor.erase(a.actor_id)
  var loadout:=_frozen(_kits_by_actor,a.actor_id,a.config) if for_transport else a.config.duplicate(true)
  authority_actions[a.actor_id]={"jobs":[] if not a.arsenal.has_pending() else recovery_jobs(a.arsenal.jobs),"payload":melee_payload,"target":a.arsenal.channel_target,"motor":[a.motor.boost_age,a.motor.boost_held,a.motor.boost_initial_speed,a.motor.boost_cooldown,a.motor.foot_clock],"clash_ready":a.clash_ready,"health":[a.health.dp_delay,a.health.burn_tick,a.health.protection,a.health.knocked_down],"burn_weapon":{} if a.health.burn_weapon.is_empty() else a.health.burn_weapon.duplicate(true),"burn_owner":a.health.burn_owner.actor_id if is_instance_valid(a.health.burn_owner) else -1,"environment":[a.knockback,a.vertical_speed,a.landing_peak,a.fire_held]}
  if a.owner_peer>0:
   owner_actions[a.actor_id]={"payload":melee_payload,"target":a.arsenal.channel_target}
   if a.emergency_return_remaining>=0:owner_actions[a.actor_id].recall=a.emergency_return_destination
  if a.owner_peer>0 and a.exit_remaining>0:
   owner_actions[a.actor_id].exit_walk=[a.exit_target,a.exit_remaining]
  if a.health.field!=null:fields[a.actor_id]=a.health.field.charge
  actors.append([a.actor_id,a.position,loadout,Schema.actor_values(a),Schema.arsenal_values(a.arsenal),Schema.visual_values(a.visual),Schema.ability_values(a.abilities),a.abilities.active.get("id",""),a.health.knocked_down,a.motor.boost_age])

 var shots:Array=[]
 var live_owner_shots:Dictionary={}
 var render_weapons:Dictionary={}
 for p:Flights.Shot in world.projectiles:
  var event_id:int=int(p.weapon.get("owner_event",-1))
  if event_id>=0:
   if not live_owner_shots.has(p.owner.actor_id):live_owner_shots[p.owner.actor_id]=[]
   if not event_id in live_owner_shots[p.owner.actor_id]:live_owner_shots[p.owner.actor_id].append(event_id)
  var render_key:int=p.network_key
  if render_key<0:
   render_key=hash([p.id,p.weapon.projectile,p.weapon.get("mortar",{}),p.weapon.get("damageComponents",{}),p.weapon.get("tuning",{}),p.weapon.get("nativePayload",{}),p.weapon.get("wire_barrel",0),p.weapon.has("module_child")])
   p.network_key=render_key
  if not render_weapons.has(render_key):
   if p.network_spec.is_empty():
    var render_weapon:Dictionary=p.weapon.duplicate()
    render_weapon.erase("guidance_target");render_weapon.erase("hit_ids");render_weapon.erase("owner_event")
    p.network_spec=render_weapon.duplicate(true)
   render_weapons[render_key]=p.network_spec
  var extra={"owner_event":p.weapon.get("owner_event",-1),"remaining":p.remaining,"hp":p.hp,"start":p.start,"initial_elevation":p.initial_elevation,"target":p.target.actor_id if is_instance_valid(p.target) else -1,"bomb_height":p.bomb_height}
  # Spread changes the projectile direction, but the beam starts on the barrel.
  if p.bolt_tint.a>0:
   extra.bolt_origin=p.bolt_origin
   extra.bolt_tint=p.bolt_tint
   if p.bolt_heavy:extra.bolt_heavy=true
  shots.append([p.owner.actor_id,p.id,p.position,p.direction,p.speed,p.age,p.life,p.elevation,p.ground,p.destination,p.flight,render_key,extra])
 var flames:Array=[]
 for flame in world.projectile_system.flames:flames.append([flame.owner.actor_id,flame.weapon.id,flame.age,flame.position,flame.direction])
 var tethers:Array=[]
 for tether in world.projectile_system.tethers:
  var row=[tether.owner.actor_id,tether.weapon.id,tether.age,tether.angle]
  if tether.has("launch"):row.append_array([tether.launch,tether.limit])
  tethers.append(row)
 var headquarters:Dictionary={}
 var dead_buildings:Array=[]
 for key in world.city.buildings:
  var building:Dictionary=world.city.buildings[key]
  if building.headquarters or building.has("base_depot") or (building.has("parent_hq") and (building.hp<building.max_hp or building.get("repaired",false))):headquarters[key]=building.hp
  if building.hp<=0:dead_buildings.append(key)
 # Formation loadouts are immutable after creation; only ready timers and active slot vary.
 var formations:Dictionary={}
 for id in world.ai_formations:
  var formation:Dictionary=world.ai_formations[id]
  formations[id]={"slots":formation.slots,"ready":formation.ready.duplicate(),"active":formation.active}
 # Public per-player counters survive interest filtering. Send only changed rows in delta packets.
 var standings := {}
 for id in world.match_stats:
  var row:Dictionary=world.match_stats[id]
  standings[id]=[row.points,row.kills,row.assists,row.deaths]
 var packet={"input_layout":1,"radar_contacts":world.radar.scan(world),"budgets":world.economy.accounts.duplicate(true),"tactical_points":world.economy.tactical_points.duplicate(),"standings":standings,"parked_drivers":world.pilots.drivers.duplicate(),"pilot_state":world.pilots.snapshot(),"mission":world.operation.state.duplicate(true) if world.operation!=null else {},"authority_state":{"ai_orders":world.ai.orders.snapshot(),"actions":authority_actions,"formations":formations,"stats":world.match_stats.duplicate(true),"contributors":world.damage_contributors.duplicate(true),"hq_contributions":world.hq_contributions.duplicate(true),"hq_rewards_paid":world.hq_rewards_paid.duplicate(true),"hq_gauge_fraction":world.hq_gauge_fraction.duplicate(),"threats":world.base_threat_until.duplicate(true),"supply":world.supply_idle.duplicate(true),"seen_events":owners.seen_events.duplicate()},"headquarters":headquarters,"live_owner_shots":live_owner_shots,"owner_event_ack":owners.seen_events.duplicate(true),"active_owners":active_owners,"released_peers":released_peers.duplicate(true),"owner_actions":owner_actions,"owner_epochs":owners.epochs.duplicate(true),"owner_revisions":owners.revisions.duplicate(true),"artillery":artillery,"reinforcements":world.reinforcements.duplicate(true),"selections":selections.duplicate(true),"intro_age":intro_age,"supplying":supplying,"render_weapons":render_weapons,"flames":flames,"ai_updates":world.ai_updates,"tethers":tethers,"seq":snapshot_serial,"phase":phase,"countdown":countdown,"time":world.elapsed,"remaining":world.remaining,"score":world.score.duplicate(true),"gauge":world.gauge.duplicate(true),"points":world.control_points.duplicate(true),"actors":actors,"shots":shots,"events":events.duplicate(true),"buildings":dead_buildings,"ready":slot_ready.duplicate(true),"active":active_slots.duplicate(true),"result":Session.last_result.duplicate(true) if world.ended else {}}
 if world.breakthrough!=null:packet.advance=world.breakthrough.snapshot()
 if not fields.is_empty():packet.i_fields=fields
 var modules=world.projectile_system.modules
 if not modules.groups.is_empty() or not modules.fields.zones.is_empty():packet.weapon_modules=modules.snapshot()
 if include_engineering:packet.engineering=world.engineering.snapshot()
 if world.strategic!=null:packet.strategic=world.StrategicSync.snapshot(world.strategic)
 return packet
func _resolve_target(id:int):
 if id < -1 and world.strategic!=null:return world.strategic.find_device(id)
 return world.actors[id] if id>=0 and id<world.actors.size() else null

func apply_snapshot(data:Dictionary):
 if not data.get("actors") is Array or not data.get("seq") is int:return
 if int(data.seq)<=received_sequence:return
 var accepts_compact:bool=data.get("input_layout",0)==1
 if compact_inputs!=accepts_compact:
  owner_encoder.reset()
  compact_inputs=accepts_compact
 if data.has("parked_drivers") and not world.pilots.sync_drivers(world,data.parked_drivers):return
 if data.actors.size()>world.actors.size():return
 world.pilots.sync_state(world,data.get("pilot_state",{}))
 for row in data.actors:
  if not row is Array or row.size()!=10 or not row[1] is Vector2 or not row[2] is Dictionary or not row[3] is Array or row[3].size()!=ACTOR_FIELDS.size():return
 if world.strategic!=null and data.has("strategic"):world.StrategicSync.apply(world.strategic,data.strategic)
 var melee_saved:Dictionary=melee.before_snapshot(data)
 var sequence_gap:=int(data.seq)-received_sequence
 var sample_dt:=float(data.time)-last_sample_time
 last_sample_time=float(data.time)
 if received_sequence>=0 and sequence_gap==1:
  blend_time=clampf(sample_dt,0.05,0.13334)
 # Measure cadence here, without a ping packet. Limit prediction to a
 # fraction of one snapshot, attack quickly and release jitter slowly.
 if received_sequence<0 or phase!="playing" or sample_dt<=0.0 or sample_dt>0.25:
  jitter_margin=0.0
 else:
  var late:=maxf(absf(target_age-sample_dt)-0.012, sample_dt-blend_time)
  var extra:=clampf(late,0.0,0.038)
  jitter_margin=lerpf(jitter_margin,extra,0.55 if extra>jitter_margin else 0.10)
 received_sequence=int(data.seq);target_age=0;remote_ai_updates=int(data.get("ai_updates",0))
 interest_ids.clear()
 for id in data.get("interest",range(world.actors.size())):interest_ids[int(id)]=true
 var incoming_phase:=str(data.get("phase","loading"))
 # A loading snapshot can arrive after the reliable battle_go notification.
 if phase!="overview" or incoming_phase!="loading":
  phase=incoming_phase
  intro_age=float(data.get("intro_age",0))
 countdown=float(data.get("countdown",10))
 if world.operation!=null and data.get("mission") is Dictionary:world.operation.state=data.mission.duplicate(true)
 selections=data.get("selections",{})
 world.reinforcements=data.get("reinforcements",{})
 world.suspended=phase in ["loading","overview","countdown","deployment"]
 world.elapsed=float(data.time);world.remaining=float(data.remaining);world.score.assign(data.score);world.gauge.assign(data.gauge)
 if world.breakthrough!=null and data.has("advance"):world.breakthrough.restore(data.advance)
 world.control_points.assign(data.points);slot_ready=data.ready;active_slots=data.active
 if data.get("budgets") is Dictionary:world.economy.accounts=data.budgets.duplicate(true)
 if data.get("tactical_points") is Array:world.economy.tactical_points.assign(data.tactical_points)
 if data.get("standings") is Dictionary:
  for id in data.standings:
   var counters=data.standings[id]
   if not id is int or id<0 or id>=world.actors.size() or not counters is Array or counters.size()!=4:continue
   var row:Dictionary=world.stats_for(world.actors[id])
   row.points=float(counters[0]);row.kills=int(counters[1]);row.assists=int(counters[2]);row.deaths=int(counters[3])
 var active_owners:Array=data.get("active_owners",[])
 for index in range(mini(active_owners.size(),world.actors.size())):
  var actor=world.actors[index];actor.owner_peer=int(active_owners[index]);actor.is_player=actor==world.player
 released_peers=data.get("released_peers",{})
 for peer_key in released_peers:
  var released_actor=world.actors[int(released_peers[peer_key])]
  if not world.ai_formations.has(released_actor.actor_id):
   world.ai_formations[released_actor.actor_id]={"slots":world.ai.make_formation(released_actor.team,released_actor.spawn_index),"ready":[world.elapsed,world.elapsed,world.elapsed,world.elapsed],"active":0}
 world.city.coverage.queue_redraw()
 const NO_MAP := {}
 const NONE := []
 var supplied:Array=data.get("supplying",NONE)
 var epochs:Dictionary=data.get("owner_epochs",NO_MAP)
 var revisions:Dictionary=data.get("owner_revisions",NO_MAP)
 var owner_updates:Dictionary=data.get("owner_actions",NO_MAP)
 var mortars:Dictionary=data.get("artillery",NO_MAP)
 for row in data.actors:
  var id=int(row[0])
  if id<0 or id>=world.actors.size():continue
  var a:WarCombatActor=world.actors[id]
  a.supplying=id in supplied
  var owned:bool=owners.local(a)
  var incoming_epoch:int=int(epochs.get(id,0))
  var incoming_revision:int=int(revisions.get(id,0))
  var new_life:bool=incoming_epoch!=owners.epoch(a)
  var extracted:bool=world.operation!=null and id in world.operation.state.evacuated
  var same_life:bool=not extracted and owned and owners.initialized and not new_life and phase=="playing" and a.hp>0
  var local_position:Vector2=a.position
  var local_velocity:Vector2=a.velocity
  var local_heading:float=a.facing
  var free_turn:bool=same_life and a.boosting and a.clash.is_empty() and a.tackle_remaining<=0 and a.arsenal.special_stage.is_empty() and a.emergency_return_remaining<0
  var local_roll:float=a.abilities.evasion
  var local_roll_heat:float=a.boost_heat
  var local_roll_exhausted:bool=a.boost_exhausted
  var local_return_remaining:float=a.emergency_return_remaining
  var local_return_pending:bool=a.awaiting_deployment
  var was_entering:bool=a.entry_remaining>0
  var local_motor:Array=values(a.motor,owners.MOTOR) if same_life else NONE
  var preserve:bool=same_life and incoming_revision==owners.revision(a) and a.broken_parts==row[3][parts_field]
  var stage:String=row[2].get("authored_form","")
  var previous_stage:String=a.config.get("authored_form","")
  # Do not apply the abandoned hull's damage or slot arrays to a predicted
  # craft. A new life, authoritative damage correction or death still wins.
  if same_life and previous_stage=="ejection" and stage!="ejection" and incoming_revision==owners.revision(a) and row[3][hp_field]>0:continue
  if stage in ["armor_purge","ejection"] and stage!=previous_stage:
   preserve=false
   if not new_life and targets.has(id) and a.hp>0 and a.visible and not a.silhouette and world.part_debris!=null:
    world.part_debris.shed_armor(a,stage=="ejection")
  # A predicted victory may be contested even without a new damage revision.
  # Never restore a local attack over the authoritative press phase.
  if preserve and (not a.clash.is_empty() or (row[3][clash_field] is Dictionary and not row[3][clash_field].is_empty())):preserve=false
  # Decide before applying any rig changes. Restoring the locally predicted
  # timers alone cannot undo a stale snapshot rebuilding the previous model.
  if preserve and (row[3][hp_field]<=0 or local_return_remaining>=0 or row[3][recall_field]>=0 or world.economy.at_base(id) or (not was_entering and not row[3][pending_field] and row[3][entry_field]>0)):preserve=false
  var saved:Dictionary=owners.save_local(a) if preserve else NO_MAP
  owners.epochs[id]=incoming_epoch;owners.revisions[id]=incoming_revision
  var was_dead:bool=a.hp<=0
  var was_on_foot:bool=new_life and not was_dead and a.on_foot()
  # A deployment epoch is a complete initialization even for an identical loadout.
  # Never keep a previous life/system's cached motor, weapon or animation state.
  if new_life or (a.config!=row[2] and not preserve):a.configure(row[2])
  if not preserve:a.abilities.replicate_system(str(row[7]))
  # Capture newly lost layers before the authoritative pose hides them.
  # Repeated snapshots, late joins and parked-machine transfers never replay debris.
  var changed_parts:bool=a.broken_parts!=row[3][parts_field]
  var lost_shield:bool=a.shield_hp>0 and row[3][shield_field]<=0
  var present_loss:bool=not new_life and targets.has(id) and not a.exploded and not a.awaiting_deployment
  if present_loss and (changed_parts or lost_shield):
   var incoming:Dictionary=row[3][parts_field]
   for part in incoming:
    if not a.broken_parts.has(part):a.parts.scatter(a,part)
  apply_row(a,row)
  var owner_update:Dictionary=owner_updates.get(id,NO_MAP)
  if a.health.field!=null and data.get("i_fields",NO_MAP).has(id):a.health.field.set_charge(float(data.i_fields[id]))
  a.emergency_return_destination=str(owner_update.get("recall",""))
  if a.emergency_return_remaining>=0:a.emergency_return_facing=a.facing
  if a.emergency_return_remaining>=0 or local_return_remaining>=0:preserve=false
  if same_life and world.economy.at_base(id):
   same_life=false;preserve=false
  if same_life and owned and not was_entering and not a.awaiting_deployment and a.entry_remaining>0:
   # This drop keeps ammo and HP, but its position and entry pose belong to the server.
   same_life=false;preserve=false
   world.camera.position=row[1];world.camera.reset_smoothing()
  if same_life:
   if not preserve and local_roll>0 and a.hp>0 and a.abilities.evade_until>a.sim_time:
    a.abilities.evasion=local_roll
    a.boost_heat=local_roll_heat;a.boost_exhausted=local_roll_exhausted
   if local_return_remaining>=0 and a.emergency_return_remaining>=0:
    a.emergency_return_remaining=minf(local_return_remaining,a.emergency_return_remaining)
  a.arsenal.artillery_slot=-1;a.arsenal.artillery_age=0
  var mortar=mortars.get(id,NONE)
  if mortar is Array and mortar.size()==2 and (mortar[0] is int) and (mortar[1] is float or mortar[1] is int):
   if mortar[0]>=0 and mortar[0]<a.model.weapons.size() and a.weapon_data(mortar[0]).has("mortar") and is_finite(float(mortar[1])):
    a.arsenal.artillery_slot=mortar[0];a.arsenal.artillery_age=maxf(0,float(mortar[1]))
  var locks:=a.arsenal.lock_targets.duplicate()
  for i in locks.size():
   var target_id:=int(locks[i])
   locks[i]=_resolve_target(target_id)
  a.arsenal.lock_targets=locks
  if not a.clash.is_empty():
   var record:Dictionary=a.clash.record
   if int(record.a)<0 or int(record.a)>=world.actors.size() or int(record.b)<0 or int(record.b)>=world.actors.size():a.clash={}
   else:record.a=world.actors[int(record.a)];record.b=world.actors[int(record.b)]
  a.health.knocked_down=row[8];a.motor.boost_age=row[9]
  if not same_life and (new_life or not targets.has(id) or was_dead and a.hp>0 or a.position.distance_squared_to(row[1])>160000):
   a.position=row[1];a.reset_physics_interpolation()
  if a.on_foot() and (new_life or not owned):
   var walk:Array=owner_update.get("exit_walk",NONE)
   a.exit_remaining=maxf(0.0,a.EXIT_WALK_TIME-a.visual.clock) if not owned else 0.0
   if walk.size()==2 and walk[0] is Vector2 and walk[0].is_finite():
    a.exit_target=walk[0]
    a.exit_remaining=clampf(float(walk[1]),0.0,a.EXIT_WALK_TIME)
   a.update_exit_visual()
  if new_life and not a.awaiting_deployment and a.hp>0:
   if a.parked_by>=0 or (was_on_foot and not a.on_foot() and a.entry_remaining<=0):
    world.pilots.present(world,a,a.parked_by<0)
  var sample:Dictionary=targets.get(id,{})
  var hint:=Vector2.ZERO
  if phase=="playing" and not owned and not new_life and not was_dead and sample.get("seq",-1)==received_sequence-sequence_gap:
   if can_lead(a) and sample.has("to") and sample_dt>0 and sample_dt<=0.25:
    hint=motion_hint(a.velocity,row[1]-sample.to,sample_dt,jitter_margin)
  var previous_lead:Vector2=a.visual.replica_lead
  clear_lead(a)
  sample.from=a.position
  sample.to=row[1]
  sample.seq=received_sequence
  sample.lead=hint
  sample.previous=previous_lead if hint!=Vector2.ZERO else Vector2.ZERO
  targets[id]=sample
  if preserve and a.hp>0:
   owners.restore_local(a,saved)
  elif owned:
   if not same_life:a.position=row[1];a.reset_physics_interpolation()
   if new_life:
    owners.outbox.clear()
    pending.clear()
    world.commands.erase(id)
   a.arsenal.clear_pending();a.arsenal.primary_held=false
   var action:Dictionary=owner_update
   a.arsenal.melee_payload=action.get("payload",{})
   a.arsenal.channel_target=action.get("target",a.position)
  if same_life:
   # Combat revisions interrupt actions, not owner-controlled motion.
   a.position=local_position;a.velocity=local_velocity
   # A damage revision can be older than the last few local aim inputs.
   if free_turn and a.hp>0 and a.clash.is_empty() and a.tackle_remaining<=0 and a.arsenal.special_stage.is_empty() and a.emergency_return_remaining<0 and not a.arsenal.channeling():
    a.facing=local_heading
   if owned and not a.awaiting_deployment and local_return_pending and local_position.x < -9000:a.position=row[1]
   assign_values(a.motor,owners.MOTOR,local_motor)
  if owned:
   # Reconnecting to the same life keeps replay protection. A newly loaded
   # scene must continue after the host's last acknowledged event number.
   owners.local_events=maxi(owners.local_events,int(data.get("owner_event_ack",NO_MAP).get(id,0)))
   owners.initialized=true
   if a.stun_remaining>0:
    a.visual.state_clip="Common_Stagger" if a.health.knocked_down else "Common_Daze"
   elif a.visual.state_clip in ["Common_Daze","Common_Stagger","Common_Stun"]:
    a.visual.state_clip="";a.visual.reset_idle()
  a.awaiting_deployment=a.awaiting_deployment or phase in ["loading","overview","countdown"]
  if a.awaiting_deployment:
   a.visible=false;a.presentation_active=false
  if changed_parts:a.parts.refresh(a)
  elif lost_shield:a.arsenal.cancel_broken_weapons()
  a.visual.shield_visible=a.shield_hp>0
  if present_loss and a.exploded:a.parts.scatter(a)
  if a.visual.visible==a.exploded:a.visual.visible=not a.exploded
  var controlled:=owned and a.hp>0 and not a.awaiting_deployment
  var body_layer:int=a.UnitEnvironment.SFS_BODY if not a.sfs_unit.is_empty() else a.UnitEnvironment.GROUND_BODY
  var layer:=body_layer if controlled or (not a.exploded and not a.awaiting_deployment) else 0
  var mask:=(1 if a.in_space else (body_layer if not a.sfs_unit.is_empty() else 3)) if controlled else 0
  if a.collision_layer!=layer:a.collision_layer=layer
  if a.collision_mask!=mask:a.collision_mask=mask
  if a.awaiting_deployment:
   a.set_deferred("collision_layer",0);a.set_deferred("collision_mask",0)
  if int(death_epochs.get(id,-1))==incoming_epoch:a.hp=minf(a.hp,0);a.visual.dead=true
  if a.hp<=0 and not (a.parked_by>=0 and a.awaiting_deployment):notify_death(a,null,incoming_epoch)
  # WarCombatActor refreshes its plate and debug overlay when their inputs change.
 # A new deployment can rebuild an actor's motor. Apply its SFS after that.
 if data.has("engineering"):world.engineering.restore(data.engineering)
 world.radar.receive(data.get("radar_contacts"),world.actors.size())
 for marker in data.get("map_actors",[]):
  if not marker is Array or marker.size()!=5:continue
  var id:int=int(marker[0])
  if id<0 or id>=world.actors.size() or interest_ids.has(id):continue
  var actor=world.actors[id]
  actor.position=marker[1];actor.hp=float(marker[2]);actor.exploded=bool(marker[3]);actor.facing=float(marker[4])
  # Distant units can deploy without ever entering this client's high-rate view.
  actor.awaiting_deployment=actor.position.x < -9000 or phase in ["loading","overview","countdown"]
  actor.visible=false;actor.presentation_active=false;actor.collision_layer=0
  targets.erase(id)
 if not data.get("map_actors",[]).is_empty() and MapCache.world==world:
  MapCache.refresh();MapCache.age=0.0
 _restore_flights(data, false)
 world.projectile_system.flames.clear()
 for row in data.get("flames",[]):
  if row.size()!=5 or int(row[0])<0 or int(row[0])>=world.actors.size():continue
  var owner=world.actors[int(row[0])]
  for weapon in owner.model.weapons:
   if weapon.id==row[1] and weapon.has("flame"):world.projectile_system.flames.append({"owner":owner,"weapon":weapon,"age":row[2],"position":row[3],"direction":row[4],"pulses":0,"hits":{},"fx":0.0});break
 for key in data.get("headquarters",{}):
  world.city.apply_building_health(str(key),float(data.headquarters[key]))
 for key in data.get("buildings",[]):
  if world.city.buildings.has(key) and world.city.buildings[key].hp>0:world.city.apply_building_health(str(key),0)
 apply_events(data.get("events",[]))
 if not data.get("result",{}).is_empty():_receive_result(data.result)
 melee.after_snapshot(data,melee_saved)
 world.score_changed.emit()
func _receive_result(result:Dictionary)->void:
 if world.ended or not result.has("winner") or not result.get("rows") is Array:return
 phase="finished"
 world.ended=true
 Session.last_result=result
 world.match_finished.emit(result)

func notify_death(actor,attacker,epoch:int)->void:
 if int(death_epochs.get(actor.actor_id,-1))==epoch:return
 death_epochs[actor.actor_id]=epoch
 actor.hp=minf(0,actor.hp);actor.visual.dead=true;actor.invulnerable=0
 actor.destroyed.emit(actor,attacker)
func apply_events(batch:Array)->void:
 for event in batch:
  if event[0]=="task":
   if event.size()==10 and int(event[1])==LobbyClient.peer_id:world.apply_task_event(event)
  elif event[0]=="effect":
   if event.size()<5 or int(event[4])!=LobbyClient.peer_id:world.asset_effect(event[1],event[2],event[3],false,true,event[5] if event.size()>5 else {})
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
   var victim=world.actors[int(event[1])]
   var life:int=int(event[4]) if event.size()>4 else owners.epoch(victim)
   if life==owners.epoch(victim):notify_death(victim,attacker,life)
  elif event[0]=="event":
   var source=world.actors[int(event[1])]
   if not (owners.local(source) and (event[2] in owners.FEEDBACK or event[2]=="networkShot")):
    owners.receiving=true;world._feedback(source,event[2],event[3]);owners.receiving=false

# Predict only the model, never move collision, shot origins or the owner.
# Do not continue on an old heading after collisions or direction changes.
static func motion_hint(velocity:Vector2,travel:Vector2,interval:float,margin:=0.0)->Vector2:
 if velocity.length_squared()<100.0:return Vector2.ZERO
 var expected:=velocity*interval
 if expected.distance_squared_to(travel)>0.16*expected.length_squared():return Vector2.ZERO
 var extra:=clampf(margin,0.0,0.038)
 return (velocity*(0.0125+extra)).limit_length(3.0+extra*180.0)

static func can_lead(actor:WarCombatActor)->bool:
 return actor.hp>0 and not actor.awaiting_deployment and actor.entry_remaining<=0 and actor.exit_remaining<=0 and actor.parked_by<0 and actor.stun_remaining<=0 and actor.tackle_remaining<=0 and actor.abilities.evasion<=0 and actor.emergency_return_remaining<0 and actor.clash.is_empty() and not actor.arsenal.melee_active()

static func clear_lead(actor:WarCombatActor):
 if actor.visual.replica_lead!=Vector2.ZERO:
  actor.visual.position-=actor.visual.replica_lead
  actor.visual.replica_lead=Vector2.ZERO

func present(delta:float):
 if LobbyClient.state=="reconnecting":return
 if reading!=null:_finish_read(false)
 if world.strategic!=null and phase=="playing" and not world.suspended:world.StrategicSync.present(world.strategic,delta)
 target_age+=delta
 # Advance just the flyover between samples. Deployment still waits for the host.
 if phase=="overview":intro_age=minf(OVERVIEW_DURATION,intro_age+delta)
 if phase=="deployment":intro_age=minf(world.player.Entry.INTRO,intro_age+delta)
 var blend=clampf(target_age/blend_time,0,1)
 spatial_clock+=delta
 world.render_rect=Rect2(world.camera.position+world.camera.offset-world.get_viewport_rect().size/world.camera.zoom/2,world.get_viewport_rect().size/world.camera.zoom)
 var viewer = world.camera_target if is_instance_valid(world.camera_target) and world.camera_target.hp>0 else world.player
 var view:Rect2=world.unit_render_rect()
 # Ease the additional lead out during packet loss, retaining the existing
 # 150 ms hard ceiling for simulation extrapolation.
 var lead_weight:=1.0-smoothstep(blend_time+0.01,blend_time+0.13,target_age)
 const NO_SAMPLE := {}
 var driven:WarCombatActor=world.player if owners.initialized and phase=="playing" and owners.local(world.player) else null
 world.presented_count=0
 for a:WarCombatActor in world.actors:
  if not interest_ids.has(a.actor_id):
   if a.presentation_active:a.presentation_active=false
   if a.visible:a.visible=false
   clear_lead(a)
   continue
  var locally_driven:bool=a==driven and a.hp>0
  var sample:Dictionary=targets.get(a.actor_id,NO_SAMPLE)
  var remote:bool=not locally_driven and not melee.pending.has(a.actor_id) and not sample.is_empty()
  if remote:
   var next:Vector2=sample.from.lerp(sample.to,blend)
   if target_age>blend_time and sample.get("lead",a.velocity)!=Vector2.ZERO and can_lead(a):
    next+=a.velocity*minf(target_age-blend_time,0.15)
   if a.position!=next:a.position=next
  var visible_now:bool=a.fog_visibility>0.0 and not a.awaiting_deployment and view.has_point(a.position)
  if a.presentation_active!=visible_now:a.presentation_active=visible_now
  if a.visible!=visible_now:a.visible=visible_now
  if not visible_now:
   clear_lead(a)
   continue
  if a.hp>0:world.presented_count+=1
  if not locally_driven:a.visual.advance_animation(delta,true)
  a.visual.rotation=a.body_facing()+a.abilities.evasion_rotation(0.0 if locally_driven else target_age)
  if not a.clash.is_empty():world.melee_system.hold(a)
  a.visual.weapon_slot=int(a.clash.slot) if not a.clash.is_empty() else a.arsenal.combo_slot if a.arsenal.melee_active() else a.slot;a.visual.dead=a.hp<=0;a.visual.boosting=a.boosting;a.visual.guarding=a.guarding
  if a.cargo==null:a.visual.moving=a.velocity.length_squared()>4
  elif a.cargo.busy():a.visual.moving=false
  if a.arsenal.artillery_slot >= 0:a.arsenal.artillery_age += delta
  var lead:=Vector2.ZERO
  if remote and phase=="playing" and lead_weight>0 and sample.get("lead",Vector2.ZERO)!=Vector2.ZERO and can_lead(a):
   lead=sample.previous.lerp(sample.lead,blend)*lead_weight
  a.visual.replica_lead=lead
  var visual_position:=Vector2(0,-a.elevation)+lead
  if a.visual.position!=visual_position:a.visual.position=visual_position
  if a.exit_remaining>0:
   if not locally_driven:a.exit_remaining=maxf(0.0,a.exit_remaining-delta)
   a.update_exit_visual()
  if a.relief == null:
   var scale_factor: Vector2 = Vector2.ONE*a.visual.scale_at_height(a.elevation)
   if a.visual.scale!=scale_factor:a.visual.scale=scale_factor
  if a.entry_remaining>0:a.Entry.present(a,a.Entry.DROP+a.Entry.SETTLE-a.entry_remaining,90 if phase=="deployment" else 60,0)
  a.UnitEnvironment.present(a,viewer)
 # BattleOverview owns the camera while undeployed actors are parked off-map.
 if phase in ["loading","countdown"]:world.camera.position=world.player.initial_position
 elif phase!="overview":world.camera.position=viewer.position
 if spatial_clock>=1.0/60.0:
  spatial_clock=fmod(spatial_clock,1.0/60.0)
  world.spatial.rebuild(world.actors)
 world.projectile_system.queue_redraw()
 world.blade_trails.step(delta);world.propulsion_fx.step(delta);world.environment_fx.step(delta)
 WarBattleWorld.advance_lifetimes(world.effects,delta,world.effect_pool)

func _connection_changed() -> void:
 if LobbyClient.state=="reconnecting":
  _finish_read(true,true)
  snapshot_receiver.reset()
  owner_encoder.reset();snapshot_encoder.reset()
  world.suspended=true;pending.clear();owners.initialized=false;owners.outbox.clear()
  for actor in world.actors:
   if actor.owner_peer>0:world._apply_command(actor,{})
 elif LobbyClient.state=="connected":
  if phase=="loading" and LobbyClient.battle.get("released",false):phase="overview"
  authority=int(LobbyClient.battle.get("authority",0))==LobbyClient.peer_id
  world.is_authority=authority
  if authority:_enable_authority()
  world.suspended=phase!="playing"

func _restore_flights(snapshot:Dictionary,takeover:bool)->void:
 world.projectile_system.modules.restore(snapshot.get("weapon_modules",[]))
 var tethers=world.projectile_system.tethers
 for i in range(tethers.size()-1,-1,-1):
  if takeover or not tethers[i].has("launch") or not owners.local(tethers[i].owner):tethers.remove_at(i)
 for row in snapshot.get("tethers",[]):
  if row.size() not in [4,6] or int(row[0])<0 or int(row[0])>=world.actors.size():continue
  var owner=world.actors[int(row[0])]
  if not takeover and row.size()==6 and owners.local(owner):continue
  for weapon in owner.model.weapons:
   if weapon.id!=row[1]:continue
   var tether={"owner":owner,"weapon":weapon,"age":row[2],"angle":row[3]}
   if row.size()==6:
    tether.launch=row[4]
    tether.limit=row[5]
   tethers.append(tether)
   break

 const EMPTY:={}
 var predicted:Array=[]
 var system=world.projectile_system
 for p:Flights.Shot in world.projectiles:
  if not takeover and owners.local(p.owner) and p.life>0 and not p.weapon.has("module_child"):
   var event_id:int=int(p.weapon.get("owner_event",-1))
   var acknowledged:int=int(snapshot.get("owner_event_ack",EMPTY).get(p.owner.actor_id,-1))
   var removed:bool=not p.weapon.get("client_authoritative",false) and snapshot.has("live_owner_shots") and event_id>=0 and event_id<=acknowledged and not event_id in snapshot.live_owner_shots.get(p.owner.actor_id,[])
   if not removed:
    # Acknowledging a predicted shot must never rewind its visual flight.
    predicted.append(p)
    continue
  system.recycle(p)
 world.projectiles.clear()
 var in_space:bool=Session.city.get("environment","")=="space"
 var weapons:Dictionary=snapshot.get("render_weapons",EMPTY)
 for row in snapshot.get("shots",[]):
  if not row is Array or row.size()<12 or int(row[0])<0 or int(row[0])>=world.actors.size():continue
  var owner:WarCombatActor=world.actors[int(row[0])]
  var weapon:Dictionary=weapons.get(row[11],EMPTY)
  if not takeover and owners.local(owner) and not weapon.has("module_child"):continue
  if not weapon.has("projectile"):continue
  var extra:Dictionary=row[12] if row.size()>12 and row[12] is Dictionary else EMPTY
  if takeover:
   weapon=weapon.duplicate(true)
   if int(extra.get("owner_event",-1))>=0:weapon.owner_event=int(extra.owner_event)
  system.restore_row(row,owner,weapon,_resolve_target(int(extra.get("target",-1))),in_space,extra)
  if takeover and weapon.projectile.has("tether"):
   # The hit width and endpoint clamp must survive a change of host.
   for tether in system.tethers:
    if tether.owner==owner and tether.weapon.id==row[1] and absf(tether.age-row[5])<0.04:
     system.active.back().tether_flight=tether
     break
 world.projectiles.append_array(predicted)

func _restore_simulation(snapshot:Dictionary)->void:
 # Full global recovery is only delivered to the new authority.
 _restore_flights(snapshot, true)
 for flame in world.projectile_system.flames:
  flame.pulses=0;flame.hits={};flame.fx=0.0
 var recovery:Dictionary=snapshot.get("authority_state",{})
 world.ai.orders.restore(recovery.get("ai_orders",{}))
 world.ai_formations=recovery.get("formations",world.ai_formations)
 world.match_stats=recovery.get("stats",world.match_stats)
 world.damage_contributors=recovery.get("contributors",{})
 world.hq_contributions=recovery.get("hq_contributions",{})
 world.hq_rewards_paid=recovery.get("hq_rewards_paid",{})
 world.hq_gauge_fraction=recovery.get("hq_gauge_fraction",[0.0,0.0])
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
   job.payload["guidance_target"]=_resolve_target(guidance_id)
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
  actor.collision_mask=0 if actor.exploded or actor.awaiting_deployment else (actor.UnitEnvironment.SFS_BODY if not actor.sfs_unit.is_empty() else (1 if actor.in_space else 3))
  actor.set_deferred("collision_mask",actor.collision_mask)
 snapshot_serial=int(snapshot.get("seq",snapshot_serial))
 snapshot_encoder.reset()

func _exit_tree():
 _physics_inbox.clear()
 _finish_read(true,true)
 snapshot_encoder.reset()

# Exact inverse of the wire columns. Keep the four blocks paired with
# their serializers. Direct assignment avoids thousands of Object.set calls.
static func apply_row(unit:WarCombatActor,row:Array):
 var actor_data:Array=row[3]
 if actor_data.size()==ACTOR_FIELDS.size():
  unit.heat=actor_data[0]
  unit.overheated=actor_data[1]
  unit.velocity=actor_data[2]
  unit.facing=actor_data[3]
  unit.hp=actor_data[4]
  unit.energy=actor_data[5]
  unit.shield_hp=actor_data[6]
  unit.dp=actor_data[7]
  unit.boost_heat=actor_data[8]
  unit.boost_exhausted=actor_data[9]
  unit.slot=actor_data[10]
  unit.secondary_slot=actor_data[11]
  unit.ammo=actor_data[12]
  unit.cooldown=actor_data[13]
  unit.reload_remaining=actor_data[14]
  unit.reload_slot=actor_data[15]
  unit.respawn_remaining=actor_data[16]
  unit.death_age=actor_data[17]
  unit.exploded=actor_data[18]
  unit.entry_remaining=actor_data[19]
  unit.elevation=actor_data[20]
  unit.submerged=actor_data[21]
  unit.over_water=actor_data[22]
  unit.in_space=actor_data[23]
  unit.boosting=actor_data[24]
  unit.guarding=actor_data[25]
  unit.stun_remaining=actor_data[26]
  unit.burn_remaining=actor_data[27]
  unit.broken_parts=actor_data[28]
  unit.turret_angles=actor_data[29]
  unit.invulnerable=actor_data[30]
  unit.clash=actor_data[31]
  unit.order_target=actor_data[32]
  unit.order_aim=actor_data[33]
  unit.order_zoom=actor_data[34]
  unit.order_scoped=actor_data[35]
  unit.tackle_remaining=actor_data[36]
  unit.tackle_cooldown=actor_data[37]
  unit.tackle_direction=actor_data[38]
  unit.emergency_return_remaining=actor_data[39]
  unit.emergency_return_ready=actor_data[40]
  unit.awaiting_deployment=actor_data[41]
 var arsenal_data:Array=row[4]
 if arsenal_data.size()==ARSENAL_FIELDS.size():
  var arsenal_node:=unit.arsenal
  arsenal_node.weapon_ready=arsenal_data[0]
  arsenal_node.jobs=arsenal_data[1]
  arsenal_node.lock_targets=arsenal_data[2]
  arsenal_node.reserves=arsenal_data[3]
  arsenal_node.reloads=arsenal_data[4]
  arsenal_node.heats=arsenal_data[5]
  arsenal_node.locked=arsenal_data[6]
  arsenal_node.lock_progress=arsenal_data[7]
  arsenal_node.switch_remaining=arsenal_data[8]
  arsenal_node.charge=arsenal_data[9]
  arsenal_node.charge_slot=arsenal_data[10]
  arsenal_node.secondary_charge=arsenal_data[11]
  arsenal_node.secondary_charge_slot=arsenal_data[12]
  arsenal_node.combo=arsenal_data[13]
  arsenal_node.combo_slot=arsenal_data[14]
  arsenal_node.combo_age=arsenal_data[15]
  arsenal_node.serial=arsenal_data[16]
  arsenal_node.special_stage=arsenal_data[17]
  arsenal_node.counter_stance=arsenal_data[18]
  arsenal_node.channel_remaining=arsenal_data[19]
 var visual_data:Array=row[5]
 if visual_data.size()==VISUAL_FIELDS.size():
  var visual_node:=unit.visual
  visual_node.clock=visual_data[0]
  visual_node.attack_clip=visual_data[1]
  visual_node.attack_time=visual_data[2]
  visual_node.attack_rate=visual_data[3]
  visual_node.state_clip=visual_data[4]
  visual_node.dead=visual_data[5]
  visual_node.moving=visual_data[6]
  visual_node.boosting=visual_data[7]
  visual_node.guarding=visual_data[8]
  visual_node.weapon_slot=visual_data[9]
  visual_node.shield_visible=visual_data[10]
 var ability_data:Array=row[6]
 if ability_data.size()==ABILITY_FIELDS.size():
  var ability_node:=unit.abilities
  ability_node.age=ability_data[0]
  ability_node.remaining=ability_data[1]
  ability_node.cooldown=ability_data[2]
  ability_node.charge=ability_data[3]
  ability_node.charging_id=ability_data[4]
  ability_node.detonation_remaining=ability_data[5]
  ability_node.flying=ability_data[6]
  ability_node.transformed=ability_data[7]
  ability_node.evasion=ability_data[8]
