extends RefCounted
const HQ_STRENGTH_SHARE := 0.5

# Screen-space direction of the light rays (and cast shadows), clockwise from up.
const DEFAULT_LIGHT_ANGLE := -10.0

static func shadow_direction(map: Dictionary) -> Vector2:
 return Vector2.UP.rotated(deg_to_rad(float(map.get("lightAngle", DEFAULT_LIGHT_ANGLE))))

# Keep the weather roll independent of gameplay RNG. The room seed also
# survives reconnects and host migration.
static func battle_weather(map:Dictionary, battle:Dictionary) -> String:
 if map.get("environment") == "space": return "clear"
 var choices := str(map.get("weather","clear")).split(",",false)
 if choices.is_empty(): return "clear"
 if choices.size()==1: return choices[0].strip_edges()
 var rng := RandomNumberGenerator.new()
 if battle.has("seed"): rng.seed = int(battle.seed)
 else: rng.randomize()
 return choices[rng.randi_range(0,choices.size()-1)].strip_edges()

static func team_capacity(map_id: String) -> int:
 if map_id=="TRAINING":return 18
 var catalog = JSON.parse_string(FileAccess.get_file_as_string("res://data/maps/catalog.json"))
 for map in catalog:
  if map.id == map_id:
   if str(map.name).begins_with("[S]"): return 9
   if str(map.name).begins_with("[L]"): return 25
   return 18
 return 0

# Display labels are independent of simulation/network IDs and capture ownership.
static func marker_label(map: Dictionary, point: Dictionary) -> String:
 if map.get("training",false):return str(point.get("name",point.id))
 var team_bases: Array = []
 for base in map.get("bases", []):
  if str(base.id) == str(point.id):
   for candidate in map.bases:
    if int(candidate.owner) == int(base.owner): team_bases.append(candidate)
   team_bases.sort_custom(func(a, b): return int(a.get("number", 0)) < int(b.get("number", 0)))
   for index in range(team_bases.size()):
    if str(team_bases[index].id) == str(point.id):
     return String.chr((90 - index) if int(base.owner) == 1 else (65 + index))
 for index in range(map.get("points", []).size()):
  if str(map.points[index].id) == str(point.id): return str(index + 1)
 return str(point.get("name", point.get("id", "")))
