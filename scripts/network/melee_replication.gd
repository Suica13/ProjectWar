extends RefCounted
# Owner-side contact detection; the battle authority serializes consequences once.
var net
var pending:Dictionary={}
var presses:Array=[]
var accepted_hits:Dictionary={}
var prior_clash:Dictionary={}
func _init(value):net=value
func local_actor(actor)->bool:return net.owners.local(actor) and net.owners.initialized
func remote_actor(actor)->bool:return net.authority and actor.owner_peer>0 and actor.owner_peer!=LobbyClient.peer_id
func token(actor)->String:return str(actor.actor_id)+":"+str(net.owners.epoch(actor))+":"+str(net.owners.local_events+1)
func track(actor,event_id:int):
 pending[actor.actor_id]={"event":event_id,"until":Time.get_ticks_msec()+2500,"epoch":net.owners.epoch(actor)}
func report_pair(kind:String,a,b,slot_a:int=-1,slot_b:int=-1)->String:
 var id:=token(a)
 net.owners.queue(["melee_pair",kind,b.actor_id,net.owners.epoch(b),a.position,b.position,slot_a,slot_b,id])
 track(a,net.owners.local_events);track(b,net.owners.local_events)
 return id
func swing(actor,direction:Vector2,weapon:Dictionary):
 net.world.projectile_system.melee(actor,direction,weapon)
func hit(actor,victim,weapon:Dictionary,point:Vector2,building_id:String="",left:bool=false):
 # Local prediction only draws the impact. The host executes this attack.
 if weapon.get("clash_finisher",false):
  net.world.weapon_impact(weapon,point,0,true)
  return
 var payload:Dictionary=net.Codec.clean(weapon)
 payload.erase("hit_ids");payload.erase("left_hit_ids");payload.erase("guidance_target")
 if left:payload["spin_left"]=true
 var target:int=victim.actor_id if is_instance_valid(victim) else -1
 net.owners.queue(["melee_hit",int(weapon.get("attack_id",actor.arsenal.serial)),target,net.owners.epoch(victim) if target>=0 else -1,building_id,actor.position,point,payload])
 net.world.weapon_impact(weapon,point,0,true)
func tackle_started(actor):
 if not local_actor(actor):return
 net.owners.queue(["tackle_start"]);track(actor,net.owners.local_events)
func press(actor,count:int,age:float):
 if not local_actor(actor) or actor.clash.is_empty():return
 var id:String=str(actor.clash.record.get("id",""))
 net.owners.queue(["clash_press",id,count,age])
 presses.append({"event":net.owners.local_events,"id":id,"count":count,"age":age})
func finish(record:Dictionary,winner):
 var player=net.world.player
 if not local_actor(player):return
 net.owners.queue(["clash_finish",str(record.get("id","")),winner.actor_id if winner!=null else -1])
 track(record.a,net.owners.local_events);track(record.b,net.owners.local_events)
func same_record(actor,id:String)->bool:
 return not actor.clash.is_empty() and (str(actor.clash.record.get("id",""))==id or id in actor.clash.record.get("aliases",[]))
func accept(actor,event:Array):
 var system=net.world.melee_system
 match str(event[0]):
  "tackle_start":
   if actor.hp<=0 or actor.awaiting_deployment or system.tackle_grade(actor)<=0:return
   actor.tackle_remaining=system.TACKLE_DURATION;actor.tackle_cooldown=system.TACKLE_COOLDOWN;actor.tackle_direction=actor.facing
   # The owner's motion snapshot already includes the tackle cost and overheat flag.
  "tackle_wall":
   if event.size()!=2 or not event[1] is Vector2 or actor.hp<=0 or actor.awaiting_deployment or actor.tackle_remaining<=0:return
   if not event[1].is_finite() or actor.position.distance_to(event[1])>100:return
   system.tackle_wall(actor,event[1])
  "melee_hit":_accept_hit(actor,event)
  "melee_pair":
   if event.size()!=9 or not event[2] is int or not event[3] is int or not event[4] is Vector2 or not event[5] is Vector2:return
   var other_id:int=int(event[2])
   if other_id<0 or other_id>=net.world.actors.size():return
   var other=net.world.actors[other_id]
   if actor.hp<=0 or other.exploded or (other.hp<=0 and event[1]!="tackle_hit") or actor.team==other.team or other.awaiting_deployment or net.owners.epoch(other)!=int(event[3]):return
   if not actor.UnitEnvironment.melee_contact(actor,other):return
   if not actor.clash.is_empty() or not other.clash.is_empty():
    if not actor.clash.is_empty() and not other.clash.is_empty() and actor.clash.record==other.clash.record:
     if not actor.clash.record.has("aliases"):actor.clash.record.aliases=[]
     actor.clash.record.aliases.append(str(event[8]))
    return
   var kind:String=str(event[1])
   if kind=="clash":
    # A second contact report may arrive after the encounter already ended.
    for participant in [actor,other]:
     if system.native.protected_swing(participant.state_kernel):return
     if participant.clash_ready>net.world.elapsed or participant.stun_remaining>0 or not participant.arsenal.special_stage.is_empty():return
    var sa:int=int(event[6]);var sb:int=int(event[7])
    if sa<0 or sa>=actor.model.weapons.size() or sb<0 or sb>=other.model.weapons.size():return
    if actor.arsenal.damage_blocked(sa) or other.arsenal.damage_blocked(sb):return
    if not actor.weapon_data(sa).has("clashFinish") or not other.weapon_data(sb).has("clashFinish"):return
    actor.position=event[4];other.position=event[5]
    system.start_clash(actor,other,sa,sb,str(event[8]))
   elif kind in ["tackle_counter","tackle_hit"] and system.tackle_grade(actor)>0:
    # A late counter report can predate the victim's release. Do not rewind
    # the protected swing or replace it with the counter's paired animation.
    if system.native.protected_swing(other.state_kernel):
     system.tackle_damage(actor,other)
     return
    actor.position=event[4];other.position=event[5]
    if kind=="tackle_counter":system._tackle_counter(actor,other)
    else:system.tackle_damage(actor,other)
   elif kind=="counter":
    # The attacking owner observed an active counter stance before contact.
    var counter:Dictionary=other.weapon_data().get("counter",{})
    if not other.arsenal.damage_blocked(other.slot) and counter.get("enabled",false) and counter.get("active",false):
     actor.position=event[4];other.position=event[5]
     system.apply_counter(other,actor,counter)
  "clash_press":
   if event.size()!=4 or not same_record(actor,str(event[1])):return
   system.accept_press(actor,int(event[2]),float(event[3]))
   var record:Dictionary=actor.clash.record
   if absf(record.progress)>=1:system.resolve_record(record,record.a if record.progress>0 else record.b)
  "clash_finish":
   if event.size()!=3 or not same_record(actor,str(event[1])):return
   var record:Dictionary=actor.clash.record
   # The host clock decides a draw. A guest reaching its timeout first
   # must not cancel an opponent's last accepted press.
   if absf(record.progress)>=1:system.resolve_record(record,record.a if record.progress>0 else record.b)
func _accept_hit(actor,event:Array):
 if event.size()!=8 or not event[7] is Dictionary or not event[5] is Vector2 or not event[6] is Vector2:return
 var weapon:Dictionary=event[7]
 if weapon.get("clash_finisher",false) or (weapon.get("special_finisher",false) and (not actor.clash.is_empty() or actor.arsenal.melee_payload.get("clash_finisher",false))):return
 var slot:int=actor.weapon_ids.find(weapon.get("id",""))
 if slot<0 or actor.arsenal.damage_blocked(slot) or not weapon.get("melee_stage") is Dictionary:return
 if actor.weapon_data(slot).get("actionWeapon",false):return
 # A surviving arm keeps the weapon usable. A delayed hit still has to
 # belong to an intact arm when the authority receives it.
 var spin:=float(weapon.melee_stage.get("spinDegrees",0))!=0
 var left:=spin and bool(weapon.get("spin_left",false))
 if spin and actor.broken_parts.has("leftArm" if left else "rightArm"):return
 var attack:int=int(event[1]);var victim_id:int=int(event[2]);var building_id:String=str(event[4])
 var key:=str(actor.actor_id)+":"+str(net.owners.epoch(actor))+":"+str(attack)
 if not accepted_hits.has(key):accepted_hits[key]={"at":Time.get_ticks_msec(),"targets":{}}
 var hits:Dictionary=accepted_hits[key].targets
 var target_key:String="a"+str(victim_id)+":"+str(event[3]) if victim_id>=0 else "b"+str(building_id)
 if left:target_key+=":left"
 if hits.has(target_key):return
 if victim_id>=0:
  if victim_id>=net.world.actors.size():return
  var victim=net.world.actors[victim_id]
  if net.owners.epoch(victim)!=int(event[3]) or victim.team==actor.team or victim.awaiting_deployment or victim.exploded:return
  if not actor.UnitEnvironment.melee_contact(actor,victim):return
  hits[target_key]=true
  actor.invulnerable=0
  victim.apply_weapon_hit(weapon,event[5],actor)
  if float(weapon.get("clash_knockback",0))>0:
   victim.knockback=Vector2(event[5]).direction_to(event[6])*float(weapon.clash_knockback)
   net.events.append(["impulse",victim.actor_id,victim.knockback])
 else:
  for building in net.world.city.nearby_buildings(event[6],80):
   if str(building.body.get_meta("building_id"))!=building_id or building.hp<=0 or (building.owner==actor.team and net.world.city.protected_structure(building)):continue
   hits[target_key]=true;net.world.city.damage_building(building.body,weapon,actor);break
 net.shot_effect_owner=actor.owner_peer
 net.world.weapon_impact(weapon,event[6],0,true)
 net.shot_effect_owner=0
 if accepted_hits.size()>256:
  for old in accepted_hits.keys():
   if Time.get_ticks_msec()-int(accepted_hits[old].at)>10000:accepted_hits.erase(old)
func before_snapshot(data:Dictionary)->Dictionary:
 var saved:Dictionary={}
 prior_clash=net.world.player.clash.duplicate(true)
 var ack:int=int(data.get("owner_event_ack",{}).get(net.world.player.actor_id,-1))
 for id in pending.keys():
  var state:Dictionary=pending[id]
  if ack>=int(state.event) or Time.get_ticks_msec()>int(state.until) or int(data.get("owner_epochs",{}).get(id,0))!=int(state.epoch):
   pending.erase(id);continue
  var actor=net.world.actors[id]
  saved[id]={"local":net.owners.save_local(actor),"clash":actor.clash.duplicate(true),"stun":actor.stun_remaining,"knockback":actor.knockback,"payload":actor.arsenal.melee_payload.duplicate(true)}
 return saved
func after_snapshot(data:Dictionary,saved:Dictionary):
 for id in saved:
  var actor=net.world.actors[id]
  if actor.hp<=0 or actor.awaiting_deployment:pending.erase(id);continue
  var state:Dictionary=saved[id]
  net.owners.restore_local(actor,state.local)
  actor.clash=state.clash;actor.stun_remaining=state.stun;actor.knockback=state.knockback;actor.arsenal.melee_payload=state.payload
 var player=net.world.player
 var ack:int=int(data.get("owner_event_ack",{}).get(player.actor_id,-1))
 presses=presses.filter(func(p):return int(p.event)>ack)
 net.world.melee_system.clashes.clear()
 if not player.clash.is_empty():
  var record:Dictionary=player.clash.record
  if not prior_clash.is_empty() and same_record(player,str(prior_clash.record.get("id",""))):
   player.clash.held=prior_clash.held
   record.elapsed=maxf(float(record.elapsed),float(prior_clash.record.elapsed))
  var other=record.b if record.a==player else record.a
  if not other.clash.is_empty() and other.clash.record.id==record.id:other.clash.record=record
  net.world.melee_system.clashes.append(record)
  for p in presses:
   if same_record(player,str(p.id)):net.world.melee_system.accept_press(player,int(p.count),float(p.age))
 for actor in net.world.actors:
  if actor.clash.is_empty():continue
  net.world.melee_system.hold(actor)
  # A clash supersedes the old remote interpolation segment, including when
  # an older snapshot arrived before the contact report was acknowledged.
  if net.targets.has(actor.actor_id):
   var sample:Dictionary=net.targets[actor.actor_id]
   sample.from=actor.position;sample.to=actor.position
   sample.previous=Vector2.ZERO;sample.lead=Vector2.ZERO
