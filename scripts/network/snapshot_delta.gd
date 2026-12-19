extends RefCounted
# Reliable owner updates advance the baseline. UDP uses confirmed anchors instead.
var baseline:Dictionary={}
var sequence:=-1
func reset():
 baseline={};sequence=-1;anchors.clear()
func encode(snapshot:Dictionary,full:bool=false,advance:bool=true)->Dictionary:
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
   if typeof(old[i])==typeof(row[i]) and old[i]==row[i]:continue
   if i in [3,4,5,6] and old[i].size()==row[i].size():
    var properties:Dictionary={}
    for j in range(row[i].size()):
     if typeof(old[i][j])!=typeof(row[i][j]) or old[i][j]!=row[i][j]:properties[j]=row[i][j]
    fields[i]=properties
   else:fields[i]=row[i]
  if not fields.is_empty():rows.append([id,fields])
 var result={"base":sequence,"seq":seq,"set":changed,"maps":maps,"rows":rows,"ids":ids}
 if advance:baseline=snapshot.duplicate(true);sequence=seq
 return result
func decode(packet:Dictionary,retain_baseline:bool=true)->Dictionary:
 if packet.get("full") is Dictionary:
  if not retain_baseline:
   reset()
   return packet.full
  baseline=packet.full.duplicate(true);sequence=int(baseline.get("seq",-1))
  return baseline.duplicate(true)
 if int(packet.get("base",-2))!=sequence or baseline.is_empty():return {}
 if not packet.get("maps",{}) is Dictionary or not packet.get("seq") is int:return {}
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
  if not baseline.get(key) is Dictionary or not apply_dictionary_patch(baseline[key],packet.maps[key]):return {}
 baseline.merge(packet.set,true)
 var actors:Array=[]
 for id in packet.ids:
  if not rows.has(int(id)):return {}
  actors.append(rows[int(id)])
 baseline.actors=actors;sequence=int(packet.seq);baseline.seq=sequence
 return baseline.duplicate(true) if retain_baseline else baseline

# UDP deltas are independent. Keep the sender's confirmed base alongside its
# newest candidate so in-flight frames still decode while the ACK travels back.
var anchors:Dictionary={}
func receive_stream(packet:Dictionary)->Dictionary:
 if packet.has("full"):
  var state=packet.full
  if not state is Dictionary or not state.get("seq") is int:return {}
  if packet.has("retain"):
   if not packet.retain is int:return {}
   var keep:int=packet.retain
   for key in anchors.keys():
    if key!=keep:anchors.erase(key)
   anchors[state.seq]=state.duplicate(true)
  return state
 if not packet.get("base") is int or not anchors.has(packet.base):return {}
 if not packet.get("seq") is int or packet.seq<=packet.base:return {}
 baseline=anchors[packet.base].duplicate(true)
 sequence=packet.base
 var decoded:=decode(packet,false)
 baseline={};sequence=-1
 return decoded

func dictionary_patch(previous:Dictionary,current:Dictionary)->Dictionary:
 var changes:Dictionary={};var maps:Dictionary={};var removed:Array=[]
 for key in previous:
  if not current.has(key):removed.append(key)
 for key in current:
  if previous.has(key) and previous[key]==current[key]:continue
  if previous.get(key) is Dictionary and current[key] is Dictionary:maps[key]=dictionary_patch(previous[key],current[key])
  else:changes[key]=current[key]
 return {"set":changes,"maps":maps,"remove":removed}
func apply_dictionary_patch(target:Dictionary,patch)->bool:
 if not patch is Dictionary or not patch.get("remove") is Array or not patch.get("maps") is Dictionary or not patch.get("set") is Dictionary:return false
 for key in patch.remove:target.erase(key)
 for key in patch.maps:
  if not target.get(key) is Dictionary:target[key]={}
  if not apply_dictionary_patch(target[key],patch.maps[key]):return false
 target.merge(patch.set,true)
 return true
