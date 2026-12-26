extends SceneTree
## Run with --script res://tools/bake_river_day.gd -- <path to tiled.exe>
const ID := "PVP_RIVER_DAY"
const SOURCE := "res://maps/" + ID + "/" + ID + ".tmx"
const OUT := "res://assets/maps/" + ID + "/"
const TILE := 32
const CELL := 80
const SCALE := float(CELL) / TILE
const PAGE := 1024
const PAD := 2

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var tiled := args[0] if args.size() else "tiled"
	var renderer := tiled.get_base_dir().path_join("tmxrasterizer")
	if tiled.get_extension() == "exe": renderer = tiled.get_base_dir().path_join("tmxrasterizer.exe")
	var src := ProjectSettings.globalize_path(SOURCE)
	var info := ProjectSettings.globalize_path("user://river-day.json")
	var png := ProjectSettings.globalize_path("user://river-day-ground.png")
	var log := []
	if OS.execute(tiled, ["--embed-tilesets","--export-map","json",src,info],log,true) != 0 or \
			OS.execute(renderer, ["--no-smoothing","--ignore-visibility","--hide-object-layers",src,png],log,true) != 0:
		printerr("Tiled error: ",log)
		quit(1)
		return
	var doc = JSON.parse_string(FileAccess.get_file_as_string(info))
	if not doc is Dictionary or not bake(doc,info.get_base_dir(),Image.load_from_file(png)):
		printerr("Invalid River City TMX, object layer or output path")
		quit(1)
		return
	quit()

func bake(doc: Dictionary, base_dir: String, terrain: Image) -> bool:
	if not terrain or doc.infinite or doc.orientation != "orthogonal" or doc.tilewidth != TILE or doc.tileheight != TILE: return false
	var cols := int(doc.width)
	var rows := int(doc.height)
	if terrain.get_size() != Vector2i(cols,rows)*TILE: return false
	terrain.convert(Image.FORMAT_RGBA8)
	var data := {"id":ID,"source":ID+".tmx","environment":"ground","width":cols*CELL,"height":rows*CELL,
		"columns":cols,"rows":rows,"tileWidth":CELL,"tileHeight":CELL,"terrainChunks":[],"sprites":[],
		"obstacles":[],"bases":[],"points":[],"spawns":[],"headquartersReady":true}
	for prop in doc.properties:
		if prop.name in ["name","weather","weatherIntensity","timeOfDay","timeMode","dayLengthSeconds","lightAngle"]: data[prop.name] = prop.value
	var structures := {}
	for ts in doc.tilesets:
		if ts.has("image"): continue
		for tile in ts.tiles:
			var path := base_dir.path_join(tile.image).simplify_path()
			if path.get_base_dir() != ProjectSettings.globalize_path(OUT).trim_suffix("/") or not FileAccess.file_exists(path):
				printerr("Unexpected structure: ",path)
				return false
			var ruin_path := path.get_basename()+"-ruin.png"
			var ruin := Image.load_from_file(ruin_path)
			if not ruin or ruin.get_size()!=Vector2i(tile.imagewidth,tile.imageheight):
				printerr("Missing or mismatched rubble sprite: ",ruin_path)
				return false
			structures[int(ts.firstgid)+int(tile.id)] = "maps/"+ID+"/"+path.get_file()
	var wet := PackedByteArray()
	wet.resize(cols*rows)
	wet.fill(48)
	var layers := []
	for layer in doc.layers:
		if layer.get("offsetx",0) or layer.get("offsety",0): return false
		layers.append(layer.name)
		if layer.type == "tilelayer":
			if layer.data.size() != wet.size(): return false
			# The guardrails are only decoration. The road and plaza define dry cells.
			if layer.name in ["Water","Ground 2","Deck"]:
				for i in wet.size():
					if int(layer.data[i]) != 0: wet[i] = 49 if layer.name == "Water" else 48
			continue
		if layer.type != "objectgroup": return false
		for obj in layer.objects:
			var p := Vector2(obj.x,obj.y)*SCALE
			if layer.name == "Buildings":
				var gid := int(obj.get("gid",0))
				if not structures.has(gid) or obj.rotation != 0: return false
				var size := Vector2(obj.width,obj.height)*SCALE
				p += Vector2(size.x,-size.y)*0.5
				var key := "river-"+str(int(obj.id))
				data.sprites.append({"buildingId":key,"file":structures[gid],"x":p.x,"y":p.y,"width":size.x,
					"height":size.y,"destroyedFile":str(structures[gid]).get_basename()+"-ruin.png"})
				data.obstacles.append({"id":key,"x":p.x,"y":p.y,"width":size.x-8*SCALE,"height":size.y-8*SCALE,"hp":20000})
			elif layer.name == "Objectives":
				data.points.append({"id":"point-"+obj.name,"number":int(obj.name),"name":obj.name,"x":p.x,"y":p.y,"radius":180})
			elif layer.name in ["West HQ","East HQ"]:
				var side := int(layer.name=="East HQ")
				var number := ("XZ" if side else "AC").find(obj.name)+1
				if number == 0: return false
				var hq := {"id":"base-"+obj.name,"name":obj.name,"number":number,"owner":side,"x":p.x,"y":p.y,"angle":0}
				data.bases.append(hq)
				if number==1: data.spawns.append(hq)
			else: return false
	if layers.find("Water")<0 or layers.find("Water")>=layers.find("Ground 2") or layers.find("Water")>=layers.find("Deck"): return false
	if not data.has("name") or data.points.size()!=5 or data.bases.size()!=4 or data.spawns.size()!=2 or data.sprites.is_empty(): return false
	if data.bases.filter(func(b):return b.owner==0).size()!=2 or data.spawns[0].owner==data.spawns[1].owner: return false
	data.points.sort_custom(func(a,b): return a.number<b.number)
	data.spawns.sort_custom(func(a,b): return a.owner<b.owner)
	data.waterTileMask = wet.get_string_from_ascii()
	for y in range(0,terrain.get_height(),PAGE):
		for x in range(0,terrain.get_width(),PAGE):
			var w := mini(PAGE,terrain.get_width()-x)
			var h := mini(PAGE,terrain.get_height()-y)
			var page := Image.create(w+2*PAD,h+2*PAD,false,Image.FORMAT_RGBA8)
			page.blit_rect(terrain,Rect2i(x-PAD,y-PAD,w+2*PAD,h+2*PAD),Vector2i.ZERO)
			var file := "terrain-%d-%d.webp" % [x/PAGE,y/PAGE]
			if page.save_webp(OUT+file,false)!=OK: return false
			data.terrainChunks.append({"file":"maps/"+ID+"/"+file,"x":x*SCALE,"y":y*SCALE,"width":w*SCALE,"height":h*SCALE,"padding":PAD})
	var result := FileAccess.open("res://data/maps/"+ID+".json",FileAccess.WRITE)
	if result==null: return false
	result.store_string(JSON.stringify(data))
	print("Baked ",ID," buildings=",data.sprites.size()," chunks=",data.terrainChunks.size())
	return true
