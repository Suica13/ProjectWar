from pathlib import Path
p=Path('scripts/session.gd');s=p.read_text('utf-8-sig');s=s.replace('var city: Dictionary','var map_catalog: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/maps/catalog.json"))\nvar city: Dictionary');s += '''
func select_map(id: String) -> void:
	var path := "res://data/maps/" + id + ".json"
	if not FileAccess.file_exists(path): return
	city = JSON.parse_string(FileAccess.get_file_as_string(path))
	room["map"] = id
	room["spawn"] = 1
	MapCache.set_map(city)
''';p.write_text(s,'utf-8')
p=Path('scripts/ui/map_cache.gd');s=p.read_text('utf-8-sig').replace('var factor := 0.2','var factor := 1920.0 / float(map.width)\n  if map.get("environment", "") == "space": preload("res://scripts/maps/orbital_terrain.gd").paint(painter,map,factor)');s+='''
func set_map(value: Dictionary) -> void:
 map = value
 world = null; snapshot.clear(); destroyed.clear(); points = map.points.duplicate(true)
 atlas.size = Vector2i(1920, int(1920.0 * float(map.height) / float(map.width)))
 painter.queue_redraw(); atlas.render_target_update_mode = SubViewport.UPDATE_ONCE
 revision += 1
''';p.write_text(s,'utf-8')
p=Path('scripts/deployment_map.gd');s=p.read_text('utf-8-sig').replace('Vector2(9600,6000)','Vector2(map.width,map.height)').replace('Vector2(9600, 6000)','Vector2(map.width, map.height)').replace('size.x / 9600.0, size.y / 6000.0','size.x / float(map.width), size.y / float(map.height)').replace('cached_revision = cache.revision; queue_redraw()','cached_revision = cache.revision; map = cache.map; queue_redraw()');p.write_text(s,'utf-8')
p=Path('scripts/ui/offline_room.gd');s=p.read_text('utf-8-sig');s=s.replace(' if Session.room.is_empty(): Session.create_room()',''' if Session.room.is_empty(): Session.create_room()
 var maps := OptionButton.new(); maps.name = "MapSelector"
 settings.add_child(maps); settings.move_child(maps,settings.get_node("MapName").get_index())
 for item in Session.map_catalog: maps.add_item(item.name)
 for index in range(Session.map_catalog.size()):
  if Session.map_catalog[index].id == Session.room.get("map", "NEWCITY_01"): maps.select(index)
 maps.item_selected.connect(func(index):
  Session.select_map(Session.map_catalog[index].id)
  settings.get_node("MapName").text = Session.city.name
  refresh())
 Session.select_map(Session.room.get("map", "NEWCITY_01"))
 settings.get_node("MapName").text = Session.city.name''');s=s.replace('阵营战 / [M] 新都市','阵营战 / %s');# find static bottom later
p.write_text(s,'utf-8')
Path('scripts/maps').mkdir(exist_ok=True)
Path('scripts/maps/orbital_terrain.gd').write_text('''extends RefCounted
# Same seeded stars as paintPvpTerrain; commands are cached by CanvasItem.
static func paint(canvas: CanvasItem, map: Dictionary, factor: float = 1.0):
 canvas.draw_rect(Rect2(Vector2.ZERO, Vector2(map.width,map.height)*factor),Color("080e19"))
 var seed_value: int = 8123
 var count := roundi(1400.0*float(map.width)*float(map.height)/(6400.0*4200.0))
 for i in range(count):
  seed_value = (seed_value*1664525+1013904223)&0xffffffff
  var x := float(seed_value)/4294967296.0*float(map.width)
  seed_value = (seed_value*1664525+1013904223)&0xffffffff
  var y := float(seed_value)/4294967296.0*float(map.height)
  seed_value = (seed_value*1664525+1013904223)&0xffffffff
  var radius := float(seed_value)/4294967296.0*2+1
  canvas.draw_rect(Rect2(Vector2(x,y)*factor,Vector2.ONE*radius*2*factor),Color("526274") if i%9 else Color("9daeb9"))
''','utf-8')
p=Path('scripts/city_map.gd');s=p.read_text('utf-8-sig').replace('func _draw() -> void:','func _draw() -> void:\n\tif Session.city.get("environment", "") == "space": preload("res://scripts/maps/orbital_terrain.gd").paint(self,Session.city)');p.write_text(s,'utf-8')
# Independent height controller: runs despite stun/action locks.
Path('scripts/components/unit_environment.gd').write_text('''extends RefCounted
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
''','utf-8')
p=Path('scripts/components/unit_abilities.gd');s=p.read_text('utf-8-sig');start=s.index('\tvar vehicle: Dictionary = actor.model.unit.get("vehicleController", {})',s.index('func step'));end=s.index('func _system_visual',start);s=s[:start]+s[end:];p.write_text(s,'utf-8')
p=Path('scripts/combat_actor.gd');s=p.read_text('utf-8-sig').replace('var elevation := 1.0','''const Environment = preload("res://scripts/components/unit_environment.gd")
var vertical_speed := 0.0
var submerged := false
var over_water := false
var in_space := false
var silhouette := false
var elevation := 1.0''').replace('func restore() -> void:','func restore() -> void:\n\tvertical_speed = 0; submerged = false; over_water = false; silhouette = false; in_space = Session.city.get("environment", "") == "space"').replace('\tarsenal.step(delta)','\tEnvironment.step(self,delta)\n\tarsenal.step(delta)').replace('if Session.settings.shadows:','if Session.settings.shadows and not submerged and not silhouette and not in_space:');s=s.replace('\tvar color := Color("69d6ef")','\tif silhouette: return\n\tvar color := Color("69d6ef")');p.write_text(s,'utf-8')
p=Path('scripts/components/unit_motor.gd');s=p.read_text('utf-8-sig').replace('speed *= actor.abilities.speed_multiplier()','speed *= actor.abilities.speed_multiplier() * (1.25 if actor.in_space else 1.0)').replace('\tactor.velocity = actor.velocity.lerp','\tif actor.in_space: tau *= 2.0 * (1.25 if vehicle.get("type", "") == "aircraft" else (1.1 if vehicle.get("type", "") == "ship" else 1.0))\n\tactor.velocity = actor.velocity.lerp').replace('*consumption)', '*consumption*(0.75 if actor.in_space else 1.0))');p.write_text(s,'utf-8')
