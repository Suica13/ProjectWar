extends RefCounted
const MAX_RAW := 2097152
static func pack(value: Dictionary) -> String:
 var raw=var_to_bytes(value)
 if raw.size()>MAX_RAW:return ""
 return Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_DEFLATE))
# A raw DEFLATE block can never begin with 0xff (reserved block type).
# Use Zstd only on negotiated, large host snapshots. Small input packets
# and guest updates remain smaller with DEFLATE.
const ZSTD:=255
static func pack_state(value:Dictionary,fast:bool)->String:
 if not fast:return pack(value)
 var raw:=var_to_bytes(value)
 if raw.size()>MAX_RAW:return ""
 var bytes:=PackedByteArray()
 bytes.resize(5)
 bytes[0]=ZSTD
 bytes.encode_u32(1,raw.size())
 bytes.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
 return Marshalls.raw_to_base64(bytes)

static func unpack(text: String) -> Dictionary:
 if text.length()>120000:return {}
 var bytes:=Marshalls.base64_to_raw(text)
 if bytes.is_empty():return {}
 var raw:PackedByteArray
 if bytes[0]==ZSTD:
  if bytes.size()<=5:return {}
  var size:=bytes.decode_u32(1)
  if size<1 or size>MAX_RAW:return {}
  raw=bytes.slice(5).decompress(size,FileAccess.COMPRESSION_ZSTD)
  if raw.size()!=size:return {}
 else:
  raw=bytes.decompress_dynamic(MAX_RAW,FileAccess.COMPRESSION_DEFLATE)
 if raw.is_empty():return {}
 var value=bytes_to_var(raw) # Objects are never deserialized.
 return value if value is Dictionary else {}
static func clean(value):
 if value is Object:return null
 if value is Dictionary:
  var result={}
  for key in value:
   if key is String or key is int:result[key]=clean(value[key])
  return result
 if value is Array:return value.map(clean)
 return value

# Burst jobs share immutable weapon data, but have independent delays,
# charges and guidance. Stable keys let subsequent deltas send just timers.
static func pool_salvos(snapshot:Dictionary)->Dictionary:
 var actions:Dictionary=snapshot.authority_state.get("actions",{})
 var pooled:=actions.duplicate()
 var specs:={}
 for id in actions:
  var jobs:Array=actions[id].get("jobs",[])
  if jobs.is_empty():continue
  var saved:Array=[]
  var previous:Dictionary={}
  var key:=0
  for job in jobs:
   var payload:Dictionary=job.payload
   if saved.is_empty() or not is_same(previous,payload):
    previous=payload
    key=hash(payload)
    while specs.has(key) and specs[key]!=payload:key+=1
    specs[key]=payload
   var entry:Dictionary=job.duplicate()
   entry.payload=key
   saved.append(entry)
  var action:Dictionary=actions[id].duplicate()
  action.jobs=saved
  pooled[id]=action
 if specs.is_empty():return snapshot
 var result:=snapshot.duplicate()
 result.authority_state=snapshot.authority_state.duplicate()
 result.authority_state.actions=pooled
 result.authority_state.salvos=specs
 return result

# Expand after the decoder has frozen its anchor. A takeover (even by an
# older peer) must always receive ordinary, complete job payloads.
static func expand_salvos(snapshot:Dictionary)->bool:
 var recovery=snapshot.get("authority_state")
 if not recovery is Dictionary or not recovery.has("salvos"):return true
 var specs=recovery.salvos
 if not specs is Dictionary or not recovery.get("actions") is Dictionary:return false
 for action in recovery.actions.values():
  if not action is Dictionary or not action.get("jobs") is Array:return false
  for job in action.jobs:
   if not job is Dictionary or not job.get("payload") is int or not specs.get(job.payload) is Dictionary:return false
   job.payload=specs[job.payload]
 recovery.erase("salvos")
 return true
