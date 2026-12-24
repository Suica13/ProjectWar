extends RefCounted
# Reservations never alter the live roster until the replacement has loaded.
const MapRules = preload("res://scripts/core/map_rules.gd")
const Schema = preload("res://scripts/network/snapshot_schema.gd")
var hp_index := Schema.ACTOR_FIELDS.find("hp")
const CUTOFF := 120.0
var pending := {}
var maps := {}
var played := {}

func summary(server, room: Dictionary) -> Dictionary:
 var humans := [0,0]
 var bots := [0,0]
 for m in room.members:
  if m.get("bot",false): bots[int(m.team)] += 1
  else: humans[int(m.team)] += 1
 var result := {"id":room.id,"name":room.name,"players":room.members.size(),"capacity":room.capacity,
  "state":room.state,"settings":room.settings,"humans":humans,"bots":bots,"teams":[]}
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
 result.battle_id=battle.id
 if frame.remaining<CUTOFF or not Session.has_faction_units(room.settings):return result
 # Mixed-version matches retain the old fixed roster.
 for m in room.members:
  if not m.get("bot",false) and not server.clients.get(int(m.id),{}).get("hot_join",false):return result
 if not server.clients.has(int(battle.authority)) or server.clients[int(battle.authority)].get("detached",false):return result
 # Show actual participants. Only matchmaking counts pending reservations.
 humans=humans.duplicate()
 bots=bots.duplicate()
 for reserve in pending.values():
  if reserve.rid==room.id:
   var team := int(reserve.member.team)
   bots[team]-=1
   humans[team]+=1
 for team in [0,1]:
  if bots[team]>0 and (humans[team]<=humans[1-team] or bots[1-team]==0):result.teams.append(team)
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
  if not seat.get("bot",false) or reserved.has(i):continue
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
 if not client.get("hot_join",false) or info.teams.is_empty() or packet.get("battle_id")!=info.battle_id:
  server.fail(id,"当前战斗已停止增援");return
 var key:=str(client.name).to_lower()
 if already_played(room,id,client.name):
  server.fail(id,"本场已有该驾驶员，请使用断线重连");return
 var slots:Array=server.battles.formation(packet.get("formation"))
 if slots.is_empty():server.fail(id,"无效编组");return
 var member:={"id":id,"name":client.name,"portrait":client.get("portrait",""),"ready":true,"formation":slots,"relief":true}
 var issues:Array=[]
 var eligible:Array=[]
 for team in info.teams:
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
 pending[id]={"index":index,"member":member,"rid":room.id,"expires":Time.get_ticks_msec()+60000}
 client.room=room.id
 var preview:Dictionary=room.battle.duplicate(true)
 preview.members[index]=member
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
 if index<0 or not bot.get("bot",false):
  cancel(server,id);return
 pending.erase(id)
 var member:Dictionary=seat.member
 room.battle.members[seat.index]=member.duplicate(true)
 member.erase("relief")
 room.members[index]=member
 room.battle.loading_progress[str(id)]=100
 room.loaded.append(id)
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
 for id in pending.keys():
  if pending[id].rid==rid:cancel(server,id)
