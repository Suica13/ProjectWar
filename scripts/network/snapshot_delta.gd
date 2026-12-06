extends RefCounted
# Reliable ordered transport: sequence-checked deltas, with periodic full recovery.
var baseline:Dictionary={}
var sequence:=-1
func reset():
 baseline.clear();sequence=-1
func encode(snapshot:Dictionary,full:bool=false)->Dictionary:
 var seq:int=int(snapshot.seq)
 if baseline.is_empty() or full:
  baseline=snapshot.duplicate(true);sequence=seq
  return {"full":snapshot}
 var changed:Dictionary={}
 var maps:Dictionary={}
 for key in snapshot:
  if key=="actors":continue
  if baseline.has(key) and baseline[key] is Dictionary and snapshot[key] is Dictionary:
   if baseline[key]!=snapshot[key]:maps[key]=dictionary_patch(baseline[key],snapshot[key])
  elif not baseline.has(key) or baseline[key]!=snapshot[key]:changed[key]=snapshot[key]
 var previous:Dictionary={}
 for row in baseline.get("actors",[]):previous[int(row[0])]=row
 var rows:Array=[]
 var ids:Array=[]
 for row in snapshot.get("actors",[]):
  var id:int=int(row[0]);ids.append(id)
  if not previous.has(id):rows.append([id,row]);continue
  var old:Array=previous[id];var fields:Dictionary={}
  for i in range(1,row.size()):
   if old[i]==row[i]:continue
   if i in [3,4,5,6] and old[i].size()==row[i].size():
    var properties:Dictionary={}
    for j in range(row[i].size()):
     if old[i][j]!=row[i][j]:properties[j]=row[i][j]
    fields[i]=properties
   else:fields[i]=row[i]
  if not fields.is_empty():rows.append([id,fields])
 var result={"base":sequence,"seq":seq,"set":changed,"maps":maps,"rows":rows,"ids":ids}
 baseline=snapshot.duplicate(true);sequence=seq
 return result
func decode(packet:Dictionary,retain_baseline:bool=true)->Dictionary:
 if packet.get("full") is Dictionary:
  if not retain_baseline:
   reset()
   return packet.full
  baseline=packet.full.duplicate(true);sequence=int(baseline.get("seq",-1))
  return baseline.duplicate(true)
 if int(packet.get("base",-2))!=sequence or baseline.is_empty():return {}
 if not packet.get("set") is Dictionary or not packet.get("rows") is Array or not packet.get("ids") is Array:return {}
 var rows:Dictionary={}
 for row in baseline.get("actors",[]):rows[int(row[0])]=row
 for patch in packet.rows:
  if not patch is Array or patch.size()!=2:return {}
  var id:int=int(patch[0])
  if patch[1] is Array:rows[id]=patch[1].duplicate(true)
  elif patch[1] is Dictionary and rows.has(id):
   for key in patch[1]:
    var i:int=int(key)
    if i<1 or i>=rows[id].size():return {}
    if i in [3,4,5,6] and patch[1][key] is Dictionary:
     for property in patch[1][key]:
      var j:int=int(property)
      if j<0 or j>=rows[id][i].size():return {}
      rows[id][i][j]=patch[1][key][property]
    else:rows[id][i]=patch[1][key]
  else:return {}
 for key in packet.get("maps",{}):
  if not baseline.get(key) is Dictionary:return {}
  apply_dictionary_patch(baseline[key],packet.maps[key])
 baseline.merge(packet.set,true)
 var actors:Array=[]
 for id in packet.ids:
  if not rows.has(int(id)):return {}
  actors.append(rows[int(id)])
 baseline.actors=actors;sequence=int(packet.seq);baseline.seq=sequence
 return baseline.duplicate(true)

func dictionary_patch(previous:Dictionary,current:Dictionary)->Dictionary:
 var changes:Dictionary={};var maps:Dictionary={};var removed:Array=[]
 for key in previous:
  if not current.has(key):removed.append(key)
 for key in current:
  if previous.has(key) and previous[key]==current[key]:continue
  if previous.get(key) is Dictionary and current[key] is Dictionary:maps[key]=dictionary_patch(previous[key],current[key])
  else:changes[key]=current[key]
 return {"set":changes,"maps":maps,"remove":removed}
func apply_dictionary_patch(target:Dictionary,patch:Dictionary):
 for key in patch.remove:target.erase(key)
 for key in patch.maps:
  if not target.get(key) is Dictionary:target[key]={}
  apply_dictionary_patch(target[key],patch.maps[key])
 target.merge(patch.set,true)
