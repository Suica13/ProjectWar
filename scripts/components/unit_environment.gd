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
static func step(actor, delta: float) -> void:
 actor.in_space = Session.city.get("environment", "") == "space"
 actor.over_water = water_at(Session.city,actor.position)
 var previous: float = actor.elevation
 var vehicle: Dictionary = actor.model.unit.get("vehicleController",{})
 var flying: bool = (actor.abilities.flying or vehicle.get("type", "") in ["aircraft","ship"]) and actor.stun_remaining <= 0
 var floor_height := -15.0 if actor.over_water else 1.0
 if actor.in_space:
  actor.vertical_speed = 0
 elif flying:
  var target := float(actor.abilities.find_type(["flight"]).get("height",30)) if actor.abilities.flying else float(vehicle.get("flightHeight",30))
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
 if previous > floor_height and actor.elevation == floor_height and not wet and not actor.in_space: actor.feedback.emit(actor,"landing",{})
 actor.visual.position.y = -actor.elevation
 actor.visual.scale = Vector2.ONE*2.6*clampf(1+(actor.elevation-1)*0.008,0.85,1.65)
 actor.collision_mask = 2 if flying or actor.in_space else 3
static func silhouette(actor, viewer) -> bool:
 return actor != viewer and (actor.submerged != viewer.submerged or (not actor.in_space and actor.elevation >= 30 and viewer.elevation < 30))

static func mobility(actor) -> float:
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
