from pathlib import Path
p=Path('scripts/city_map.gd');s=p.read_text(encoding='utf-8').replace('var control_points: Array = []','var control_points: Array = []\nvar buildings: Dictionary = {}\nvar building_sprites: Dictionary = {}\nsignal building_destroyed(point)')
s=s.replace('\t\tadd_child(sprite)\n\tfor item in Session.city.obstacles:', '\t\tadd_child(sprite)\n\t\tif item.has("buildingId"):\n\t\t\tbuilding_sprites[item.buildingId] = {"sprite": sprite, "destroyed": item.get("destroyedFile", "")}\n\tfor item in Session.city.obstacles:')
s=s.replace('\t\tbody.position = center','\t\tbody.position = center\n\t\tbody.set_meta("building_id", str(item.id))\n\t\tbuildings[str(item.id)] = {"hp": float(item.get("hp", 20000)), "body": body, "wall": wall, "index": walls.size() - 1}')
s+='''
func damage_building(body: Object, weapon: Dictionary) -> void:
	if not is_instance_valid(body) or not body.has_meta("building_id"): return
	var id: String = body.get_meta("building_id")
	var building: Dictionary = buildings[id]
	if building.hp <= 0: return
	var damage := 0.0
	for value in weapon.get("damageComponents", {}).values(): damage += float(value)
	damage *= float(weapon.get("nativePayload", {}).get("AntiBuilding", 1))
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
'''
p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_world.gd');s=p.read_text(encoding='utf-8').replace('\tadd_child(city)','\tadd_child(city)\n\tcity.building_destroyed.connect(func(point): asset_effect("Explosion_Ground_1", point))',1);p.write_text(s,encoding='utf-8')
p=Path('scripts/components/projectile_system.gd');s=p.read_text(encoding='utf-8').replace('\t\t\timpact(p, victim, start)','\t\t\tif not terrain.is_empty() and victim == null: world.city.damage_building(terrain.collider, weapon)\n\t\t\timpact(p, victim, start)',1)
s=s.replace('\t\tfor other in world.spatial.nearby(p.position, radius):','\t\tfor building in world.city.buildings.values():\n\t\t\tif building.hp > 0 and building.wall.grow(radius).has_point(p.position): world.city.damage_building(building.body, splash)\n\t\tfor other in world.spatial.nearby(p.position, radius):',1)
p.write_text(s,encoding='utf-8')