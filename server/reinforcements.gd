extends RefCounted
# Reservations never alter the live roster until the replacement has loaded.
const MapRules = preload("res://scripts/core/map_rules.gd")
const Schema = preload("res://scripts/network/snapshot_schema.gd")
var hp_index := Schema.ACTOR_FIELDS.find("hp")
const CUTOFF := 120.0
var pending := {}
var maps := {}
var played := {}
# Only the original server session can reclaim a stand-in. Names are public.
var seats := {}

func reserve(room:Dictionary, peer:int, index:int, bot:Dictionary):
 if not seats.has(room.id):seats[room.id]={}
 seats[room.id][peer]={"index":index,"member":room.battle.members[index].duplicate(true)}
 bot.stand_in=peer

func holds_seat(peer:int)->bool:
 for reserved in seats.values():
  if reserved.has(peer):return true
 return false

func can_return(room:Dictionary,peer:int)->bool:
 return seats.get(room.id,{}).has(peer) and not pending.has(peer)

const NO_SEAT := -2
const OPEN_SEAT := -1

# Use a vacant seat first. Only a full side needs to relinquish an AI.
func waiting_seat(room:Dictionary,team:int)->int:
 if room.state!="waiting" or room.settings.get("briefing",false) or team not in [0,1]:return NO_SEAT
 if room.settings.get("submode")=="expedition":
  return OPEN_SEAT if team==0 and room.members.size()<int(room.capacity) else NO_SEAT
 var count:=0
 var bot:=NO_SEAT
 for i in room.members.size():
  var member:Dictionary=room.members[i]
  if int(member.team)!=team:continue
  count+=1
  if member.get("bot",false):bot=i
 if count<int(room.capacity)/2:return OPEN_SEAT
 return bot

func summary(server, room: Dictionary) -> Dictionary:
 var humans := [0,0]
 var bots := [0,0]
 for m in room.members:
  if m.get("bot",false): bots[int(m.team)] += 1
  else: humans[int(m.team)] += 1
 var result := {"id":room.id,"name":room.name,"players":room.members.size(),"capacity":room.capacity,
  "state":room.state,"settings":room.settings,"humans":humans,"bots":bots,"teams":[]}
 if room.state=="waiting" and not room.settings.get("briefing",false):
  for team in 2:
   if waiting_seat(room,team)!=NO_SEAT:result.teams.append(team)
 if room.state!="playing" or not room.has("battle"): return result
 var battle: Dictionary = room.battle
 var frame: Dictionary = server.battles.streams.get(room.id,{}).get("latest",{})
 if frame.get("phase")!="playing" or not frame.get("actors") is Array or not frame.get("gauge") is Array or frame.gauge.size()!=2:return result
 var map_id := str(room.settings.map)
 if not maps.has(map_id):
  var path := "res://data/maps/"+map_id+".json"
  var meta = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
  maps[map_id]={}
  if meta is Dictionary:
   for key in ["weather","timeOfDay","timeMode","dayLengthSeconds","environment"]:
    if meta.has(key): maps[map_id][key]=meta[key]
 result.weather=MapRules.battle_weather(maps[map_id],battle)
 result.period=MapRules.BattleClock.new(maps[map_id],battle).period(float(frame.time))
 result.remaining=ceili(frame.remaining)
 result.gauge=frame.gauge
 result.initial=5000*maxi(humans[0]+bots[0],humans[1]+bots[1])
 if room.settings.get("variant")=="breakthrough":
  result.initial=preload("res://scripts/core/battle_modes.gd").REINFORCEMENTS*(1+int(frame.get("advance",{}).get("stage",0)))
 result.battle_id=battle.id
 if frame.remaining<CUTOFF or not Session.has_faction_units(room.settings):return result
 # Mixed-version matches retain the old fixed roster.
 for m in room.members:
  if not m.get("bot",false) and not server.clients.get(int(m.id),{}).get("hot_join",false):return result
 if not server.clients.has(int(battle.authority)) or server.clients[int(battle.authority)].get("detached",false):return result
 # Display the actual roster. Any unclaimed AI seat on either team is eligible.
 bots=bots.duplicate()
 for m in room.members:
  if m.has("stand_in"):bots[int(m.team)]-=1
 for claim in pending.values():
  if claim.rid==room.id and not claim.get("returning",false):
   var team := int(claim.member.team)
   bots[team]-=1
 for team in [0,1]:
  if bots[team]>0:result.teams.append(team)
 return result

func already_played(room:Dictionary,id:int,pilot:String)->bool:
 var key:=pilot.to_lower()
 return played.get(room.id,{}).has(key) or room.battle.members.any(func(m):return not m.get("bot",false) and (int(m.id)==id or str(m.name).to_lower()==key))

func choose_slot(room:Dictionary, frame:Dictionary, teams:Array) -> int:
 var reserved:={}
 for claim in pending.values():
  if claim.rid==room.id:reserved[claim.index]=true
 var offsets:=[0,room.battle.members.filter(func(m):return int(m.team)==0).size()]
 var fallback:=-1
 for i in room.battle.members.size():
  var seat:Dictionary=room.battle.members[i]
  var team:=int(seat.team)
  var actor:=int(offsets[team])
  offsets[team]+=1
  if not team in teams:continue
  if not seat.get("bot",false) or seat.has("stand_in") or reserved.has(i):continue
  if actor>=frame.actors.size():continue
  var row=frame.actors[actor]
  if not row is Array or row.size()<4 or row[0]!=actor or not row[3] is Array or row[3].size()<=hp_index:continue
  var fields:Array=row[3]
  if fields[hp_index]<=0:return i
  if fallback<0:fallback=i
 return fallback

func request(server,id:int,room:Dictionary,packet:Dictionary):
 var client:Dictionary=server.clients[id]
 var info:=summary(server,room)
 if can_return(room,id) and info.has("battle_id") and packet.get("battle_id")==info.battle_id:
  var seat:Dictionary=seats[room.id][id]
  _load(server,id,room,seat.index,seat.member,true)
  return
 if not client.get("hot_join",false) or info.teams.is_empty() or packet.get("battle_id")!=info.battle_id:
  server.fail(id,"当前战斗已停止增援");return
 var key:=str(client.name).to_lower()
 if already_played(room,id,client.name):
  server.fail(id,"本场已有该驾驶员，请使用断线重连");return
 # Older clients don't send a side. Never redirect an explicit choice.
 var choices:Array=info.teams
 if packet.has("team"):
  var requested=packet.team
  if not (requested is int or requested is float) or (requested!=0 and requested!=1):
   server.fail(id,"无效队伍");return
  if int(requested) not in choices:server.fail(id,"该队伍已满");return
  choices=[int(requested)]
 var slots:Array=server.battles.formation(packet.get("formation"))
 if slots.is_empty():server.fail(id,"无效编组");return
 var member:={"id":id,"name":client.name,"portrait":client.get("portrait",""),"ready":true,"formation":slots,"relief":true}
 var issues:Array=[]
 var eligible:Array=[]
 for team in choices:
  member.team=team
  issues=Session.formation_issues(member,room.settings)
  if issues.is_empty():eligible.append(team)
 if eligible.is_empty():server.fail(id," · ".join(issues));return
 var index:=choose_slot(room,server.battles.streams[room.id].latest,eligible)
 if index<0:server.fail(id,"当前战斗已停止增援");return
 for claim in pending.values():
  if claim.rid==room.id and str(claim.member.name).to_lower()==key:
   server.fail(id,"驾驶员正在加载");return
 member.team=room.battle.members[index].team
 _load(server,id,room,index,member,false)

func _load(server,id:int,room:Dictionary,index:int,member:Dictionary,returning:bool):
 pending[id]={"index":index,"member":member,"rid":room.id,"returning":returning,"expires":Time.get_ticks_msec()+60000}
 server.clients[id].room=room.id
 var preview:Dictionary=room.battle.duplicate(true)
 preview.members[index]=member
 if returning:
  preview.departed=preview.get("departed",[]).filter(func(peer):return int(peer)!=id)
  preview.returning=true
 preview.late_entry=true
 preview.released=false
 server.send(id,{"type":"battle_begin","battle":preview})
 server.broadcast_list()

func commit(server,id:int,room:Dictionary):
 var seat:Dictionary=pending[id]
 if seat.expires<Time.get_ticks_msec() or room.state!="playing" or seat.index>=room.battle.members.size():
  cancel(server,id);return
 var bot:Dictionary=room.battle.members[seat.index]
 var index:int=room.members.find_custom(func(m):return m.id==bot.id)
 if index<0 or not bot.get("bot",false) or (bot.get("stand_in",-1)!=(id if seat.returning else -1)):
  cancel(server,id);return
 pending.erase(id)
 var member:Dictionary=seat.member
 room.battle.members[seat.index]=member.duplicate(true)
 member.erase("relief")
 room.members[index]=member
 room.battle.loading_progress[str(id)]=100
 room.loaded.append(id)
 if seat.returning:
  seats[room.id].erase(id)
  server.battles.rejoined(id,room.id)
 server.room_message(room.id,"系统",member.name+" 加入了战斗")
 server.publish_room(room.id)
 server.paint_manifest(room.id)
 server.send(id,{"type":"battle_go","battle_id":room.battle.id})
 server.broadcast_list()

func cancel(server,id:int):
 if not pending.erase(id) or not server.clients.has(id):return
 server.clients[id].room=0
 server.send(id,{"type":"battle_closed","reason":"战斗已结束或加载超时"})
 server.send(id,{"type":"left"})

func clear(server,rid:int):
 played.erase(rid)
 seats.erase(rid)
 if server.rooms.has(rid):
  for member in server.rooms[rid].members:member.erase("stand_in")
 for id in pending.keys():
  if pending[id].rid==rid:cancel(server,id)
