from pathlib import Path
import json,shutil,hashlib
r=Path('F:/GodotProject/project-war')
asset='maps/pvp/hq.png';target=r/'assets'/asset;target.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(Path('F:/ProjectWar/public/assets')/asset,target)
p=r/'data/import-manifest.json';m=json.loads(p.read_text('utf-8'));m['files']=[x for x in m['files'] if x['file']!=asset]+[{'file':asset,'sha256':hashlib.sha256(target.read_bytes()).hexdigest()}];p.write_text(json.dumps(m,ensure_ascii=False,separators=(',',':')),'utf-8')
p=r/'scripts/city_map.gd';s=p.read_text('utf-8').replace('signal building_destroyed(point)','signal building_destroyed(point)\nsignal headquarters_hit(team, damage, attacker)')
s=s.replace('\tfor item in Session.city.sprites:', '''	var map_sprites: Array = Session.city.sprites.duplicate(true)
	var map_obstacles: Array = Session.city.obstacles.duplicate(true)
	for base in Session.city.bases:
		var id := "hq-" + str(base.id)
		map_sprites.append({"file": "maps/pvp/hq.png", "x": base.x, "y": base.y, "width": 540, "height": 540, "buildingId": id})
		map_obstacles.append({"id": id, "x": base.x, "y": base.y, "width": 378, "height": 378, "hp": 1e12, "headquarters": true, "owner": base.owner})
	for item in map_sprites:''')
s=s.replace('for item in Session.city.obstacles:', 'for item in map_obstacles:')
s=s.replace('"index": walls.size() - 1}', '"index": walls.size() - 1, "headquarters": item.get("headquarters", false), "owner": int(item.get("owner", -1))}')
s=s.replace('draw_arc(Vector2(base.x, base.y), 100,','draw_arc(Vector2(base.x, base.y), float(base.get("radius", Session.city.points[0].get("radius", 200))) * 2.5,')
s=s.replace('draw_arc(Vector2(point.x, point.y), 100,','draw_arc(Vector2(point.x, point.y), float(point.get("radius", 180)),')
s=s.replace('func damage_building(body: Object, weapon: Dictionary)', 'func damage_building(body: Object, weapon: Dictionary, attacker = null)')
s=s.replace('damage *= float(weapon.get("nativePayload", {}).get("AntiBuilding", 1))','''if attacker != null:
		var kind := "melee" if weapon.get("type", "") == "melee" else "shooting"
		damage *= 1 + (float(attacker.model.unit.get("attackBonuses", {}).get(kind, 0)) + attacker.abilities.attack_bonus(kind)) / 100.0
	if building.headquarters:
		if attacker != null and attacker.team != building.owner: headquarters_hit.emit(building.owner, damage / 500.0, attacker)
		return''')
s+='''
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
''';p.write_text(s,'utf-8')
p=r/'scripts/battle_world.gd';s=p.read_text('utf-8').replace('\tcity.building_destroyed.connect', '''	city.headquarters_hit.connect(func(team, damage, _attacker):
		gauge[team] = maxf(0, float(gauge[team]) - float(damage)); score_changed.emit()
		if gauge[team] <= 0: finish_match())
	city.building_destroyed.connect''');p.write_text(s,'utf-8')
p=r/'scripts/battle_screen.gd';s=p.read_text('utf-8').replace('world.player.position = world.city.open_position(Vector2(base.x, base.y))','world.player.position = Vector2(base.x, base.y)\n\tworld.city.allow_roof_exit(world.player)');p.write_text(s,'utf-8')
p=r/'scripts/components/unit_motor.gd';s=p.read_text('utf-8').replace('\tactor.move_and_slide()','\tactor.get_parent().city.update_roof_exit(actor)\n\tactor.move_and_slide()');p.write_text(s,'utf-8')
p=r/'scripts/components/projectile_system.gd';s=p.read_text('utf-8').replace('world.city.damage_building(terrain.collider, weapon)','world.city.damage_building(terrain.collider, weapon, p.owner)').replace('world.city.damage_building(building.body, splash)','world.city.damage_building(building.body, splash, p.owner)').replace('world.city.damage_building(building.body, w)','world.city.damage_building(building.body, w, actor)')
s=s.replace('var terrain: Dictionary = world.get_world_2d().direct_space_state.intersect_ray(PhysicsRayQueryParameters2D.create(start, end, 1))','''var ray := PhysicsRayQueryParameters2D.create(start, end, 1)
		for body in p.owner.get_meta("roof_exit", []): ray.exclude.append(body.get_rid())
		var terrain: Dictionary = world.get_world_2d().direct_space_state.intersect_ray(ray)''')
s=s.replace('var dimensions := tex.get_size() * float(data.get("scale", 1)) * 2.6','''var frames := maxi(1, int(data.get("frames", 1)))
		var cell := Vector2(tex.get_width() / frames, tex.get_height())
		var frame := int(float(p.age) * float(data.get("frameFps", 0))) % frames
		var dimensions := cell * float(data.get("scale", 1)) * 2.6
		dimensions.y *= float(data.get("lengthScale", 1))''')
s=s.replace('draw_set_transform(p.position - Vector2(0, elevation), p.direction.angle() + PI / 2 + deg_to_rad(float(data.get("rotation", 0))))\n\t\tdraw_texture_rect(tex, Rect2(-dimensions / 2, dimensions), false, Color(1, 1, 1, float(data.get("alpha", 1))))','''draw_set_transform(p.position + p.direction * float(data.get("forwardOffset", 0)) * 2.6 - Vector2(0, elevation), p.direction.angle() + PI / 2 + deg_to_rad(float(data.get("rotation", 0)) + float(data.get("spinDegreesPerSecond", 0)) * float(p.age)))
		if data.get("tracer", false) and not data.has("trail"): draw_line(Vector2.ZERO, Vector2(0, minf(65, p.speed * 0.035)), Color("ffe8aa"), 4)
		draw_texture_rect_region(tex, Rect2(-dimensions / 2, dimensions), Rect2(Vector2(frame * cell.x, 0), cell), Color(1, 1, 1, float(data.get("alpha", 1))))''')
p.write_text(s,'utf-8')
p=r/'tests/combat_smoke.gd';s=p.read_text('utf-8').replace('world.city.walls.size() == 87','world.city.walls.size() == 93');p.write_text(s,'utf-8')