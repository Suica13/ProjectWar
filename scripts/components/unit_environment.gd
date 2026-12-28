extends RefCounted

const SHALLOW := preload("res://scripts/maps/battle_relief.gd").SHALLOW
const GROUND_BODY := 2
const SFS_BODY := 4
const SFS_DECK_Z := 240
const SFS_RIDER_Z := 320


static func water_at(map: Dictionary, point: Vector2) -> bool:
 if map.has("waterTileMask"):
  var x := floori(point.x/float(map.tileWidth)); var y := floori(point.y/float(map.tileHeight))
  return x >= 0 and y >= 0 and x < int(map.columns) and y < int(map.rows) and map.waterTileMask[y*int(map.columns)+x] == "1"
 for region in map.get("dryRegions",[]):
  if Rect2(region.x,region.y,region.width,region.height).has_point(point): return false
 for region in map.get("waterRegions",[]):
  if Rect2(region.x,region.y,region.width,region.height).has_point(point): return true
 return false
static func is_submerged(actor: WarCombatActor) -> bool:
 # Enter the underwater view partway through the shallowest 10-unit descent.
 return actor.over_water and actor.elevation <= SHALLOW*0.5

static func step(actor: WarCombatActor, delta: float) -> void:
 if actor.variable_terrain and actor.terrain_sample_position != actor.position: update_terrain(actor)
 actor.over_water = actor.terrain_water
 # Most grounded units are already at equilibrium. Terrain is still sampled after
 # movement, so shores, flight, boosting and landing enter the full transition path.
 var base := minf(0,actor.relief.ground(actor.position)) if actor.relief != null else (SHALLOW if actor.over_water else 0.0)
 var ground_target := 5.0 if actor.boosting and actor.stun_remaining <= 0 and not actor.motor.tank else 1.0
 ground_target += base
 const AIR_VEHICLES := ["aircraft","ship"]
 var mounted := not actor.sfs_unit.is_empty()
 if not mounted and not actor.cliff_fall and not actor.in_space and not actor.over_water and not actor.submerged and not actor.abilities.flying and actor.motor.vehicle_type not in AIR_VEHICLES and actor.elevation == ground_target and actor.environment_visual_height == actor.elevation and actor.collision_mask == 3:
  actor.vertical_speed=0
  if ground_target==1.0:actor.landing_peak=1.0
  return
 var was_falling: bool = actor.cliff_fall
 var previous: float = actor.elevation
 actor.landing_peak = maxf(actor.landing_peak, previous)
 var vehicle: Dictionary = actor.motor.vehicle
 var flying: bool = mounted or ((actor.abilities.flying or vehicle.get("type", "") in AIR_VEHICLES) and actor.stun_remaining <= 0)
 var floor_height := base+1.0
 if actor.in_space:
  actor.vertical_speed = 0
 elif flying:
  var target := float(actor.abilities.flight_spec.get("height",30)) if actor.abilities.flying else float(vehicle.get("flightHeight",30))
  if mounted: target = float(actor.sfs_unit.vehicleController.flightHeight)
  if actor.relief != null:
   actor.cliff_fall = false
   target = actor.relief.HIGH_AIR - maxf(0,actor.relief.ground(actor.position)) + 1
  actor.vertical_speed = 0
  actor.elevation += clampf(target-previous,-80*delta,45*delta)
 elif actor.cliff_fall:
  var drop: float = actor.cliff_altitude-actor.relief.ground(actor.position)
  actor.landing_peak = maxf(actor.landing_peak,drop+floor_height)
  actor.relief.fall(actor,delta)
 elif actor.over_water and (previous < floor_height or actor.submerged):
  actor.vertical_speed = 0
  actor.elevation = move_toward(previous,floor_height,45*delta)
 elif actor.over_water:
  actor.vertical_speed = maxf(-35,actor.vertical_speed-30*delta)
  actor.elevation = maxf(floor_height,previous+actor.vertical_speed*delta)
  if actor.elevation == floor_height: actor.vertical_speed = 0
 else:
  actor.vertical_speed = 0
  actor.elevation += clampf(ground_target-previous,-80*delta,45*delta)
 var wet := is_submerged(actor)
 if wet != actor.submerged: actor.feedback.emit(actor,"waterTransition",{})
 actor.submerged = wet
 if (previous > floor_height or was_falling) and not actor.cliff_fall and actor.elevation == floor_height and not wet and not actor.in_space:
  actor.feedback.emit(actor,"landing",{"height":maxf(0,actor.landing_peak-floor_height)})
 if not actor.cliff_fall and actor.elevation <= floor_height: actor.landing_peak = floor_height
 if actor.environment_visual_height != actor.elevation:
  actor.environment_visual_height = actor.elevation
  actor.visual.position.y = -actor.elevation
  if actor.relief == null: actor.visual.scale = Vector2.ONE*actor.visual.scale_at_height(actor.elevation)
 var mask := SFS_BODY if mounted else (1 if actor.in_space else (GROUND_BODY if flying else 3))
 if mounted and actor.collision_layer != SFS_BODY: actor.collision_layer = SFS_BODY
 if actor.collision_mask != mask: actor.collision_mask = mask
static func friendly_link(actor: WarCombatActor, viewer: WarCombatActor) -> bool:
 if actor.team != viewer.team or actor.team not in [0,1]: return false
 var world := viewer.get_parent() as WarBattleWorld
 if world == null or world.pilots.abandoned.has(actor.actor_id): return false
 var field = world.strategic
 return field == null or not (field.jammed(viewer.position) or field.jammed(actor.position))

static func silhouette(actor: WarCombatActor, viewer: WarCombatActor) -> bool:
 return actor != viewer and not can_shoot(actor,viewer) and not friendly_link(actor,viewer)

static func can_shoot(actor:WarCombatActor, target:WarCombatActor) -> bool:
 return actor.relief == null or actor.relief.sight(actor,target)

const UNDERWATER := preload("res://shaders/submerged_unit.gdshader")
static var water_materials: Dictionary = {}

# One material per depth, never modify the unit's painted textures. Status
# plates are siblings of the model and keep their own colors.
static func present(actor: WarCombatActor, viewer: WarCombatActor) -> void:
 # The majority of the crowd is dry and visible. Avoid CanvasItem property
 # reads for these units. Relief visibility still follows both positions.
 if actor.relief != null or actor.silhouette:
  actor.silhouette = silhouette(actor,viewer)
  var color := tint(actor,viewer)
  if actor.visual.modulate != color: actor.visual.modulate = color
 if actor.elevation >= 1.0 or actor.in_space:
  if actor.water_shader_depth != 0:
   actor.water_shader_depth = 0
   actor.visual.material = null
  return
 var depth := clampi(roundi(1.0-actor.elevation),0,30)
 if depth == actor.water_shader_depth: return
 actor.water_shader_depth = depth
 var water: ShaderMaterial
 if depth > 0:
  if not water_materials.has(depth):
   water = ShaderMaterial.new()
   water.shader = UNDERWATER
   water.set_shader_parameter("depth",float(depth))
   water_materials[depth] = water
  else:
   water = water_materials[depth]
 actor.visual.material = water

static func tint(actor:WarCombatActor, viewer:WarCombatActor) -> Color:
 if not actor.silhouette:return Color.WHITE
 if actor.submerged != viewer.submerged:return Color(0.08,0.12,0.16,0.42)
 return Color(0.85,0.93,1,0.42)

# Boosting and hovering stay below the 15-unit ground targeting ceiling.
static func airborne(actor: WarCombatActor) -> bool:
 return not actor.in_space and (not actor.sfs_unit.is_empty() or actor.abilities.flying or (actor.elevation > 15.0 and not actor.cliff_fall) or (actor.motor.vehicle_type in ["aircraft","ship"] and actor.stun_remaining <= 0))

static func melee_contact(a: WarCombatActor, b: WarCombatActor) -> bool:
 if airborne(a) != airborne(b):return false
 return a.relief == null or airborne(a) or absf(a.relief.combat_height(a)-a.relief.combat_height(b)) <= a.relief.STEP

static func mobility_medium(actor: WarCombatActor) -> String:
 if actor.in_space: return "space"
 if actor.motor.airborne_vehicle: return "air"
 if actor.submerged: return "water"
 return "air" if actor.abilities.flying else "ground"

static func mobility(actor: WarCombatActor) -> float:
 var key := mobility_medium(actor)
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
 var point := actor.position
 if point == actor.terrain_sample_position: return
 actor.terrain_sample_position = point
 # The previous raster cell is still valid for small steps. Region-based
 # shorelines are deliberately never cached across different coordinates.
 if actor.terrain_sample_bounds.has_point(point): return
 var map: Dictionary = Session.city
 var cell := Vector2i(floori(point.x/float(map.tileWidth)), floori(point.y/float(map.tileHeight)))
 var tiled := map.has("waterTileMask")
 # Region shorelines can cross a tile. Only raster masks are constant inside it.
 if not tiled: actor.terrain_water = water_at(map, point)
 if cell == actor.terrain_cell: return
 if tiled or map.get("waterRegions",[]).is_empty():
  var span := Vector2(map.tileWidth,map.tileHeight)
  actor.terrain_sample_bounds = Rect2(Vector2(cell)*span,span)
 actor.terrain_cell = cell
 actor.terrain_kind = "ground"
 if cell.x < 0 or cell.y < 0 or cell.x >= int(map.columns) or cell.y >= int(map.get("rows", 0)):
  if tiled: actor.terrain_water = false
  return
 var index := cell.y*int(map.columns)+cell.x
 if tiled: actor.terrain_water = map.waterTileMask[index] == "1"
 var mountain: String = map.get("mountainTileMask", "")
 var forest: String = map.get("forestTileMask", "")
 if not mountain.is_empty() and mountain[index] == "1": actor.terrain_kind = "mountain"
 elif not forest.is_empty() and forest[index] == "1": actor.terrain_kind = "forest"
