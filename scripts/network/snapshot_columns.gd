extends RefCounted
# Transpose common authority patches on the wire only. Neither prediction
# state nor a migration checkpoint ever sees the column layout.
const FIELDS := ["motor", "health", "environment", "jobs", "clash_ready"]
const MAX_ACTORS := 512
const EMPTY := {}

static func pack(packet: Dictionary) -> void:
 var actions: Dictionary = packet.maps.get("authority_state", EMPTY).get("maps", EMPTY).get("actions", EMPTY).get("maps", EMPTY)
 if actions.size() < 8 or actions.size() > MAX_ACTORS: return
 var masks := PackedByteArray()
 var ids := PackedInt32Array()
 var columns := []
 for field in FIELDS: columns.append([])
 for id in actions:
  if not id is int or id < 0 or id >= MAX_ACTORS: continue
  var change: Dictionary = actions[id]
  var values: Dictionary = change.set
  if not change.remove.is_empty() or not change.maps.is_empty(): continue
  var mask := 0
  var count := 0
  for i in FIELDS.size():
   if values.has(FIELDS[i]):
    mask |= 1 << i
    count += 1
  if count != values.size() or count == 0: continue
  ids.append(id)
  masks.append(mask)
  for i in FIELDS.size():
   if mask & (1 << i): columns[i].append(values[FIELDS[i]])
 if ids.size() < 8: return
 for id in ids: actions.erase(id)
 packet.a4 = [ids, masks, columns]

static func unpack(packet: Dictionary) -> bool:
 var data = packet.a4
 if not data is Array or data.size() != 3 or not data[0] is PackedInt32Array or not data[1] is PackedByteArray or not data[2] is Array: return false
 var ids: PackedInt32Array = data[0]
 var masks: PackedByteArray = data[1]
 var columns: Array = data[2]
 if ids.size() > MAX_ACTORS or ids.size() != masks.size() or columns.size() != FIELDS.size(): return false
 var actions = packet
 for field in ["maps", "authority_state", "maps", "actions", "maps"]:
  actions = actions.get(field)
  if not actions is Dictionary: return false
 var cursors := PackedInt32Array()
 cursors.resize(FIELDS.size())
 for column in columns:
  if not column is Array: return false
 for n in ids.size():
  var id := ids[n]
  var mask := masks[n]
  if id < 0 or id >= MAX_ACTORS or actions.has(id) or mask == 0 or mask >= 1 << FIELDS.size(): return false
  var values := {}
  for i in FIELDS.size():
   if mask & (1 << i):
    if cursors[i] >= columns[i].size(): return false
    values[FIELDS[i]] = columns[i][cursors[i]]
    cursors[i] += 1
  actions[id] = {"set":values, "maps":{}, "remove":[]}
 for i in FIELDS.size():
  if cursors[i] != columns[i].size(): return false
 packet.erase("a4")
 return true
