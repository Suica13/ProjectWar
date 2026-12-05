extends Node2D
var control_points: Array = []
var coverage := Node2D.new()
var buildings: Dictionary = {}
var building_sprites: Dictionary = {}
signal building_destroyed(point)
signal headquarters_hit(team, damage, attacker)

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
	grid.update()
	for chunk in Session.city.terrainChunks:
		var sprite := Sprite2D.new()
		sprite.texture = load("res://assets/" + chunk.file)
		sprite.centered = false
		sprite.position = Vector2(chunk.x, chunk.y)
		sprite.region_enabled = true
		var padding := float(chunk.get("padding", 0))
		var pixels := sprite.texture.get_size() - Vector2.ONE * padding * 2
		sprite.region_rect = Rect2(Vector2.ONE * padding, pixels)
		sprite.scale = Vector2(chunk.width, chunk.height) / pixels
		sprite.region_filter_clip_enabled = true
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_child(sprite)
	var map_sprites: Array = Session.city.sprites.duplicate(true)
	var map_obstacles: Array = Session.city.obstacles.duplicate(true)
	for base in Session.city.bases:
		var id := "hq-" + str(base.id)
		map_sprites.append({"file": "maps/pvp/hq.png", "x": base.x, "y": base.y, "width": 540, "height": 540, "buildingId": id})
		map_obstacles.append({"id": id, "x": base.x, "y": base.y, "width": 378, "height": 378, "hp": 1e12, "headquarters": true, "owner": base.owner})
	for item in map_sprites:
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
		buildings[str(item.id)] = {"hp": float(item.get("hp", 20000)), "body": body, "wall": wall, "index": walls.size() - 1, "headquarters": item.get("headquarters", false), "owner": int(item.get("owner", -1))}
		body.collision_layer = 1
		body.collision_mask = 0
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = dimensions
		shape.shape = rect
		body.add_child(shape)
		add_child(body)
		var clearance := wall.grow(42)
		var first := cell_for(clearance.position)
		var last := cell_for(clearance.end)
		for x in range(first.x, last.x + 1):
			for y in range(first.y, last.y + 1):
				if clearance.has_point(grid.get_point_position(Vector2i(x, y))):
					grid.set_point_solid(Vector2i(x, y))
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

func _draw_coverage() -> void:
	for base in Session.city.bases:
		_draw_halo(Vector2(base.x, base.y), base_radius(base), int(base.owner))
	for point in control_points:
		_draw_halo(Vector2(point.x, point.y), float(point.get("radius", 180)), int(point.owner))

func _draw_halo(center: Vector2, radius: float, owner: int) -> void:
	var color := Color("54b8e0") if owner == 0 else (Color("e07a69") if owner == 1 else Color("ddc679"))
	coverage.draw_circle(center, radius, Color(color, 0.055))
	coverage.draw_arc(center, radius, 0, TAU, 96, Color(color, 0.12), 18, true)
	coverage.draw_arc(center, radius, 0, TAU, 96, Color(color, 0.26), 8, true)
	coverage.draw_arc(center, radius, 0, TAU, 96, Color(color, 0.85), 2.5, true)

func damage_building(body: Object, weapon: Dictionary, attacker = null) -> void:
	if not is_instance_valid(body) or not body.has_meta("building_id"): return
	var id: String = body.get_meta("building_id")
	var building: Dictionary = buildings[id]
	if building.hp <= 0: return
	var damage := 0.0
	for value in weapon.get("damageComponents", {}).values(): damage += float(value)
	if attacker != null:
		var kind := "melee" if weapon.get("type", "") == "melee" else "shooting"
		damage *= 1 + (float(attacker.model.unit.get("attackBonuses", {}).get(kind, 0)) + attacker.abilities.attack_bonus(kind)) / 100.0
	if building.headquarters:
		if attacker != null and attacker.team != building.owner: headquarters_hit.emit(building.owner, damage / 500.0, attacker)
		return
	building.hp -= damage
	if building.hp > 0: return
	body.set_deferred("collision_layer", 0)
	walls[int(building.index)] = Rect2()
	if building_sprites.has(id):
		var item: Dictionary = building_sprites[id]
		if not str(item.destroyed).is_empty() and ResourceLoader.exists("res://assets/" + str(item.destroyed)):
			item.sprite.texture = load("res://assets/" + str(item.destroyed))
		else: item.sprite.modulate = Color(0.25, 0.25, 0.25)
	grid.fill_solid_region(grid.region, false)
	for other in buildings.values():
		if other.hp <= 0: continue
		var clearance: Rect2 = other.wall.grow(42)
		var first := cell_for(clearance.position); var last := cell_for(clearance.end)
		for x in range(first.x, last.x + 1):
			for y in range(first.y, last.y + 1):
				if clearance.has_point(grid.get_point_position(Vector2i(x, y))): grid.set_point_solid(Vector2i(x, y))
	building_destroyed.emit(body.position)

func allow_roof_exit(actor) -> void:
	var bodies: Array = []
	for building in buildings.values():
		if building.headquarters and building.wall.grow(35).has_point(actor.position):
			actor.add_collision_exception_with(building.body); bodies.append(building.body)
	actor.set_meta("roof_exit", bodies)

func update_roof_exit(actor) -> void:
	var bodies: Array = actor.get_meta("roof_exit", [])
	for index in range(bodies.size() - 1, -1, -1):
		var building: Dictionary = buildings[str(bodies[index].get_meta("building_id"))]
		if not building.wall.grow(40).has_point(actor.position):
			actor.remove_collision_exception_with(bodies[index]); bodies.remove_at(index)
