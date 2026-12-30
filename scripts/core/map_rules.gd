extends RefCounted
const HQ_STRENGTH_SHARE := 0.5
const FORTRESS := "maps/pvp/hq-fortress.png"
const FORTRESS_SCALE := 0.9
const FORTRESS_RUIN := "maps/pvp/hq-fortress-ruin.png"
const CONTROL_POINT := "maps/pvp/control-ground.png"
const LEGACY_POINT_ART := ["maps/PVP_HK_01/ControlPoint_A.png", "maps/PVP_HK_01/ControlPoint_A_Light.png"]

# Derive art from the objective positions, even on maps baked without point sprites.
# The battle renderer and tactical cache must never mutate the shared map data.
static func battlefield_sprites(map: Dictionary) -> Array:
 var items: Array = map.sprites.filter(func(item): return item.file not in LEGACY_POINT_ART)
 for point in map.points:
  var size := minf(280.0 * float(map.get("battleScale",1.0)), float(point.get("radius", 180)) * 1.4)
  items.append({"file":CONTROL_POINT, "x":point.x, "y":point.y,
   "width":size, "height":size, "pointId":point.id})
 return items

static func base_scale(base: Dictionary) -> float:
 var size := FORTRESS_SCALE if base.id != "supply" and base.get("file",FORTRESS)==FORTRESS else 1.0
 return size * float(base.get("battleScale", 1.0))

static func base_ruin(map: Dictionary, base: Dictionary) -> String:
 if base.has("ship"): return base.destroyedFile
 if map.get("environment") == "space": return ""
 if base.id == "supply": return "maps/pvp/supply-ruin.png"
 return FORTRESS_RUIN if base.get("file",FORTRESS) == FORTRESS else ""

# Screen-space direction of the light rays (and cast shadows), clockwise from up.
const DEFAULT_LIGHT_ANGLE := -10.0

static func shadow_direction(map: Dictionary) -> Vector2:
 return Vector2.UP.rotated(deg_to_rad(float(map.get("lightAngle", DEFAULT_LIGHT_ANGLE))))

# Hours use simulation time so pause, reconnect and authority changes share one clock.
class BattleClock:
 const HOURS := {"dawn":6.0,"day":12.0,"dusk":18.0,"night":0.0}
 const DAY := Vector3.ONE
 const NIGHT := Vector3(0.19,0.255,0.395)
 const DAWN := Vector3(0.86,0.72,0.76)
 const DUSK := Vector3(1.0,0.69,0.51)
 var start_hour := 12.0
 var cycle_seconds := 0.0

 func _init(map: Dictionary, battle: Dictionary = {}) -> void:
  if map.get("environment") == "space": return
  var time := str(map.get("timeOfDay","day")).strip_edges().to_lower()
  if time == "random":
   # Separate stream so the weather roll doesn't also determine the time.
   var clock_rng := RandomNumberGenerator.new()
   if battle.has("seed"): clock_rng.seed = int(battle.seed) ^ 0x434C4F43
   else: clock_rng.randomize()
   start_hour = clock_rng.randi_range(0,1439) / 60.0
  elif HOURS.has(time):
   start_hour = HOURS[time]
  else:
   var parts := time.split(":")
   if parts.size() == 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
    var h := int(parts[0])
    var m := int(parts[1])
    if h >= 0 and h < 24 and m >= 0 and m < 60: start_hour = h + m / 60.0
  if map.get("timeMode","fixed") == "cycle":
   cycle_seconds = float(map.get("dayLengthSeconds",600.0))
   if not is_finite(cycle_seconds) or cycle_seconds < 1.0: cycle_seconds = 600.0

 func hour(elapsed: float) -> float:
  if cycle_seconds == 0: return start_hour
  return fposmod(start_hour + 24.0 * maxf(elapsed,0) / cycle_seconds,24.0)

 func period(elapsed: float) -> String:
  var h := hour(elapsed)
  if h < 4.5 or h >= 19.5: return "night"
  if h < 7.5: return "dawn"
  return "day" if h < 16.5 else "dusk"

 func tint(elapsed: float) -> Vector3:
  var h := hour(elapsed)
  if h < 4 or h >= 20: return NIGHT
  if h < 6: return NIGHT.lerp(DAWN,smoothstep(4,6,h))
  if h < 8: return DAWN.lerp(DAY,smoothstep(6,8,h))
  if h < 16: return DAY
  if h < 18: return DAY.lerp(DUSK,smoothstep(16,18,h))
  return DUSK.lerp(NIGHT,smoothstep(18,20,h))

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

static func catalog(include_wip: bool = OS.has_feature("editor")) -> Array:
 var entries: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/maps/catalog.json"))
 if not include_wip:
  return entries.filter(func(item): return not item.get("wip",false))
 return entries

static func map_label(item: Dictionary) -> String:
 var title := String(TranslationServer.translate(item.name))
 if item.get("wip",false) and not "WIP" in title: title += " [WIP]"
 return title

static func team_capacity(map_id: String, include_wip: bool = OS.has_feature("editor")) -> int:
 if map_id in ["TRAINING",preload("res://scripts/core/battle_modes.gd").ADVANCE_MAP]:return 18
 for map in catalog(include_wip):
  if map.id == map_id:
   if str(map.name).begins_with("[S]"): return 9
   if str(map.name).begins_with("[L]"): return 25
   return 18
 return 0

# Display labels are independent of simulation/network IDs and capture ownership.
static func marker_label(map: Dictionary, point: Dictionary) -> String:
 if map.get("training",false) or map.has("sectors"):return str(point.get("name",point.id))
 var team_bases: Array = []
 for base in map.get("bases", []):
  if str(base.id) == str(point.id):
   if map.get("id")=="PVP_NY_1":return {"X":"Z","Z":"X"}.get(base.name,base.name)
   for candidate in map.bases:
    if int(candidate.owner) == int(base.owner): team_bases.append(candidate)
   team_bases.sort_custom(func(a, b): return int(a.get("number", 0)) < int(b.get("number", 0)))
   for index in range(team_bases.size()):
    if str(team_bases[index].id) == str(point.id):
     return String.chr((90 - index) if int(base.owner) == 1 else (65 + index))
 for index in range(map.get("points", []).size()):
  if str(map.points[index].id) == str(point.id): return str(index + 1)
 return str(point.get("name", point.get("id", "")))
