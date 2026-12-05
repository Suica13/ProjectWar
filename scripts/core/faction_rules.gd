extends RefCounted
static var definition: Dictionary = {}
static func data() -> Dictionary:
 if definition.is_empty(): definition = JSON.parse_string(FileAccess.get_file_as_string("res://data/factions.json"))
 return definition
static func matches(tags: Array, key: String) -> bool:
 if key.is_empty(): return true
 for group in data().groups:
  if group.id == key: return group.members.any(func(member): return member.id in tags)
 return key in tags
static func options() -> Array:
 var result: Array = [{"id":"", "name":"全部阵营"}]
 for group in data().groups:
  result.append({"id":group.id, "name":group.name})
  for member in group.members: result.append({"id":member.id, "name":"  └ " + member.name})
 return result
static func team_key(rules: Dictionary, team: int) -> String:
 if rules.get("submode", "order") == "UC0079": return "EFSF" if team == 0 else "ZEON"
 return "order" if team == 0 else "rebellion"
static func title(key: String) -> String:
 for group in data().groups:
  if group.id == key: return group.name
  for member in group.members:
   if member.id == key: return member.name
 return key
