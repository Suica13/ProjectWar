extends Node2D
const Relief = preload("res://scripts/maps/battle_relief.gd")
var relief: Relief
var control_points: Array = []
var coverage := Node2D.new()
var coverage_markers:Dictionary={}
var buildings: Dictionary = {}
var tower_sites: Array[Dictionary] = []
const FortressRules := preload("res://scripts/core/map_rules.gd")
const FORTRESS := FortressRules.FORTRESS
# Roof pad centers in the 540-unit headquarters footprint.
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
var snow_ground: ShaderMaterial
var snow_roofs: ShaderMaterial
var snow_ruins: ShaderMaterial
var snow_trees: ShaderMaterial
var canopies: Array[CanvasItem] = []
var shadow_direction: Vector2
var use_prop_atlas := not "--loose-props" in OS.get_cmdline_user_args()
var props := preload("res://scripts/rendering/map_prop_atlas.gd").new()
signal building_destroyed(point)
signal structure_loss(building)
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
	grid.region = Rect2i(0, 0, int(Session.city.width / CELL), int(Session.city.height / CELL))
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
	var map_sprites: Array = Session.city.sprites.duplicate() if LobbyClient.worker_ticket.is_empty() else []
	var map_obstacles: Array = Session.city.obstacles.duplicate()
	for base in Session.city.bases:
		var id := "hq-" + str(base.id)
		var base_scale := FortressRules.base_scale(base)
		var file: String = base.get("file", "units/Medea/textures/Medea_Body_1.png" if base.id=="supply" else FORTRESS)
		if file == FORTRESS and Session.city.get("environment","ground") != "space":
			for i in PADS.size():
				var center: Vector2 = Vector2(base.x,base.y)+PADS[i]*base_scale
				var site := {"id":id+"-mg-"+str(i),"parent_hq":id,"owner":base.owner,"x":center.x,"y":center.y,
					"width":76*base_scale,"height":76*base_scale,"hp":10000,"rest":PADS[i].angle()}
				tower_sites.append(site)
				map_obstacles.append(site)
		map_sprites.append({"file":file, "shadowLength":52*base_scale if file == FORTRESS else 0,
			"x": base.x, "y": base.y, "width": base.get("width",540)*base_scale, "height": base.get("height",540)*base_scale,
			"angle": base.get("spriteAngle",0.0), "buildingId": id,
			"destroyedFile": preload("res://scripts/core/map_rules.gd").base_ruin(Session.city, base)})
		map_obstacles.append({"id": id, "x": base.x, "y": base.y, "width": base.get("hitWidth",378)*base_scale, "height": base.get("hitHeight",378)*base_scale, "hp": base.get("hp", 50000 * maxi(1, maxi(Session.room_count(0), Session.room_count(1)))), "headquarters": true, "owner": base.owner})
		if base.has("shipHull"): map_obstacles.back().shipHull = base.shipHull
	if not map_sprites.is_empty() and Session.city.id == "PVP_NY_1":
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
		if item.file == FORTRESS or Session.city.id in ["PVP_NY_1", "ORBITAL_FRONT_3BASE", "NEWCITY_01"]:
			sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.position = Vector2(item.x, item.y)
		sprite.rotation = float(item.get("angle", 0))
		if item.has("atlasCell"):
			sprite.hframes = 4; sprite.vframes = 4; sprite.frame = int(item.atlasCell)
		sprite.scale = Vector2(item.width, item.height) / (sprite.texture.get_size() / Vector2(sprite.hframes, sprite.vframes))
		sprite.offset = Vector2((0.5-float(item.get("pivotX",0.5))) * sprite.texture.get_width()/sprite.hframes, (0.5-float(item.get("pivotY",0.5))) * sprite.texture.get_height()/sprite.vframes)
		if item.file == FORTRESS:
			# Keep the silhouette above the independent snow material.
			var edge := Sprite2D.new()
			edge.name = "FortressEdge"
			edge.texture = sprite.texture
			edge.offset = sprite.offset
			var ink := ShaderMaterial.new()
			ink.shader = preload("res://shaders/fortress_edge.gdshader")
			edge.material = ink
			sprite.add_child(edge)
		if item.get("canopy", false):
			sprite.z_index = 2
			canopies.append(sprite)
		add_child(sprite)
		if item.has("buildingId"):
			building_sprites[item.buildingId] = {"sprite": sprite, "destroyed": item.get("destroyedFile", ""), "shadow": item.get("shadowLength", 0.0)}
	for item in map_obstacles:
		var dimensions := Vector2(item.width, item.height)
		var center := Vector2(item.x, item.y)
		var wall := Rect2(center - dimensions / 2, dimensions)
		walls.append(wall)
		var body := StaticBody2D.new()
		body.position = center
		body.set_meta("building_id", str(item.id))
		buildings[str(item.id)] = {"hp": float(item.get("hp", 20000)), "max_hp": float(item.get("hp", 20000)), "body": body, "wall": wall, "index": walls.size() - 1, "headquarters": item.get("headquarters", false), "owner": int(item.get("owner", -1))}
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
		if Session.city.get("environment") == "space" and not item.get("nonBlocking", false) and building_sprites.has(item.id):
			var solid: Sprite2D = building_sprites[item.id].sprite
			_mark_orbital_cover(solid)
			if item.has("shipHull"): solid.set_instance_shader_parameter("line_weight",0.48)
	if Session.city.get("environment", "")=="space" and Session.city.terrainChunks.is_empty() and LobbyClient.worker_ticket.is_empty():preload("res://scripts/maps/orbital_terrain.gd").build_chunks(self,Session.city)
	queue_redraw()

# Only solid, live cover gets a silhouette. Distant objects may use the same atlas cell.
func _mark_orbital_cover(sprite: Sprite2D) -> void:
	if orbital_cover == null:
		orbital_cover = ShaderMaterial.new()
		orbital_cover.shader = preload("res://shaders/orbital_cover.gdshader")
	sprite.material = orbital_cover
	# Downsample 192 px scenery to 64 or 96 samples. Native ship pixels stay intact.
	if sprite.hframes == 4 and sprite.vframes == 4:
		sprite.set_instance_shader_parameter("pixel_step", 3.0 if sprite.scale.x < 2.3 else 2.0)
	var count := Vector2(sprite.hframes, sprite.vframes)
	var start := Vector2(sprite.frame_coords) / count
	var end := start + Vector2.ONE / count
	if sprite.texture is AtlasTexture:
		var tex := sprite.texture as AtlasTexture
		start = (tex.region.position + start * tex.region.size) / tex.atlas.get_size()
		end = (tex.region.position + end * tex.region.size) / tex.atlas.get_size()
	sprite.set_instance_shader_parameter("cell_uv", Vector4(start.x, start.y, end.x, end.y))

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
		snow_ground.set_shader_parameter("dark_city",map.id == "NEWCITY_01")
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
		var snow := snow_ruins if buildings[id].hp <= 0 else snow_roofs
		building_sprites[id].sprite.material = snow if amount > 0 else null

# One retained layer beneath the buildings. Only destruction needs a redraw.
func _draw_building_shadows() -> void:
	for id in building_sprites:
		var entry: Dictionary = building_sprites[id]
		var length: float = entry.shadow
		if length <= 0.0 or buildings[id].hp <= 0.0:
			continue
		var sprite: Sprite2D = entry.sprite
		var bounds := sprite.transform * sprite.get_rect()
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
	if Session.city.get("training",false):preload("res://scripts/maps/training_terrain.gd").paint(self,Session.city)
	pass

func base_radius(base: Dictionary) -> float:
	var points: Array = Session.city.get("points", [])
	var fallback := float(points[0].get("radius", 200)) if not points.is_empty() else 200.0
	return float(base.get("radius", Session.city.get("baseRadius", fallback))) * 3.0

func base_alive(base: Dictionary) -> bool:
	return float(buildings.get("hq-" + str(base.id), {}).get("hp", 0)) > 0

func friendly_base_rids(team: int) -> Array:
	return friendly_base_exclusions.get(team, [])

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

func damage_building(body: Object, weapon: Dictionary, attacker = null) -> void:
	if not is_instance_valid(body) or not body.has_meta("building_id"): return
	var id: String = body.get_meta("building_id")
	var building: Dictionary = buildings[id]
	if building.hp <= 0: return
	if (building.headquarters or building.has("parent_hq")) and (attacker == null or attacker.team == building.owner): return
	var damage := 0.0
	var bonuses: Dictionary = attacker.model.unit.get("attackBonuses", {}) if attacker != null else {}
	var kind := "melee" if weapon.get("type", "") == "melee" else "shooting"
	var common := float(bonuses.get(kind, 0))
	if attacker != null: common += attacker.abilities.attack_bonus(kind)
	var components: Dictionary = weapon.get("damageComponents", {})
	for component in components:
		var bonus := preload("res://scripts/core/unit_balance.gd").material_bonus(bonuses, component)
		damage += float(components[component]) * (1.0 + (common + bonus) / 100.0)
	# Direct hits on the bunker retain its armor. A mount transfers only
	# HP actually lost, without applying bunker armor or attacker bonuses again.
	if building.has("parent_hq"):
		var parent_id: String = building.parent_hq
		if buildings[parent_id].hp <= 0: return
		damage = clampf(damage,0,building.hp)
		building.hp -= damage
		if building.hp <= 0: _destroy_building(id)
		id = parent_id
		building = buildings[id]
	elif building.headquarters: damage *= 0.5
	damage = clampf(damage, 0, building.hp)
	if damage <= 0: return
	building.hp -= damage
	if building.headquarters: headquarters_hit.emit(id, building.owner, damage, attacker, weapon)
	coverage.queue_redraw()
	if building.hp > 0: return
	_destroy_building(id)
	if building.headquarters: headquarters_destroyed.emit(id, building.owner, attacker)

func apply_building_health(id: String, hp: float) -> void:
	if not buildings.has(id): return
	var building: Dictionary = buildings[id]
	var was_alive: bool = building.hp > 0
	building.hp = clampf(hp, 0, building.max_hp)
	if was_alive and building.hp <= 0: _destroy_building(id)
	coverage.queue_redraw()

func _destroy_building(id: String) -> void:
	var building: Dictionary = buildings[id]
	var body: StaticBody2D = building.body
	if building.headquarters or building.has("parent_hq"):
		friendly_base_exclusions[building.owner].erase(body.get_rid())
	if building.headquarters:
		for site in tower_sites:
			if site.parent_hq == id and buildings[site.id].hp > 0:
				buildings[site.id].hp = 0
				_destroy_building(site.id)
	if building.has("mount"): building.mount.hide()
	body.set_deferred("collision_layer", 0)
	walls[int(building.index)] = Rect2()
	if building_sprites.has(id):
		var item: Dictionary = building_sprites[id]
		if orbital_cover != null and item.sprite.material == orbital_cover: item.sprite.material = null
		if not str(item.destroyed).is_empty() and ResourceLoader.exists("res://assets/" + str(item.destroyed)):
			if item.sprite.has_node("FortressEdge"): item.sprite.get_node("FortressEdge").hide()
			var extent: Vector2 = item.sprite.scale * item.sprite.texture.get_size()
			item.sprite.texture = props.texture(str(item.destroyed))
			item.sprite.scale = extent / item.sprite.texture.get_size()
			if snow_roofs != null and item.sprite.material == snow_roofs:
				var debris: Sprite2D = item.sprite
				debris.material = snow_ruins
				debris.set_instance_shader_parameter("settled",0.05)
				debris.create_tween().tween_method(func(value: float): debris.set_instance_shader_parameter("settled",value),0.05,1.0,45.0)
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
func nearby_buildings(point:Vector2,radius:float)->Array:
	var result:Array=[];var seen:Dictionary={}
	var low:=Vector2i(((point-Vector2.ONE*radius)/BUILDING_CELL).floor())
	var high:=Vector2i(((point+Vector2.ONE*radius)/BUILDING_CELL).floor())
	for x in range(low.x,high.x+1):
		for y in range(low.y,high.y+1):
			for id in building_cells.get(Vector2i(x,y),[]):
				if seen.has(id):continue
				seen[id]=true
				var building:Dictionary=buildings[id]
				if building.hp>0 and point.distance_squared_to(point.clamp(building.wall.position,building.wall.end))<=radius*radius:
					if not building.has("hulls") or point.distance_squared_to(building_contact(building,point))<=radius*radius:
						result.append(building)
	return result
