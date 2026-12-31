extends RefCounted
const Fields = preload("res://scripts/network/snapshot_fields.gd")
const WIDTH := Fields.WIDTH
var resources := preload("res://scripts/network/snapshot_resources.gd").new()
# Reliable owner updates advance the baseline. UDP uses confirmed anchors instead.
var baseline:Dictionary={}
var sequence:=-1
func reset():
 baseline={};sequence=-1;anchors.clear();resources.anchors.clear()
func encode(snapshot:Dictionary,full:bool=false,advance:bool=true,compact:=false,sparse:=false,shared_rows:Fields.SharedRows=null)->Dictionary:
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
 if sparse and compact and not advance:
  var packet:={"base":sequence,"seq":seq,"set":changed,"maps":maps}
  if Fields.encode_rows(baseline.get("actors",[]),snapshot.get("actors",[]),packet,shared_rows):return packet
 var previous:Dictionary={}
 for row in baseline.get("actors",[]):previous[int(row[0])]=row
 var rows:Array=[]
 var ids:Array=[]
 var motion:=PackedByteArray()
 var prior:Array=baseline.get("actors",[])
 var stable:bool=compact and prior.size()==snapshot.get("actors",[]).size()
 for row in snapshot.get("actors",[]):
  var id:int=int(row[0])
  if stable and prior[ids.size()][0]!=id:stable=false
  ids.append(id)
  if not previous.has(id):rows.append([id,row]);continue
  var old:Array=previous[id];var fields:Dictionary={}
  for i in range(1,row.size()):
   if typeof(old[i])==typeof(row[i]) and old[i]==row[i]:continue
   if compact and i==1 and row[i] is PackedByteArray and old[i] is PackedByteArray and row[i].size()==WIDTH and old[i].size()==WIDTH:
    Fields.write_motion(motion,row[i],old[i])
    fields[i]=null
   elif i in [3,4,5,6] and old[i].size()==row[i].size():
    var properties:Dictionary={}
    for j in range(row[i].size()):
     if typeof(old[i][j])!=typeof(row[i][j]) or old[i][j]!=row[i][j]:properties[j]=row[i][j]
    fields[i]=properties
   else:fields[i]=row[i]
  if not fields.is_empty():rows.append([id,fields])
 var result={"base":sequence,"seq":seq,"set":changed,"maps":maps,"rows":rows,"ids":null if stable else ids}
 if not motion.is_empty():result.motion=Fields.transpose(motion)
 if advance:baseline=snapshot.duplicate(true);sequence=seq
 return result
func decode(packet:Dictionary,retain_baseline:bool=true,shared:=false)->Dictionary:
 if packet.get("full") is Dictionary:
  if not retain_baseline:
   reset()
   return packet.full
  baseline=packet.full.duplicate(true);sequence=int(baseline.get("seq",-1))
  return baseline.duplicate(true)
 if int(packet.get("base",-2))!=sequence or baseline.is_empty():return {}
 if not packet.get("maps",{}) is Dictionary or not packet.get("seq") is int:return {}
 if not packet.get("set") is Dictionary or not packet.get("rows") is Array or not packet.has("ids"):return {}
 if packet.ids!=null and not packet.ids is Array:return {}
 var motion=packet.get("motion",PackedByteArray())
 if not motion is PackedByteArray or motion.size()%WIDTH!=0 or (not packet.has("layout") and motion.size()>packet.rows.size()*WIDTH):return {}
 if packet.has("layout"):
  if not Fields.read_rows(baseline,packet,motion,shared):return {}
 elif not apply_rows(packet,motion,shared):return {}
 for key in packet.get("maps",{}):
  if not baseline.get(key) is Dictionary:return {}
  if shared:baseline[key]=baseline[key].duplicate()
  if not apply_dictionary_patch(baseline[key],packet.maps[key],shared):return {}
 baseline.merge(packet.set,true)
 sequence=int(packet.seq);baseline.seq=sequence
 return baseline.duplicate(true) if retain_baseline else baseline

# UDP deltas are independent. Keep the sender's confirmed base alongside its
# newest candidate so in-flight frames still decode while the ACK travels back.
var anchors:Dictionary={}
# Relay outputs are immutable and shared by routing workers. Clone only
# modified paths there. The simulation receives fully detached arrays.
func receive_stream(packet:Dictionary,shared:=false)->Dictionary:
 if packet.has("full"):
  var state=packet.full
  if not state is Dictionary or not state.get("seq") is int:return {}
  if packet.has("retain"):
   if not packet.retain is int:return {}
   if packet.has("v3") and not valid_specs(state):return {}
   var keep:int=packet.retain
   for key in anchors.keys():
    if key!=keep:anchors.erase(key)
   anchors[state.seq]=state if shared else state.duplicate(true)
   if packet.has("v3"):resources.remember(anchors[state.seq],keep,true)
  return state
 if not packet.get("base") is int or not anchors.has(packet.base):return {}
 if not packet.get("seq") is int or packet.seq<=packet.base:return {}
 if packet.has("a4") and not preload("res://scripts/network/snapshot_columns.gd").unpack(packet):return {}
 if packet.has("v3") and not resources.references(packet,false,shared):return {}
 # For a retained refresh, patch a private copy of touched paths and detach
 # the finished state once instead of deep-cloning two entire snapshots.
 var retain:=packet.has("retain")
 if retain and packet.retain!=packet.base:return {}
 var cow:=shared or retain
 baseline=anchors[packet.base].duplicate(not cow)
 sequence=packet.base
 var decoded:=decode(packet,false,cow)
 baseline={};sequence=-1
 if retain and not decoded.is_empty():
  if packet.has("v3") and not valid_specs(decoded):return {}
  # Until the ACK arrives the sender can still use the previous base.
  for key in anchors.keys():
   if key!=packet.base:anchors.erase(key)
  anchors[packet.seq]=decoded
  if packet.has("v3"):resources.remember(decoded,packet.base,false)
  if not shared:return decoded.duplicate(true)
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
func apply_dictionary_patch(target:Dictionary,patch,shared:=false)->bool:
 if not patch is Dictionary or not patch.get("remove") is Array or not patch.get("maps") is Dictionary or not patch.get("set") is Dictionary:return false
 for key in patch.remove:target.erase(key)
 for key in patch.maps:
  if not target.get(key) is Dictionary:target[key]={}
  elif shared:target[key]=target[key].duplicate()
  if not apply_dictionary_patch(target[key],patch.maps[key],shared):return false
 target.merge(patch.set,true)
 return true

func apply_rows(packet:Dictionary,motion:PackedByteArray,shared:bool)->bool:
 var column:=0
 var rows:Dictionary={}
 for row in baseline.get("actors",[]):rows[int(row[0])]=row
 for patch in packet.rows:
  if not patch is Array or patch.size()!=2:return false
  var id:int=int(patch[0])
  if patch[1] is Array:rows[id]=patch[1] if shared else patch[1].duplicate(true)
  elif patch[1] is Dictionary and rows.has(id):
   if shared:rows[id]=rows[id].duplicate()
   for key in patch[1]:
    var i:int=int(key)
    if i<1 or i>=rows[id].size():return false
    if i==1 and patch[1][key]==null and not motion.is_empty():
     var previous=rows[id][1]
     if not previous is PackedByteArray or previous.size()!=WIDTH or column*WIDTH>=motion.size():return false
     rows[id][1]=Fields.read_motion(motion,column,previous)
     column+=1
    elif i in [3,4,5,6] and patch[1][key] is Dictionary:
     if not rows[id][i] is Array:return false
     if shared:rows[id][i]=rows[id][i].duplicate()
     for property in patch[1][key]:
      var j:int=int(property)
      if j<0 or j>=rows[id][i].size():return false
      rows[id][i][j]=patch[1][key][property]
    else:rows[id][i]=patch[1][key]
  else:return false
 if column*WIDTH!=motion.size():return false
 var actors:Array=[]
 if packet.ids==null:
  for old in baseline.actors:actors.append(rows[old[0]])
 else:
  for id in packet.ids:
   if not rows.has(int(id)):return false
   actors.append(rows[int(id)])
 baseline.actors=actors
 return true

static func valid_specs(state: Dictionary) -> bool:
 if state.has("render_weapons") and not state.render_weapons is Dictionary:return false
 if not state.has("authority_state"):return true
 var auth=state.authority_state
 return auth is Dictionary and (not auth.has("salvos") or auth.salvos is Dictionary)
