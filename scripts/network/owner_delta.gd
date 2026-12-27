extends RefCounted
var stream=preload("res://scripts/network/snapshot_delta.gd").new()
# Reliable owner channel only. All values retain their Godot types and precision.
# A full sample resets every lane, so neither a respawn nor a reconnect needs
# the previous equipment shape. Legacy hosts keep the general snapshot codec.
const LANES := ["motion","motor","weapons","visual","skills"]
var previous := {}
var last := -1

# Defer at most one 50 ms tick when only the idle animation and boost age
# advance. Releases, impacts, changed equipment and movement always go out.
func idle(state:Dictionary) -> bool:
 if previous.is_empty() or not state.events.is_empty() or not previous.events.is_empty():return false
 if state.position!=previous.position or state.epoch!=previous.epoch or state.revision!=previous.revision:return false
 if state.transformed!=previous.transformed or state.system!=previous.system:return false
 if state.motion!=previous.motion or state.weapons!=previous.weapons or state.skills!=previous.skills:return false
 if state.motion[0]!=Vector2.ZERO or state.visual[1]!="" or state.visual[4]!="":return false
 for key in ["motor","visual"]:
  var current:Array=state[key]
  var old:Array=previous[key]
  if current.size()!=old.size():return false
  for i in range(1,current.size()):
   if current[i]!=old[i]:return false
 return true

func encode_input(state: Dictionary, sequence: int, full: bool) -> Dictionary:
 var base := -1 if full or previous.is_empty() else last
 var data := [sequence,base,state.position,state.epoch,state.revision,state.transformed,state.system,state.events]
 for key in LANES:
  var values: Array = state[key]
  if base < 0 or values.size() != previous[key].size():
   data.append(values)
   continue
  var old: Array = previous[key]
  var offset := data.size()
  data.append(0)
  var mask := 0
  for i in values.size():
   if typeof(values[i]) != typeof(old[i]) or values[i] != old[i]:
    mask |= 1 << i
    data.append(values[i])
  data[offset] = mask
 # capture() returns a detached tree, retained here until the next send.
 previous = state
 last = sequence
 return {"input_v1":data}

func _decode_input(data: Variant) -> Dictionary:
 if not data is Array or data.size() < 8 + LANES.size(): return {}
 if not data[0] is int or not data[1] is int or data[1] != -1 and data[1] != last: return {}
 if not data[2] is Vector2 or not data[3] is int or not data[4] is int: return {}
 if not data[5] is bool or not data[6] is String or not data[7] is Array: return {}
 var state := {"position":data[2],"epoch":data[3],"revision":data[4],"transformed":data[5],"system":data[6],"events":data[7]}
 var cursor := 8
 for key in LANES:
  if cursor >= data.size(): return {}
  var mask = data[cursor]
  cursor += 1
  if mask is Array:
   if mask.size() > 62: return {}
   state[key] = mask
   continue
  if data[1] < 0 or not mask is int or mask < 0 or not previous.has(key): return {}
  var values: Array = previous[key].duplicate()
  if mask >> values.size() != 0: return {}
  for i in values.size():
   if mask & (1 << i):
    if cursor >= data.size(): return {}
    values[i] = data[cursor]
    cursor += 1
  state[key] = values
 if cursor != data.size(): return {}
 # Host simulation mutates ammo, timers and events after accepting the sample.
 previous = state.duplicate(true)
 last = data[0]
 return state

func reset():
 previous={};last=-1;stream.reset()
func encode(state:Dictionary,sequence:int,full:bool)->Dictionary:
 var row=[0,state.position,{},state.motion,state.weapons,state.visual,state.skills,state.system,state.epoch,state.revision]
 return stream.encode({"seq":sequence,"actors":[row],"motor":state.motor,"events":state.events,"transformed":state.transformed},full)
func decode(packet:Dictionary)->Dictionary:
 if packet.has("input_v1"):return _decode_input(packet.input_v1)
 var snapshot:Dictionary=stream.decode(packet)
 if snapshot.is_empty() or snapshot.get("actors",[]).size()!=1:return {}
 var row:Array=snapshot.actors[0]
 if row.size()!=10:return {}
 return {"position":row[1],"motion":row[3],"weapons":row[4],"visual":row[5],"skills":row[6],"system":row[7],"epoch":row[8],"revision":row[9],"motor":snapshot.motor,"events":snapshot.events,"transformed":snapshot.transformed}
