extends RefCounted
const MAX_RAW := 2097152
static func pack(value: Dictionary) -> String:
 var raw=var_to_bytes(value)
 if raw.size()>MAX_RAW:return ""
 return Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_DEFLATE))
static func unpack(text: String) -> Dictionary:
 if text.length()>120000:return {}
 var raw=Marshalls.base64_to_raw(text).decompress_dynamic(MAX_RAW,FileAccess.COMPRESSION_DEFLATE)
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
