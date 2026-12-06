extends Node
var peer_id:=0
var server
var room_id:=0
var rtc
func configure(owner,rid:int)->void:
 server=owner;room_id=rid
 if rtc==null:
  rtc=preload("res://scripts/network/rtc_battle_transport.gd").new();add_child(rtc)
  rtc.packet_received.connect(receive)
 var battle:Dictionary=server.rooms[rid].battle.duplicate(true)
 battle.ice_servers=server.turn.ice_servers(0)
 rtc.setup(self,battle)
func send(packet:Dictionary)->void:
 server.send(int(packet.target),{"type":"rtc_signal","battle_id":packet.battle_id,"peer":0,"signal":packet.signal})
func receive(packet:Dictionary)->void:
 if not server.rooms.has(room_id):return
 var room:Dictionary=server.rooms[room_id]
 if not room.has("battle") or int(room.battle.id)!=int(packet.get("battle_id",-1)) or int(packet.get("peer",-1))!=int(room.battle.authority):return
 if not packet.get("data") is String or packet.data.length()>120000:return
 var value:Dictionary=preload("res://scripts/network/battle_codec.gd").unpack(packet.data)
 if value.get("full") is Dictionary:server.battles.stream(room_id).latest=value.full
