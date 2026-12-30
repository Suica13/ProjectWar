extends Node2D
const NYRubble = preload("res://scripts/maps/ny_rubble.gd")
const Relief = preload("res://scripts/maps/battle_relief.gd")
var relief: Relief
var control_points: Array = []
var coverage := Node2D.new()
var coverage_markers:Dictionary={}
var point_beacons: Dictionary = {}
var buildings: Dictionary = {}
var tower_sites: Array[Dictionary] = []
const FortressRules := preload("res://scripts/core/map_rules.gd")
const FORTRESS := FortressRules.FORTRESS
# Roof pad centers in the 540-unit headquarters footprint.
const Plans := preload("res://scripts/maps/field_structures.gd")
const PADS := [Vector2(-196,-202),Vector2(196,-202),Vector2(-196,89),Vector2(196,89)]
const BUILDING_CELL:=512.0
var building_cells:Dictionary={}
var navigation_occupancy:=PackedInt32Array()
# Conservative broad phase for collision layer 1. Keep cells occupied
# after destruction: physics removes the corresponding bodies deferred.
var shot_cells := PackedByteArray()
var friendly_base_exclusions: Dictionary = {0: [], 1: []}
var building_sprites: Dictionary = {}
var building_shadows: Node2D
var orbital_cover: ShaderMaterial
var outlines := preload("res://scripts/rendering/cover_outline.gd").new()
var snow_ground: ShaderMaterial
var snow_roofs: ShaderMaterial
var snow_ruins: ShaderMaterial
var _fresh_ruins: Array[Dictionary] = []
var snow_trees: ShaderMaterial
var canopies: Array[CanvasItem] = []
var street: Node2D
var shadow_direction: Vector2
var use_prop_atlas := not "--loose-props" in OS.get_cmdline_user_args()
var props := preload("res://scripts/rendering/map_prop_atlas.gd").new()
signal building_destroyed(point)
signal structure_loss(building)
signal defense_hit(building, attacker, weapon)
signal headquarters_hit(id, team, damage, attacker, weapon)
signal headquarters_destroyed(id, team, attacker)

const CELL := 80.0
var grid := AStarGrid2D.new()
var walls: Array[Rect2] = []

func _ready() -> void:
	relief = Relief.for_map(Session.city)
	shadow_direction = preload("res://scripts/core/map_rules.gd").shadow_direction(Session.city)
	coverage.name = "ObjectiveCoverage"; coverage.z_index = 3; add_child(coverage)
	coverage.draw.connect(_draw_coverage)
	grid.region = Rect2i(0, 0, ceili(Session.city.width / CELL), ceili(Session.city.height / CELL))
	grid.cell_size = Vector2.ONE * CELL
	grid.offset = Vector2.ONE * CELL / 2
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	# Uniform-cost maps measured faster with JPS; city/orbit retain ordinary A*.
	grid.jumping_enabled = Session.city.id in ["DENSE_FOREST", "DOANS_ISLAND"]
	grid.update()
	if relief != null: relief.mark_cliffs(grid)
	navigation_occupancy.resize(grid.region.size.x*grid.region.size.y);navigation_occupancy.fill(0)
	shot_cells.resize(navigation_occupancy.size())
	for chunk in Session.city.terrainChunks if LobbyClient.worker_ticket.is_empty() else []:
		var sprite := Sprite2D.new()
		if Session.city.id == "ORBITAL_FRONT_3BASE": sprite.name = "StarChunk_"+str(chunk.file.get_file().get_basename())
		sprite.texture = load("res://assets/" + chunk.file)
		sprite.centered = false
		sprite.position = Vector2(chunk.x, chunk.y)
		sprite.flip_h=chunk.get("flip_x",false);sprite.flip_v=chunk.get("flip_y",false)
		sprite.region_enabled = true
		var padding := float(chunk.get("padding", 0))
		var pixels := sprite.texture.get_size() - Vector2.ONE * padding * 2
		sprite.region_rect = Rect2(Vector2.ONE * padding, pixels)
		sprite.scale = Vector2(chunk.width, chunk.height) / pixels
		sprite.region_filter_clip_enabled = true
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(sprite)
	var map_sprites: Array = FortressRules.battlefield_sprites(Session.city) if LobbyClient.worker_ticket.is_empty() else []
	var map_obstacles: Array = Session.city.obstacles.duplicate()
	for base in Session.city.bases:
		var id := "hq-" + str(base.id)
		var base_scale := FortressRules.base_scale(base)
		var file: String = base.get("file", "units/Medea/textures/Medea_Body_1.png" if base.id=="supply" else FORTRESS)
		if file == FORTRESS and Session.city.get("environment","ground") != "space":
			for i in PADS.size():
				var center: Vector2 = Vector2(base.x,base.y)+PADS[i]*base_scale
				var site := {"id":id+"-mg-"+str(i),"parent_hq":id,"mountScale":2.5*base_scale,"owner":base.owner,"x":center.x,"y":center.y,
					"width":76*base_scale,"height":76*base_scale,"hp":Plans.BASE_TURRET_HP,"rest":PADS[i].angle()}
				tower_sites.append(site)
				map_obstacles.append(site)
			_add_front_walls(base,id,map_obstacles,map_sprites)
		map_sprites.append({"file":file, "shadowLength":52*base_scale if file == FORTRESS else 0,
			"x": base.x, "y": base.y, "width": base.get("width",540)*base_scale, "height": base.get("height",540)*base_scale,
			"angle": base.get("spriteAngle",0.0), "buildingId": id,
			"destroyedFile": preload("res://scripts/core/map_rules.gd").base_ruin(Session.city, base)})
		map_obstacles.append({"id": id, "x": base.x, "y": base.y, "width": base.get("hitWidth",378)*base_scale, "height": base.get("hitHeight",378)*base_scale, "hp": base.get("hp", 50000 * maxi(1, maxi(Session.room_count(0), Session.room_count(1)))), "headquarters": true, "owner": base.owner})
		if base.has("shipHull"): map_obstacles.back().shipHull = base.shipHull
	if not map_sprites.is_empty() and (Session.city.id == "PVP_NY_1" or Session.city.get("cityStyle")=="hongkong"):
		building_shadows = Node2D.new()
		building_shadows.name = "BuildingShadows"
		building_shadows.visible = Session.settings.shadows
		building_shadows.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(building_shadows)
		building_shadows.draw.connect(_draw_building_shadows)
	var batched_canopy: MeshInstance2D
	if LobbyClient.worker_ticket.is_empty() and DisplayServer.get_name() != "headless" and use_prop_atlas:
		props.prepare(map_sprites)
		batched_canopy = props.batch_canopy(self, map_sprites)
		if batched_canopy: canopies.append(batched_canopy)
	for item in map_sprites if LobbyClient.worker_ticket.is_empty() else []:
		if batched_canopy and item.get("canopy", false): continue
		var sprite := Sprite2D.new()
		sprite.texture = props.texture(item.file)
		# Match pixel terrain, including the rubble texture on destruction.
		if Session.city.get("cityStyle")=="hongkong" or item.has("pointId") or item.file == FORTRESS or Session.city.id in ["PVP_NY_1", "ORBITAL_FRONT_3BASE", "NEWCITY_01"]:
			sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.position = Vector2(item.x, item.y)
		sprite.rotation = float(item.get("angle", 0))
		if item.has("atlasCell"):
			sprite.hframes = 4; sprite.vframes = 4; sprite.frame = int(item.atlasCell)
		sprite.scale = Vector2(item.width, item.height) / (sprite.texture.get_size() / Vector2(sprite.hframes, sprite.vframes))
		sprite.offset = Vector2((0.5-float(item.get("pivotX",0.5))) * sprite.texture.get_width()/sprite.hframes, (0.5-float(item.get("pivotY",0.5))) * sprite.texture.get_height()/sprite.vframes)
		if item.has("pointId"):
			# Keep the ownership lamp below actors, in the socket of each platform.
			var lamp := Node2D.new()
			lamp.material = preload("res://shaders/unlit_canvas.tres")
			# Socket center in the 96px source is (48, 36.5), above the footprint center.
			lamp.position = Vector2(0, -11.5)
			lamp.modulate = Color("ffcb59")
			lamp.draw.connect(_draw_beacon.bind(lamp))
			sprite.add_child(lamp)
			point_beacons[item.pointId] = lamp
		if item.get("canopy", false):
			sprite.z_index = 2
			canopies.append(sprite)
		add_child(sprite)
		if item.has("buildingId"):
			building_sprites[item.buildingId] = {"sprite": sprite, "destroyed": item.get("destroyedFile", ""), "shadow": item.get("shadowLength", 0.0)}
	if LobbyClient.worker_ticket.is_empty() and DisplayServer.get_name()!="headless" and (Session.city.id=="PVP_NY_1" or Session.city.has("decorations") or map_sprites.any(func(s):return s.file == FORTRESS or s.has("lighting") or s.has("holidays"))):
		street=preload("res://scripts/maps/street_props.gd").new()
		# Only diffuse light crosses units. Keep bulbs, lettering and local bloom
		# at map depth, and combat flashes (400) and HUD plates (512) above.
		street.spill_z=350
		add_child(street)
		street.configure(Session.city,false,map_sprites)
		street.set_darkness(0)
	for item in map_obstacles:
		add_obstacle(item)
	if Session.city.get("environment", "")=="space" and Session.city.terrainChunks.is_empty() and LobbyClient.worker_ticket.is_empty():preload("res://scripts/maps/orbital_terrain.gd").build_chunks(self,Session.city)
	queue_redraw()

func _front_side(base: Dictionary) -> int:
	var origin := Vector2(base.x,base.y)
	var nearest := INF
	var side := 1 if base.owner == 0 else -1
	for other in Session.city.bases:
		if other.owner == base.owner: continue
		var distance := origin.distance_squared_to(Vector2(other.x,other.y))
		if distance < nearest:
			nearest = distance
			if other.x != base.x: side = 1 if other.x > base.x else -1
	return side

# Keep the centre lane and both tower approaches accessible. Some city
# blocks reach into the default wall sites, so try nearby clear positions.
func _add_front_walls(base: Dictionary, id: String, obstacles: Array, sprites: Array) -> void:
	var origin := Vector2(base.x,base.y)
	var side := _front_side(base)
	var footprint := Plans.footprint("wall1v")
	var art: Array = Plans.STRUCTURES.wall1v
	for flank in [-1,1]:
		for offset in [Vector2(352,170),Vector2(352,150),Vector2(320,170),Vector2(295,170),Vector2(380,150),Vector2(352,210)]:
			var center: Vector2 = origin + offset * Vector2(side,flank) * float(base.get("battleScale", 1.0))
			var box := Rect2(center - footprint/2,footprint).grow(6)
			if obstacles.any(func(o): return box.intersects(Rect2(o.x-o.width/2.0,o.y-o.height/2.0,o.width,o.height))): continue
			var key := id + ("-wall-top" if flank < 0 else "-wall-bottom")
			obstacles.append({"id":key,"x":center.x,"y":center.y,"width":footprint.x,"height":footprint.y,
				"owner":base.owner,"hp":Plans.hp("wall1v"),"base_wall":true})
			sprites.append({"file":art[2].resource_path.trim_prefix("res://assets/"),"buildingId":key,
				"x":center.x,"y":center.y,"width":art[3].x,"height":art[3].y})
			break

# Deterministic on every peer. A base next to the map edge (e.g. New City)
# may only have room behind one of its rear corners.
func base_depot_position(base: Dictionary) -> Vector2:
	var origin := Vector2(base.x,base.y)
	var rear := -_front_side(base)
	var angle := float(base.get("spriteAngle",0))
	var size := Vector2(base.get("width",540),base.get("height",540)) * FortressRules.base_scale(base)
	var extent := (Vector2.from_angle(angle).abs()*size.x + Vector2.from_angle(angle+PI/2).abs()*size.y)*0.5
	var pad := Rect2(origin-extent,extent*2)
	var half: Vector2 = Plans.STRUCTURES.depot[3]*0.5
	var area := Rect2(Vector2.ZERO,Vector2(Session.city.width,Session.city.height))
	var depth := minf(extent.x+half.x+96, (origin.x if rear<0 else area.end.x-origin.x)-half.x-20)
	var approach := open_cell(origin-Vector2(rear*(extent.x+100),0))
	for row in range(17):
		var lateral := ceili(row*0.5)*120*(1 if row%2 else -1)
		for d in [depth,depth-64,depth+80,depth+160,depth*0.6,depth*0.35,depth+240]:
			if d < 40: continue
			var point := origin + Vector2(rear*d,lateral)
			var box := Rect2(point-half,half*2).grow(12)
			if not area.encloses(box) or pad.intersects(box): continue
			if nearby_buildings(point,half.length()+24).any(func(b):return b.wall.intersects(box)): continue
			if not _depot_ground(point,half): continue
			# Check the route before adding the depot's own solid footprint.
			# A clear pad may still be enclosed by city blocks.
			if grid.get_id_path(approach,cell_for(point)).is_empty(): continue
			return point
	return Vector2.INF

func _depot_ground(point:Vector2, half:Vector2) -> bool:
	const EnvironmentRules = preload("res://scripts/components/unit_environment.gd")
	var height:float = relief.ground(point) if relief != null else 0.0
	for x in [-1,0,1]:
		for y in [-1,0,1]:
			var sample := point + Vector2(x,y)*half
			if EnvironmentRules.water_at(Session.city,sample): return false
			if relief != null and absf(relief.ground(sample)-height)>10: return false
	return true

# Only solid, live cover gets a silhouette. Distant objects may use the same atlas cell.
func _mark_orbital_cover(sprite: Sprite2D) -> void:
	if orbital_cover == null:
		orbital_cover = ShaderMaterial.new()
		orbital_cover.shader = preload("res://shaders/orbital_cover.gdshader")
	sprite.material = orbital_cover
	# Keep native ship art. For solid scenery, let Sprite2D select the actual
	# 64/96 px cell instead of computing per-instance UV limits in the shader.
	if sprite.hframes == 4 and sprite.vframes == 4 and DisplayServer.get_name() != "headless":
		props.reduce_sheet(sprite, 3 if sprite.scale.x < 2.3 else 2)

func _settle_snow(item: Dictionary) -> void:
	# A blast or a network snapshot may destroy many buildings in one frame.
	# They share the same age until the tween starts advancing.
	if _fresh_ruins.is_empty():
		var fresh: ShaderMaterial = snow_ruins.duplicate()
		fresh.set_shader_parameter("settled", 0.05)
		var tween := create_tween()
		tween.tween_callback(func(): _fresh_ruins = [])
		tween.tween_property(fresh, "shader_parameter/settled", 1.0, 45.0)
		tween.tween_callback(_finish_snow.bind(_fresh_ruins))
		item.settling = fresh
	else:
		item.settling = _fresh_ruins[0].settling
	item.sprite.material = item.settling
	_fresh_ruins.append(item)

func _finish_snow(ruins: Array[Dictionary]) -> void:
	for item in ruins:
		if item.sprite.material == item.settling: item.sprite.material = snow_ruins
		item.erase("settling")

# Share one material per surface type. Snow follows destroyed sprite swaps.
func set_snow_cover(amount: float) -> void:
	if not LobbyClient.worker_ticket.is_empty(): return
	if amount <= 0 and snow_ground == null: return
	if snow_ground == null:
		var map: Dictionary = Session.city
		var cells: PackedByteArray = map.get("waterTileMask","").to_ascii_buffer()
		var mask: Image
		if cells.size() > 0 and cells.size() == int(map.columns)*int(map.rows):
			for i in cells.size(): cells[i] = 255 if cells[i] == 0x31 else 0 # ASCII "1"
			mask = Image.create_from_data(map.columns,map.rows,false,Image.FORMAT_R8,cells)
		else:
			mask = Image.create(1,1,false,Image.FORMAT_R8)
			mask.fill(Color.BLACK)
		snow_ground = ShaderMaterial.new()
		snow_ground.shader = preload("res://shaders/urban_snow.gdshader")
		snow_ground.set_shader_parameter("weather_noise",preload("res://shaders/weather_noise.tres"))
		snow_ground.set_shader_parameter("map_size",Vector2(map.width,map.height))
		snow_ground.set_shader_parameter("water_cells",ImageTexture.create_from_image(mask))
		snow_ground.set_shader_parameter("dark_city",map.id == "NEWCITY_01" or map.get("cityStyle")=="hongkong")
		snow_ruins = snow_ground.duplicate()
		snow_ruins.set_shader_parameter("rubble",true)
		snow_roofs = snow_ground.duplicate()
		snow_roofs.set_shader_parameter("roofs",true)
		snow_trees = snow_ground.duplicate()
		snow_trees.set_shader_parameter("canopy",true)
		snow_ground.set_shader_parameter("wilderness",map.has("forestTileMask"))
	snow_ground.set_shader_parameter("strength",amount)
	snow_roofs.set_shader_parameter("strength",amount)
	snow_ruins.set_shader_parameter("strength",amount)
	snow_trees.set_shader_parameter("strength",amount)
	for node in canopies:
		node.material = snow_trees if amount > 0 else null
	for node in get_children():
		if node is Sprite2D and node.region_enabled:
			node.material = snow_ground if amount > 0 else null
	for id in building_sprites:
		if str(id).begins_with("hq-") and not building_sprites[id].destroyed: continue
		var item: Dictionary = building_sprites[id]
		var snow := snow_ruins if buildings[id].hp <= 0 else snow_roofs
		if item.has("settling"):
			snow = item.settling
			snow.set_shader_parameter("strength",amount)
		item.sprite.material = snow if amount > 0 else null

# One retained layer beneath the buildings. Only destruction needs a redraw.
func _draw_building_shadows() -> void:
	for id in building_sprites:
		var entry: Dictionary = building_sprites[id]
		var length: float = entry.shadow
		var rubble:bool = entry.get("rubble",false)
		if length <= 0.0 or (buildings[id].hp <= 0.0 and not rubble):
			continue
		var sprite: Sprite2D = entry.sprite
		var bounds := sprite.transform * sprite.get_rect()
		if rubble:
			# Short, low relief cast by the surviving slabs, never the old high-rise.
			var contact := shadow_direction * minf(length*0.32, bounds.size.x*0.055)
			building_shadows.draw_texture_rect(sprite.texture, Rect2(bounds.position+contact,bounds.size),false,Color(0.08,0.07,0.06,0.19))
			building_shadows.draw_texture_rect(sprite.texture, Rect2(bounds.position+contact*0.42,bounds.size),false,Color(0.08,0.07,0.06,0.15))
			continue
		var delta := shadow_direction * length
		building_shadows.draw_texture_rect(sprite.texture, Rect2(bounds.position + delta, bounds.size), false, Color(0.03, 0.06, 0.12, 0.29))
		building_shadows.draw_texture_rect(sprite.texture, Rect2(bounds.position + delta * 0.28, bounds.size), false, Color(0.05, 0.07, 0.1, 0.18))

func cell_for(point: Vector2) -> Vector2i:
	return Vector2i(clampi(int(point.x / CELL), 0, grid.region.size.x - 1), clampi(int(point.y / CELL), 0, grid.region.size.y - 1))

func open_cell(point: Vector2) -> Vector2i:
	var center := cell_for(point)
	if not grid.is_point_solid(center):
		return center
	for radius in range(1, 20):
		for x in range(-radius, radius + 1):
			for y in range(-radius, radius + 1):
				if absi(x) != radius and absi(y) != radius:
					continue
				var candidate := center + Vector2i(x, y)
				if grid.is_in_boundsv(candidate) and not grid.is_point_solid(candidate):
					return candidate
	return center

func open_position(point: Vector2) -> Vector2:
	return grid.get_point_position(open_cell(point))

func route(from: Vector2, to: Vector2) -> PackedVector2Array:
	return grid.get_point_path(open_cell(from), open_cell(to))

func _draw() -> void:
	if Session.city.get("training",false) or Session.city.has("sectors"):preload("res://scripts/maps/training_terrain.gd").paint(self,Session.city)
	pass

func base_radius(base: Dictionary) -> float:
	var points: Array = Session.city.get("points", [])
	var fallback := float(points[0].get("radius", 200)) if not points.is_empty() else 200.0
	return float(base.get("radius", Session.city.get("baseRadius", fallback))) * 3.0

func base_alive(base: Dictionary) -> bool:
	return float(buildings.get("hq-" + str(base.id), {}).get("hp", 0)) > 0

func friendly_base_rids(team: int) -> Array:
	return friendly_base_exclusions.get(team, [])

func _draw_beacon(lamp: Node2D) -> void:
	# Short horizontal LED rows fill the recess, leaving the metal rim intact.
	lamp.draw_circle(Vector2.ZERO, 10, Color(1,1,1,0.09))
	lamp.draw_circle(Vector2.ZERO, 7.5, Color(1,1,1,0.23))
	for row in range(-5,6):
		var width := minf(6, 8 - abs(row))
		var intensity := 1.0 if row % 2 == 0 else 0.76
		lamp.draw_rect(Rect2(-width, row - 0.5, width * 2, 1),Color(intensity,intensity,intensity))
	lamp.draw_rect(Rect2(-3,-3.5,6,1),Color(1.5,1.5,1.5))

# Compatibility invalidation entry: only changed markers rebuild their commands.
func _draw_coverage() -> void:
	if not LobbyClient.worker_ticket.is_empty():return
	for base in Session.city.bases:
		var id:="hq-"+str(base.id)
		var node=_coverage_marker(id,"hq",base)
		var hq:Dictionary=buildings.get(id,{})
		node.refresh([hq.get("hp",0),hq.get("max_hp",1),base.owner])
	for index in range(control_points.size()):
		var point:Dictionary=control_points[index]
		var node=_coverage_marker("point-"+str(index),"point",point)
		node.modulate.a = 0.4 if point.get("locked",false) and point.get("sector",-1)>=0 else 1.0
		if point_beacons.has(point.id):
			var owner := int(point.get("owner",-1))
			point_beacons[point.id].modulate = Color("38e2ff") if owner == 0 else Color("ff5145") if owner == 1 else Color("ffcb59")
		node.refresh([point.get("owner",-1),point.get("capturing",-1),roundi(float(point.get("progress",0))*1000)])
	if Session.city.has("expedition"):
		for key in Session.city.expedition:
			var node=_coverage_marker("site-"+str(key),"site",Session.city.expedition[key])
			node.site_key=key
			node.refresh([key in get_parent().operation.state.done])
func _coverage_marker(id:String,kind:String,spec:Dictionary):
	if not coverage_markers.has(id):
		var node=preload("res://scripts/maps/objective_overlay.gd").new()
		node.city=self;node.kind=kind;node.spec=spec;node.marker_id=id
		node.position=Vector2(spec.x,spec.y)
		coverage.add_child(node);coverage_markers[id]=node
	var result=coverage_markers[id]
	result.spec=spec
	return result

# Walls block and take damage from either team. The remaining emplacements
# are protected from their owner's fire, including splash and melee.
func protected_structure(building: Dictionary) -> bool:
	return building.headquarters or building.has("parent_hq") or (building.has("kind") and not building.kind.begins_with("wall"))

func damage_building(body: Object, weapon: Dictionary, attacker = null) -> void:
	if not is_instance_valid(body) or not body.has_meta("building_id"): return
	var id: String = body.get_meta("building_id")
	var building: Dictionary = buildings[id]
	if building.hp <= 0 or building.get("fixed",false): return
	if protected_structure(building) and (attacker == null or attacker.team == building.owner): return
	var damage := 0.0
	var bonuses: Dictionary = attacker.model.unit.get("attackBonuses", {}) if attacker != null else {}
	var kind := "melee" if weapon.get("type", "") == "melee" else "shooting"
	var common := float(bonuses.get(kind, 0))
	if attacker != null: common += attacker.abilities.attack_bonus(kind)
	var components: Dictionary = weapon.get("damageComponents", {})
	for component in components:
		var bonus := preload("res://scripts/core/unit_balance.gd").material_bonus(bonuses, component)
		damage += float(components[component]) * (1.0 + (common + bonus) / 100.0)
	# A mount belongs to its fortress only for placement and lifetime.
	if building.has("parent_hq") and buildings[building.parent_hq].hp <= 0: return
	if building.headquarters: damage *= 0.5
	damage = clampf(damage, 0, building.hp)
	if damage <= 0: return
	# Full restoration starts a fresh assist record. A single wrench tap can
	# restart a destroyed gun but cannot repeatedly grant the entire bounty.
	if building.hp == building.max_hp:
		building.erase("defense_contributors")
		building.erase("bounty_paid")
	building.hp -= damage
	if building.headquarters: headquarters_hit.emit(id, building.owner, damage, attacker, weapon)
	elif building.has("parent_hq") or building.has("kind"): defense_hit.emit(building,attacker,weapon)
	coverage.queue_redraw()
	if building.hp > 0: return
	_destroy_building(id)
	if building.headquarters: headquarters_destroyed.emit(id, building.owner, attacker)

func apply_building_health(id: String, hp: float) -> void:
	if not buildings.has(id): return
	var building: Dictionary = buildings[id]
	if hp > 0 and building.has("parent_hq") and buildings[building.parent_hq].hp <= 0: return
	var was_alive: bool = building.hp > 0
	building.hp = clampf(hp, 0, building.max_hp)
	if was_alive and building.hp <= 0: _destroy_building(id)
	elif not was_alive and building.hp > 0 and (building.has("parent_hq") or building.has("base_depot")):
		# The spatial indices survive destruction. Re-enable only this mount's
		# share of the overlapping HQ navigation and collision footprint.
		var body: StaticBody2D = building.body
		friendly_base_exclusions[building.owner].append(body.get_rid())
		body.set_deferred("collision_layer",1)
		walls[building.index] = building.wall
		for index in building.nav_cells:
			navigation_occupancy[index] += 1
			if navigation_occupancy[index] == 1:
				grid.set_point_solid(Vector2i(index%grid.region.size.x,index/grid.region.size.x),true)
		if building.has("mount"):
			building.mount.modulate = Color.WHITE
			building.mount.show()
		if building.has("lamps"): building.lamps.show()
	coverage.queue_redraw()

func _destroy_building(id: String) -> void:
	var building: Dictionary = buildings[id]
	var body: StaticBody2D = building.body
	if building.headquarters or building.has("parent_hq") or building.has("base_depot"):
		friendly_base_exclusions[building.owner].erase(body.get_rid())
	if building.headquarters:
		for site in tower_sites:
			if site.parent_hq == id and buildings[site.id].hp > 0:
				buildings[site.id].hp = 0
				_destroy_building(site.id)
	if street and building_sprites.has(id):street.destroy(id)
	if building.has("mount"): building.mount.hide()
	if building.has("lamps"): building.lamps.hide()
	body.set_deferred("collision_layer", 0)
	walls[int(building.index)] = Rect2()
	if building_sprites.has(id):
		var item: Dictionary = building_sprites[id]
		if item.sprite.has_node("CoverEdge"): item.sprite.get_node("CoverEdge").hide()
		if orbital_cover != null and item.sprite.material == orbital_cover: item.sprite.material = null
		if not str(item.destroyed).is_empty() and ResourceLoader.exists("res://assets/" + str(item.destroyed)):
			var extent: Vector2 = item.sprite.scale * item.sprite.texture.get_size()
			item.sprite.texture = props.texture(str(item.destroyed))
			item.sprite.scale = extent / item.sprite.texture.get_size()
			if not building.headquarters and DisplayServer.get_name()!="headless":
				item.rubble = NYRubble.dress(item.sprite,item.destroyed,id)
			if snow_roofs != null and item.sprite.material == snow_roofs:
				_settle_snow(item)
		elif building.get("kind","") == "wall1v": item.sprite.hide()
		else: item.sprite.modulate = Color(0.25, 0.25, 0.25)
	if building_shadows != null:
		building_shadows.queue_redraw()
	# Overlapping clearances use reference counts: destruction touches only these cells.
	for index in building.nav_cells:
		navigation_occupancy[index]=maxi(0,navigation_occupancy[index]-1)
		if navigation_occupancy[index]==0:grid.set_point_solid(Vector2i(index%grid.region.size.x,index/grid.region.size.x),false)
	structure_loss.emit(building)
	# The tactical terrain cache contains the fortress, not its movable guns.
	if not building.has("parent_hq"): building_destroyed.emit(body.position)

func allow_roof_exit(actor) -> void:
	var bodies: Array = []
	for building in buildings.values():
		if (building.headquarters or building.has("parent_hq")) and building.wall.grow(35).has_point(actor.position):
			actor.add_collision_exception_with(building.body); bodies.append(building.body)
	if not bodies.is_empty(): actor.set_meta("roof_exit", bodies)

func update_roof_exit(actor) -> void:
	var bodies: Array = actor.get_meta("roof_exit", [])
	for index in range(bodies.size() - 1, -1, -1):
		var building: Dictionary = buildings[str(bodies[index].get_meta("building_id"))]
		if not building.wall.grow(40).has_point(actor.position):
			actor.remove_collision_exception_with(bodies[index]); bodies.remove_at(index)
	if bodies.is_empty(): actor.remove_meta("roof_exit")

# Use the same hull for AI clearance, area damage and melee as for physics rays.
func building_contact(building: Dictionary, point: Vector2) -> Vector2:
	if not building.has("hulls"):
		return point.clamp(building.wall.position, building.wall.end)
	var best := Vector2.INF
	var distance := INF
	for hull: PackedVector2Array in building.hulls:
		if Geometry2D.is_point_in_polygon(point,hull): return point
		var previous := hull[-1]
		for vertex in hull:
			var p := Geometry2D.get_closest_point_to_segment(point,previous,vertex)
			var d := point.distance_squared_to(p)
			if d < distance:
				best = p
				distance = d
			previous = vertex
	return best

func index_building(id:String,wall:Rect2)->void:
	var low:=Vector2i((wall.position/BUILDING_CELL).floor());var high:=Vector2i((wall.end/BUILDING_CELL).floor())
	for x in range(low.x,high.x+1):
		for y in range(low.y,high.y+1):
			var cell:=Vector2i(x,y)
			if not building_cells.has(cell):building_cells[cell]=[]
			building_cells[cell].append(id)
	# Use the enclosing box as a conservative broad phase. Include both endpoint cells and a
	# small margin to cover boundaries at exact tile coordinates.
	var bounds := wall.grow(1.0)
	var cell_min := cell_for(bounds.position)
	var cell_max := cell_for(bounds.end)
	for y in range(cell_min.y, cell_max.y+1):
		for x in range(cell_min.x, cell_max.x+1):
			shot_cells[y*grid.region.size.x+x] = 1
	var clearance:=wall.grow(42)
	var first:=cell_for(clearance.position);var last:=cell_for(clearance.end)
	var cells:=PackedInt32Array()
	for x in range(first.x,last.x+1):
		for y in range(first.y,last.y+1):
			var cell:=Vector2i(x,y)
			if not clearance.has_point(grid.get_point_position(cell)):continue
			if buildings[id].has("hulls"):
				var pos := grid.get_point_position(cell)
				if pos.distance_squared_to(building_contact(buildings[id],pos)) > 42.0 * 42.0: continue
			var index:=y*grid.region.size.x+x
			cells.append(index);navigation_occupancy[index]+=1
			if navigation_occupancy[index]==1:grid.set_point_solid(cell)
	buildings[id].nav_cells=cells
func repairable_tower(b:Dictionary, team:int) -> bool:
	return b.has("parent_hq") and b.owner == team and buildings[b.parent_hq].hp > 0

func nearby_buildings(point:Vector2,radius:float,repair_team:=-1)->Array:
	var result:Array=[];var seen:Dictionary={}
	var low:=Vector2i(((point-Vector2.ONE*radius)/BUILDING_CELL).floor())
	var high:=Vector2i(((point+Vector2.ONE*radius)/BUILDING_CELL).floor())
	for x in range(low.x,high.x+1):
		for y in range(low.y,high.y+1):
			for id in building_cells.get(Vector2i(x,y),[]):
				if seen.has(id):continue
				seen[id]=true
				var building:Dictionary=buildings[id]
				if (building.hp>0 or (repair_team>=0 and repairable_tower(building,repair_team))) and point.distance_squared_to(point.clamp(building.wall.position,building.wall.end))<=radius*radius:
					if not building.has("hulls") or point.distance_squared_to(building_contact(building,point))<=radius*radius:
						result.append(building)
	return result

func add_obstacle(item:Dictionary):
	var dimensions := Vector2(item.width, item.height)
	var center := Vector2(item.x, item.y)
	var wall := Rect2(center - dimensions / 2, dimensions)
	walls.append(wall)
	var body := StaticBody2D.new()
	body.position = center
	body.set_meta("building_id", str(item.id))
	buildings[str(item.id)] = {"hp": float(item.get("hp", 20000)), "max_hp": float(item.get("hp", 20000)), "body": body, "wall": wall, "index": walls.size() - 1, "headquarters": item.get("headquarters", false), "owner": int(item.get("owner", -1))}
	if item.get("fixed",false) or (item.get("headquarters",false) and Session.city.has("sectors")):
		buildings[str(item.id)].fixed = true
	if item.get("base_wall",false):
		buildings[str(item.id)].kind = "wall1v"
		buildings[str(item.id)].online = true
	if item.has("parent_hq"): buildings[str(item.id)].parent_hq = item.parent_hq
	if item.has("parent_hq") or item.get("headquarters", false): friendly_base_exclusions[int(item.owner)].append(body.get_rid())
	body.collision_layer = 1
	body.collision_mask = 0
	if item.has("shipHull"):
		# The baked contours are already rotated, and relative to the sprite pivot.
		var hulls: Array[PackedVector2Array] = []
		for path in item.shipHull:
			var points := PackedVector2Array()
			for j in range(0, path.size(), 2):
				points.append(Vector2(path[j], path[j+1]))
			var shape := CollisionPolygon2D.new()
			shape.polygon = points
			body.add_child(shape)
			var contour := Transform2D(0.0, center) * points
			hulls.append(contour)
			for point in contour:
				wall = wall.expand(point)
		buildings[str(item.id)].hulls = hulls
		buildings[str(item.id)].wall = wall
		walls[-1] = wall
	else:
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = dimensions
		shape.shape = rect
		body.add_child(shape)
	add_child(body)
	index_building(str(item.id),wall)
	if not item.get("nonBlocking", false) and building_sprites.has(item.id):
		var solid: Sprite2D = building_sprites[item.id].sprite
		if Session.city.get("environment") == "space": _mark_orbital_cover(solid)
		var fixed:bool = bool(item.get("indestructible",false)) or not item.get("destructible",true) or float(item.get("hp",0))>=1e9
		outlines.attach(solid, fixed)

func retire_obstacle(id:String):
	var b:Dictionary = buildings[id]
	friendly_base_exclusions[b.owner].erase(b.body.get_rid())
	var low:=Vector2i((b.wall.position/BUILDING_CELL).floor())
	var high:=Vector2i((b.wall.end/BUILDING_CELL).floor())
	for x in range(low.x,high.x+1):
		for y in range(low.y,high.y+1):
			var cell:=Vector2i(x,y)
			if building_cells.has(cell): building_cells[cell].erase(id)
	remove_child(b.body)
	b.body.queue_free()
	buildings.erase(id)
