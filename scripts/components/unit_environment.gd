extends RefCounted
static func water_at(map: Dictionary, point: Vector2) -> bool:
 if map.has("waterTileMask"):
  var x := floori(point.x/float(map.tileWidth)); var y := floori(point.y/float(map.tileHeight))
  return x >= 0 and y >= 0 and x < int(map.columns) and y < int(map.rows) and map.waterTileMask[y*int(map.columns)+x] == "1"
 for region in map.get("dryRegions",[]):
  if Rect2(region.x,region.y,region.width,region.height).has_point(point): return false
 for region in map.get("waterRegions",[]):
  if Rect2(region.x,region.y,region.width,region.height).has_point(point): return true
 return false
static func step(actor: WarCombatActor, delta: float) -> void:
 if actor.variable_terrain and actor.terrain_sample_position != actor.position: update_terrain(actor)
 actor.over_water = actor.terrain_water
 # Most grounded units are already at equilibrium. Terrain is still sampled after
 # movement, so shores, flight, boosting and landing enter the full transition path.
 var ground_target := 5.0 if actor.boosting and actor.stun_remaining <= 0 and not actor.motor.tank else 1.0
 if not actor.in_space and not actor.over_water and not actor.submerged and not actor.abilities.flying and actor.motor.vehicle_type not in ["aircraft","ship"] and actor.elevation == ground_target and actor.environment_visual_height == actor.elevation and actor.collision_mask == 3:
  actor.vertical_speed=0
  if ground_target==1.0:actor.landing_peak=1.0
  return
 var previous: float = actor.elevation
 actor.landing_peak = maxf(actor.landing_peak, previous)
 var vehicle: Dictionary = actor.motor.vehicle
 var flying: bool = (actor.abilities.flying or vehicle.get("type", "") in ["aircraft","ship"]) and actor.stun_remaining <= 0
 var floor_height := -15.0 if actor.over_water else 1.0
 if actor.in_space:
  actor.vertical_speed = 0
 elif flying:
  var target := float(actor.abilities.flight_spec.get("height",30)) if actor.abilities.flying else float(vehicle.get("flightHeight",30))
  actor.vertical_speed = 0
  actor.elevation += clampf(target-previous,-80*delta,45*delta)
 elif actor.over_water:
  actor.vertical_speed = maxf(-35,actor.vertical_speed-30*delta)
  actor.elevation = maxf(floor_height,previous+actor.vertical_speed*delta)
  if actor.elevation == floor_height: actor.vertical_speed = 0
 else:
  actor.vertical_speed = 0
  var target := 5.0 if actor.boosting and actor.stun_remaining <= 0 and not actor.motor.tank else 1.0
  actor.elevation += clampf(target-previous,-80*delta,45*delta)
 var wet: bool = actor.over_water and actor.elevation <= -15
 if wet != actor.submerged: actor.feedback.emit(actor,"waterTransition",{})
 actor.submerged = wet
 if previous > floor_height and actor.elevation == floor_height and not wet and not actor.in_space:
  actor.feedback.emit(actor,"landing",{"height":maxf(0,actor.landing_peak-floor_height)})
 if actor.elevation <= floor_height: actor.landing_peak = floor_height
 if actor.environment_visual_height != actor.elevation:
  actor.environment_visual_height = actor.elevation
  actor.visual.position.y = -actor.elevation
  actor.visual.scale = Vector2.ONE*2.6*clampf(1+(actor.elevation-1)*0.008,0.85,1.65)
 var mask := 1 if actor.in_space else (2 if flying else 3)
 if actor.collision_mask != mask: actor.collision_mask = mask
static func silhouette(actor: WarCombatActor, viewer: WarCombatActor) -> bool:
 return actor != viewer and actor.submerged != viewer.submerged

# Boosting and hovering stay below the 15-unit ground targeting ceiling.
static func airborne(actor: WarCombatActor) -> bool:
 return not actor.in_space and (actor.abilities.flying or actor.elevation > 15.0 or (actor.motor.vehicle_type in ["aircraft","ship"] and actor.stun_remaining <= 0))

static func melee_contact(a: WarCombatActor, b: WarCombatActor) -> bool:
 return airborne(a) == airborne(b)

static func mobility(actor: WarCombatActor) -> float:
 var key := "space" if actor.in_space else ("water" if actor.submerged else ("air" if actor.abilities.flying else "ground"))
 if key == "ground":
  var map: Dictionary = Session.city
  var x := floori(actor.position.x/float(map.tileWidth)); var y := floori(actor.position.y/float(map.tileHeight))
  if x >= 0 and y >= 0 and x < int(map.columns) and y < int(map.get("rows",0)):
   for terrain in ["mountain","forest"]:
    var mask: String = map.get(terrain+"TileMask","")
    if not mask.is_empty() and mask[y*int(map.columns)+x] == "1": key = terrain; break
 var stats: Dictionary = actor.model.unit.get("stats",{}).get("adaptability",actor.model.unit.get("sourceStats",{}).get("adaptability",{}))
 return maxf(0,float(stats.get(key,100)))/100.0

static func update_terrain(actor: WarCombatActor) -> void:
 if actor.position == actor.terrain_sample_position: return
 actor.terrain_sample_position = actor.position
 var map: Dictionary = Session.city
 var cell := Vector2i(floori(actor.position.x/float(map.tileWidth)), floori(actor.position.y/float(map.tileHeight)))
 if cell == actor.terrain_cell:
  if not map.has("waterTileMask"): actor.terrain_water = water_at(map, actor.position)
  return
 actor.terrain_cell = cell
 actor.terrain_water = water_at(map, actor.position)
 actor.terrain_kind = "ground"
 if cell.x < 0 or cell.y < 0 or cell.x >= int(map.columns) or cell.y >= int(map.get("rows", 0)): return
 var index := cell.y*int(map.columns)+cell.x
 var mountain: String = map.get("mountainTileMask", "")
 var forest: String = map.get("forestTileMask", "")
 if not mountain.is_empty() and mountain[index] == "1": actor.terrain_kind = "mountain"
 elif not forest.is_empty() and forest[index] == "1": actor.terrain_kind = "forest"
