extends Node2D
var control_points: Array = []
var coverage := Node2D.new()
var buildings: Dictionary = {}
const BUILDING_CELL:=512.0
var building_cells:Dictionary={}
var navigation_occupancy:=PackedInt32Array()
var friendly_base_exclusions: Dictionary = {0: [], 1: []}
var building_sprites: Dictionary = {}
signal building_destroyed(point)
signal headquarters_hit(id, team, damage, attacker)
signal headquarters_destroyed(id, team, attacker)

const CELL := 80.0
var grid := AStarGrid2D.new()
var walls: Array[Rect2] = []

func _ready() -> void:
	coverage.name = "ObjectiveCoverage"; coverage.z_index = 3; add_child(coverage)
	coverage.draw.connect(_draw_coverage)
	grid.region = Rect2i(0, 0, int(Session.city.width / CELL), int(Session.city.height / CELL))
	grid.cell_size = Vector2.ONE * CELL
	grid.offset = Vector2.ONE * CELL / 2
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	# Uniform-cost maps measured faster with JPS; city/orbit retain ordinary A*.
	grid.jumping_enabled = Session.city.id in ["DENSE_FOREST", "DOANS_ISLAND"]
	grid.update()
	navigation_occupancy.resize(grid.region.size.x*grid.region.size.y);navigation_occupancy.fill(0)
	for chunk in Session.city.terrainChunks if LobbyClient.worker_ticket.is_empty() else []:
		var sprite := Sprite2D.new()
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
		map_sprites.append({"file": "units/Medea/textures/Medea_Body_1.png" if base.id=="supply" else "maps/pvp/hq.png", "x": base.x, "y": base.y, "width": 540, "height": 540, "buildingId": id})
		map_obstacles.append({"id": id, "x": base.x, "y": base.y, "width": 378, "height": 378, "hp": base.get("hp", 50000 * maxi(1, maxi(Session.room_count(0), Session.room_count(1)))), "headquarters": true, "owner": base.owner})
	for item in map_sprites if LobbyClient.worker_ticket.is_empty() else []:
		var sprite := Sprite2D.new()
		sprite.texture = load("res://assets/" + item.file)
		sprite.position = Vector2(item.x, item.y)
		sprite.rotation = float(item.get("angle", 0))
		if item.has("atlasCell"):
			sprite.hframes = 4; sprite.vframes = 4; sprite.frame = int(item.atlasCell)
		sprite.scale = Vector2(item.width, item.height) / (sprite.texture.get_size() / Vector2(sprite.hframes, sprite.vframes))
		sprite.offset = Vector2((0.5-float(item.get("pivotX",0.5))) * sprite.texture.get_width()/sprite.hframes, (0.5-float(item.get("pivotY",0.5))) * sprite.texture.get_height()/sprite.vframes)
		sprite.z_index = 2 if item.get("canopy", false) else 0
		add_child(sprite)
		if item.has("buildingId"):
			building_sprites[item.buildingId] = {"sprite": sprite, "destroyed": item.get("destroyedFile", "")}
	for item in map_obstacles:
		var dimensions := Vector2(item.width, item.height)
		var center := Vector2(item.x, item.y)
		var wall := Rect2(center - dimensions / 2, dimensions)
		walls.append(wall)
		var body := StaticBody2D.new()
		body.position = center
		body.set_meta("building_id", str(item.id))
		buildings[str(item.id)] = {"hp": float(item.get("hp", 20000)), "max_hp": float(item.get("hp", 20000)), "body": body, "wall": wall, "index": walls.size() - 1, "headquarters": item.get("headquarters", false), "owner": int(item.get("owner", -1))}
		if item.get("headquarters", false): friendly_base_exclusions[int(item.owner)].append(body.get_rid())
		body.collision_layer = 1
		body.collision_mask = 0
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = dimensions
		shape.shape = rect
		body.add_child(shape)
		add_child(body)
		index_building(str(item.id),wall)
	queue_redraw()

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
	if Session.city.get("environment", "") == "space": preload("res://scripts/maps/orbital_terrain.gd").paint(self,Session.city)

func base_radius(base: Dictionary) -> float:
	var points: Array = Session.city.get("points", [])
	var fallback := float(points[0].get("radius", 200)) if not points.is_empty() else 200.0
	return float(base.get("radius", Session.city.get("baseRadius", fallback))) * 3.0

func base_alive(base: Dictionary) -> bool:
	return float(buildings.get("hq-" + str(base.id), {}).get("hp", 0)) > 0

func friendly_base_rids(team: int) -> Array:
	return friendly_base_exclusions.get(team, [])

func _draw_coverage() -> void:
	if Session.city.has("expedition"):
		var op=get_parent().operation
		for key in Session.city.expedition:
			var site:Dictionary=Session.city.expedition[key]
			var pos:=Vector2(site.x,site.y)
			var color:=Color("6adbb3") if key in op.state.done else Color("ffcf80")
			coverage.draw_arc(pos,310 if key=="hold" else 200,0,TAU,64,color,3)
			coverage.draw_string(ThemeDB.fallback_font,pos+Vector2(-170,-86),site.name,HORIZONTAL_ALIGNMENT_CENTER,340,26,color)
	for base in Session.city.bases:
		if not base_alive(base): continue
		_draw_halo(Vector2(base.x, base.y), base_radius(base), int(base.owner))
		var hq: Dictionary = buildings["hq-" + str(base.id)]
		var origin := Vector2(base.x - 100, base.y + 285)
		coverage.draw_rect(Rect2(origin, Vector2(200, 8)), Color("182630"))
		coverage.draw_rect(Rect2(origin, Vector2(200 * clampf(hq.hp / hq.max_hp, 0, 1), 8)), Color("67d6ee") if int(base.owner) == 0 else Color("f77878"))
		coverage.draw_string(ThemeDB.fallback_font, origin - Vector2(0, 8), "%d / %d" % [hq.hp, hq.max_hp], HORIZONTAL_ALIGNMENT_LEFT, -1, 18)
	for point in control_points:
		_draw_capture_halo(point)

func _draw_halo(center: Vector2, radius: float, owner: int) -> void:
	var color := Color("54b8e0") if owner == 0 else (Color("e07a69") if owner == 1 else Color("ddc679"))
	coverage.draw_circle(center, radius, Color(color, 0.055))
	coverage.draw_arc(center, radius, 0, TAU, 96, Color(color, 0.12), 18, true)
	coverage.draw_arc(center, radius, 0, TAU, 96, Color(color, 0.26), 8, true)
	coverage.draw_arc(center, radius, 0, TAU, 96, Color(color, 0.85), 2.5, true)

func _draw_capture_halo(point: Dictionary) -> void:
	var center := Vector2(point.x, point.y)
	var radius := float(point.get("radius", 180))
	var owner := int(point.get("owner", -1))
	var capturing := int(point.get("capturing", -1))
	var team := owner if owner >= 0 else capturing
	var color := Color("54b8e0") if team == 0 else (Color("e07a69") if team == 1 else Color("ddc679"))
	var progress := clampf(float(point.get("progress", 0)), 0.0, 1.0)
	coverage.draw_circle(center, radius, Color(color, 0.055))
	coverage.draw_arc(center, radius, 0, TAU, 96, Color(color, 0.12), 18, true)
	coverage.draw_arc(center, radius, 0, TAU, 96, Color(color, 0.26), 2.5, true)
	if progress > 0:
		coverage.draw_arc(center, radius, -PI / 2.0, -PI / 2.0 + TAU * progress, maxi(2, ceili(96.0 * progress)), Color(color, 0.85), 8.0, true)

func damage_building(body: Object, weapon: Dictionary, attacker = null) -> void:
	if not is_instance_valid(body) or not body.has_meta("building_id"): return
	var id: String = body.get_meta("building_id")
	var building: Dictionary = buildings[id]
	if building.hp <= 0: return
	if building.headquarters and (attacker == null or attacker.team == building.owner): return
	var damage := 0.0
	for value in weapon.get("damageComponents", {}).values(): damage += float(value)
	if attacker != null:
		var kind := "melee" if weapon.get("type", "") == "melee" else "shooting"
		damage *= 1 + (float(attacker.model.unit.get("attackBonuses", {}).get(kind, 0)) + attacker.abilities.attack_bonus(kind)) / 100.0
	if building.headquarters: damage *= 0.5
	damage = clampf(damage, 0, building.hp)
	if damage <= 0: return
	building.hp -= damage
	if building.headquarters: headquarters_hit.emit(id, building.owner, damage, attacker)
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
	if building.headquarters: friendly_base_exclusions[building.owner].erase(body.get_rid())
	body.set_deferred("collision_layer", 0)
	walls[int(building.index)] = Rect2()
	if building_sprites.has(id):
		var item: Dictionary = building_sprites[id]
		if not str(item.destroyed).is_empty() and ResourceLoader.exists("res://assets/" + str(item.destroyed)):
			item.sprite.texture = load("res://assets/" + str(item.destroyed))
		else: item.sprite.modulate = Color(0.25, 0.25, 0.25)
	# Overlapping clearances use reference counts: destruction touches only these cells.
	for index in building.nav_cells:
		navigation_occupancy[index]=maxi(0,navigation_occupancy[index]-1)
		if navigation_occupancy[index]==0:grid.set_point_solid(Vector2i(index%grid.region.size.x,index/grid.region.size.x),false)
	building_destroyed.emit(body.position)

func allow_roof_exit(actor) -> void:
	var bodies: Array = []
	for building in buildings.values():
		if building.headquarters and building.wall.grow(35).has_point(actor.position):
			actor.add_collision_exception_with(building.body); bodies.append(building.body)
	if not bodies.is_empty(): actor.set_meta("roof_exit", bodies)

func update_roof_exit(actor) -> void:
	var bodies: Array = actor.get_meta("roof_exit", [])
	for index in range(bodies.size() - 1, -1, -1):
		var building: Dictionary = buildings[str(bodies[index].get_meta("building_id"))]
		if not building.wall.grow(40).has_point(actor.position):
			actor.remove_collision_exception_with(bodies[index]); bodies.remove_at(index)
	if bodies.is_empty(): actor.remove_meta("roof_exit")

func index_building(id:String,wall:Rect2)->void:
	var low:=Vector2i((wall.position/BUILDING_CELL).floor());var high:=Vector2i((wall.end/BUILDING_CELL).floor())
	for x in range(low.x,high.x+1):
		for y in range(low.y,high.y+1):
			var cell:=Vector2i(x,y)
			if not building_cells.has(cell):building_cells[cell]=[]
			building_cells[cell].append(id)
	var clearance:=wall.grow(42)
	var first:=cell_for(clearance.position);var last:=cell_for(clearance.end)
	var cells:=PackedInt32Array()
	for x in range(first.x,last.x+1):
		for y in range(first.y,last.y+1):
			var cell:=Vector2i(x,y)
			if not clearance.has_point(grid.get_point_position(cell)):continue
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
				if building.hp>0 and point.distance_squared_to(point.clamp(building.wall.position,building.wall.end))<=radius*radius:result.append(building)
	return result
