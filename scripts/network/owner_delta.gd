extends RefCounted
var stream=preload("res://scripts/network/snapshot_delta.gd").new()
func reset():stream.reset()
func encode(state:Dictionary,sequence:int,full:bool)->Dictionary:
 var row=[0,state.position,{},state.motion,state.weapons,state.visual,state.skills,state.system,state.epoch,state.revision]
 return stream.encode({"seq":sequence,"actors":[row],"motor":state.motor,"events":state.events,"transformed":state.transformed},full)
func decode(packet:Dictionary)->Dictionary:
 var snapshot:Dictionary=stream.decode(packet)
 if snapshot.is_empty() or snapshot.get("actors",[]).size()!=1:return {}
 var row:Array=snapshot.actors[0]
 if row.size()!=10:return {}
 return {"position":row[1],"motion":row[3],"weapons":row[4],"visual":row[5],"skills":row[6],"system":row[7],"epoch":row[8],"revision":row[9],"motor":snapshot.motor,"events":snapshot.events,"transformed":snapshot.transformed}
