extends RefCounted
static func team_capacity(map_id: String) -> int:
 var catalog = JSON.parse_string(FileAccess.get_file_as_string("res://data/maps/catalog.json"))
 for map in catalog:
  if map.id == map_id:
   if str(map.name).begins_with("[S]"): return 9
   if str(map.name).begins_with("[L]"): return 25
   return 18
 return 0
