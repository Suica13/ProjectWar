extends SceneTree

const Scale = preload("res://scripts/maps/battlefield_scale.gd")
const EXPECTED := {
	"TRAINING": Vector2(6000,3750), "BREAKTHROUGH_TEST": Vector2(10000,5000),
	"DENSE_FOREST": Vector2(7500,5000), "DOANS_ISLAND": Vector2(15000,10000),
	"PVP_NY_1": Vector2(16000,10000), "PVP_RIVER_DAY": Vector2(15900,9900),
	"ODESSA_01": Vector2(16000,10000), "ODESSA_TILE": Vector2(16000,10000),
	"PVP_FOREST_PASS": Vector2(16800,9600), "ORBITAL_FRONT_3BASE": Vector2(24000,16000),
	"NEWCITY_01": Vector2(9600,6000), "HK_XMAS": Vector2(9600,6000), "HK_NEWYEAR": Vector2(9600,6000),
}

var failures := 0
var checks := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures < 15: push_error(label)

func run():
	var session = root.get_node("Session")
	session.create_room()
	for entry in session.map_catalog:
		if entry.id in EXPECTED: check(Vector2(entry.width,entry.height)==EXPECTED[entry.id],entry.id+" room dimensions")
	for id in EXPECTED:
		session.room.variant = "breakthrough" if id == "BREAKTHROUGH_TEST" else "base_assault"
		session.select_map(id)
		var map: Dictionary = session.city
		var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/maps/"+id+".json"))
		check(id == map.id and Vector2(map.width,map.height) == EXPECTED[id],id+" load")
		Scale.apply(map)
		check(Vector2(map.width,map.height) == EXPECTED[id],id+" scale once")
		check(map.tileWidth * map.columns == map.width and map.tileHeight * map.rows == map.height,id+" tile grid")
		if id in ["NEWCITY_01","HK_XMAS","HK_NEWYEAR"]:
			check(map == raw,id+" unmodified")
			continue
		for key in ["waterTileMask","mountainTileMask","forestTileMask","tilesets"]:
			check(map.get(key) == raw.get(key),id+" source "+key)
		for key in ["terrainChunks","sprites","obstacles","bases","points","spawns","terraces","ramps","waterRegions"]:
			for i in raw.get(key,[]).size():
				var before: Dictionary = raw[key][i]
				var after: Dictionary = map[key][i]
				for field in ["x","y","width","height","radius","hitWidth","hitHeight","mountScale","shadowLength"]:
					if before.has(field):
						check(is_equal_approx(after[field],before[field]*1.25),id+" "+key+" "+field)
				for field in ["low","high","z","angle","padding","pivotX","pivotY","hp"]:
					if before.has(field): check(after[field] == before[field],id+" unchanged "+field)
				for j in before.get("shipHull",[]).size():
					for k in before.shipHull[j].size():
						check(is_equal_approx(after.shipHull[j][k],before.shipHull[j][k]*1.25),id+" carrier polygon")
		if id == "BREAKTHROUGH_TEST":
			check(map.sectors == [1250.0,3750.0,6250.0,8750.0],"stage lines")
			for i in map.cover.size():
				check(map.cover[i] == [map.obstacles[i].x,map.obstacles[i].y],"painted and physical baffles")
		print("SCALE ",id," ",map.width," x ",map.height)
	print("MAP SCALE ",EXPECTED.size()," maps, ",checks," checks, ",failures," failures")
	quit(1 if failures else 0)
