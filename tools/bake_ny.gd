extends SceneTree
## Rebuild the runtime map from the editable TMX, using Tiled's own reader.
const ID := "PVP_NY_1"
const SRC := "res://maps/PVP_NY_1/"
const OUT := "res://assets/maps/PVP_NY_1/"
const WORLD := 80
const TILE := 32
const SCALE := float(WORLD) / TILE
const PAGE := 1024
const PAD := 2

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var cli := args[0] if args.size() else "tiled"
	var source := ProjectSettings.globalize_path(SRC + ID + ".tmx")
	var tmp := ProjectSettings.globalize_path("user://ny-import.json")
	var log := []
	if OS.execute(cli, ["--embed-tilesets", "--export-map", "json", source, tmp], log, true) != 0:
		printerr("Tiled export failed: ", log)
		quit(1)
		return
	var doc = JSON.parse_string(FileAccess.get_file_as_string(tmp))
	if not doc is Dictionary or not bake(doc, tmp.get_base_dir()):
		printerr("Invalid city map. Check dimensions, layer names, tiles and object anchors.")
		quit(1)
		return
	quit(0)

func bake(doc: Dictionary, base_dir: String) -> bool:
	if doc.infinite or doc.orientation != "orthogonal" or doc.tilewidth != TILE or doc.tileheight != TILE: return false
	var cols := int(doc.width)
	var rows := int(doc.height)
	var cells := cols * rows
	var data := {"id":ID,"source":ID+".tmx","name":"[M]废弃都市","environment":"ground",
		"width":cols*WORLD,"height":rows*WORLD,"columns":cols,"rows":rows,
		"tileWidth":WORLD,"tileHeight":WORLD,"terrainChunks":[],"sprites":[],"obstacles":[],
		"bases":[],"points":[],"spawns":[],"headquartersReady":true}
	for property in doc.get("properties", []):
		if property.name == "lightAngle":
			data.lightAngle = float(property.value)
		elif property.name == "overviewY":
			data.overviewY = clampf(float(property.value),0,1)
		elif property.name in ["timeOfDay","timeMode","dayLengthSeconds"]:
			data[property.name] = property.value
		elif property.name == "weather":
			data.weather = str(property.value)
		elif property.name == "weatherIntensity":
			data.weatherIntensity = clampf(float(property.value),0,1)
	var tiles := {}
	var buildings := {}
	var water_gids := {}
	for ts in doc.tilesets:
		if ts.has("image"):
			var sheet := Image.load_from_file(base_dir.path_join(ts.image).simplify_path())
			if not sheet or ts.tilewidth != TILE or ts.tileheight != TILE: return false
			sheet.convert(Image.FORMAT_RGBA8)
			for spec in ts.get("tiles", []):
				if spec.get("type") == "Water": water_gids[int(ts.firstgid) + int(spec.id)] = true
			for i in int(ts.tilecount):
				var pos := Vector2i(i % int(ts.columns), floori(float(i) / ts.columns)) * TILE
				tiles[int(ts.firstgid)+i] = sheet.get_region(Rect2i(pos, Vector2i.ONE*TILE))
		else:
			for tile in ts.tiles:
				var path := base_dir.path_join(tile.image).simplify_path()
				# Portable Tiled images carry their origin ID. Keep existing Godot resource
				# paths (including saved drafts and the lighting lookup) unchanged.
				var file_name:=path.get_file()
				if path.get_base_dir()==ProjectSettings.globalize_path(SRC+"tilesets") and file_name.begins_with(ID+"_"):
					var runtime_path:=OUT+file_name.trim_prefix(ID+"_")
					if not FileAccess.file_exists(runtime_path) or FileAccess.get_sha256(path)!=FileAccess.get_sha256(runtime_path):
						printerr("NY source differs from runtime art: ",path)
						return false
					if runtime_path.get_file()!="ruin.png":
						var paired:=path.get_basename()+"-ruin.png"
						if not FileAccess.file_exists(paired) or FileAccess.get_sha256(paired)!=FileAccess.get_sha256(runtime_path.get_basename()+"-ruin.png"):return false
					path=ProjectSettings.globalize_path(runtime_path)
				if not path.begins_with(ProjectSettings.globalize_path(OUT)) or not FileAccess.file_exists(path): return false
				# The standalone rubble tile is scenery. Never treat it as a live building.
				if path.get_file() == "ruin.png": continue
				var ruin_path := path.get_basename()+"-ruin.png"
				var ruin := Image.load_from_file(ruin_path)
				var intact := Image.load_from_file(path)
				if not ruin or not intact or ruin.get_size() != intact.get_size() or intact.get_size() != Vector2i(tile.imagewidth,tile.imageheight):
					printerr("Missing or mismatched building pair: ",path," / ",ruin_path)
					return false
				var shadow := 12.0
				for property in tile.get("properties", []):
					if property.name == "shadowLength":
						shadow = clampf(float(property.value), 0.0, 64.0)
				buildings[int(ts.firstgid)+int(tile.id)] = {"file":"maps/"+ID+"/"+path.get_file(),"shadowLength":shadow*SCALE}
	var terrain := Image.create(cols*TILE, rows*TILE, false, Image.FORMAT_RGBA8)
	var wet := PackedByteArray()
	wet.resize(cells)
	wet.fill(48)
	var names := []
	for layer in doc.layers:
		names.append(layer.name)
		if layer.get("offsetx",0) or layer.get("offsety",0): return false
		if layer.type == "tilelayer":
			if layer.data.size() != cells: return false
			for i in cells:
				var raw := int(layer.data[i])
				if not raw: continue
				var gid := raw & 0x0fffffff
				if not tiles.has(gid): return false
				if layer.name == "Water" and water_gids.has(gid): wet[i] = 49
				if layer.name == "Bridges": wet[i] = 48
				if not tiles.has(raw):
					var copy: Image = tiles[gid].duplicate()
					if raw & 0x20000000:
						copy.rotate_90(CLOCKWISE)
						copy.flip_x()
					if raw & 0x80000000: copy.flip_x()
					if raw & 0x40000000: copy.flip_y()
					tiles[raw] = copy
				var cell := Vector2i(i % cols, floori(float(i)/cols))
				terrain.blend_rect(tiles[raw], Rect2i(0,0,TILE,TILE), cell*TILE)
		elif layer.type == "objectgroup":
			for obj in layer.objects:
				var p := Vector2(obj.x,obj.y) * SCALE
				if layer.name == "Buildings":
					if not buildings.has(int(obj.gid)) or obj.rotation != 0: return false
					var size := Vector2(obj.width,obj.height) * SCALE
					p += Vector2(size.x,-size.y)*0.5
					var key := "ny-" + str(int(obj.id))
					var spec: Dictionary = buildings[int(obj.gid)]
					data.sprites.append({"file":spec.file,"shadowLength":spec.shadowLength,"x":p.x,"y":p.y,"width":size.x,"height":size.y,
						"buildingId":key,"destroyedFile":str(spec.file).get_basename()+"-ruin.png"})
					data.obstacles.append({"id":key,"x":p.x,"y":p.y,"width":size.x-8*SCALE,"height":size.y-8*SCALE,"hp":20000})
				elif layer.name == "Objectives":
					data.points.append({"id":"point-"+obj.name,"name":obj.name,"number":int(obj.name),"x":p.x,"y":p.y,"radius":180})
				elif layer.name in ["West HQ","East HQ"]:
					var side := int(layer.name == "East HQ")
					var number := ("XYZ" if side else "ABC").find(obj.name)+1
					var hq := {"id":"base-"+obj.name,"name":obj.name,"number":number,"owner":side,"x":p.x,"y":p.y,"angle":0}
					data.bases.append(hq)
					if number == 1: data.spawns.append(hq)
				else: return false
		else: return false
	for required in ["Ground","Water","Ground 2","Bridges","Buildings","Props","Objectives","West HQ","East HQ"]:
		if not names.has(required): return false
	if data.points.size()!=6 or data.bases.size()!=4 or data.spawns.size()!=2: return false
	if names.find("Water") > names.find("Ground 2") or names.find("Ground 2") > names.find("Bridges"): return false
	data.points.sort_custom(func(a,b):return a.number<b.number)
	for point in data.points:
		for suffix in ["_Light",""]:
			data.sprites.append({"file":"maps/PVP_HK_01/ControlPoint_A"+suffix+".png","x":point.x,"y":point.y,"width":200,"height":248,"angle":0,"label":"ControlPoint_A"})
	data.waterTileMask = wet.get_string_from_ascii()
	if "--check" in OS.get_cmdline_user_args():
		print("Checked ",ID," buildings=",data.obstacles.size()," without writing map files")
		return true
	for y in range(0,rows*TILE,PAGE):
		for x in range(0,cols*TILE,PAGE):
			var w := mini(PAGE,cols*TILE-x)
			var h := mini(PAGE,rows*TILE-y)
			var page := Image.create(w+PAD*2,h+PAD*2,false,Image.FORMAT_RGBA8)
			page.blit_rect(terrain,Rect2i(x-PAD,y-PAD,w+2*PAD,h+2*PAD),Vector2i.ZERO)
			var file := "terrain-%d-%d.webp" % [x/PAGE, y/PAGE]
			if page.save_webp(OUT+file,false)!=OK: return false
			data.terrainChunks.append({"file":"maps/"+ID+"/"+file,"x":x*SCALE,"y":y*SCALE,"width":w*SCALE,"height":h*SCALE,"padding":PAD})
	var result := FileAccess.open("res://data/maps/"+ID+".json", FileAccess.WRITE)
	if result == null: return false
	result.store_string(JSON.stringify(data))
	print("Baked ",ID," buildings=",data.obstacles.size()," chunks=",data.terrainChunks.size())
	return true
