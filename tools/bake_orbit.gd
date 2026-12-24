extends SceneTree
## Bake the M-size colony battlefield from editable Tiled layers.
const ID := "ORBITAL_FRONT_3BASE"
const DATA := "res://data/maps/"+ID+".json"
const SOURCE := "res://maps/"+ID+"/"+ID+".tmx"
const PAGE := 1280
const FACTOR := 5.0
const ScaleRules = preload("res://scripts/core/ship_scale.gd")

# A sparse, hard-edged sky below the separate, slowly varying star layer.
func create_sky() -> bool:
	var sky := Image.create(PAGE*3,PAGE*2,false,Image.FORMAT_RGB8)
	sky.fill(Color("060c18"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 790106
	var colors := [Color("33455e"),Color("45566c"),Color("6b819d"),Color("a2b4c8")]
	for i in 3400:
		var x := rng.randi_range(2,sky.get_width()-3)
		var y := rng.randi_range(2,sky.get_height()-3)
		var level := int(pow(rng.randf(),3)*3.999)
		sky.set_pixel(x,y,colors[level])
		if level==3 and i%5==0:
			for d in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
				sky.set_pixelv(Vector2i(x,y)+d,Color("273951"))
	return sky.save_png(SOURCE.get_base_dir()+"/NightSkyWide.png")==OK

func _initialize() -> void:
	if not FileAccess.file_exists(SOURCE.get_base_dir()+"/NightSkyWide.png") and not create_sky():
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	var tiled := args[0] if args.size() else "tiled"
	var renderer := tiled.get_base_dir().path_join("tmxrasterizer.exe" if tiled.ends_with(".exe") else "tmxrasterizer")
	var src := ProjectSettings.globalize_path(SOURCE)
	var info := ProjectSettings.globalize_path("user://orbit.json")
	var png := ProjectSettings.globalize_path("user://orbit.png")
	var log := []
	if OS.execute(tiled, ["--embed-tilesets","--export-map","json",src,info],log,true) != 0 or \
			OS.execute(renderer, ["--no-smoothing","--hide-object-layers",src,png],log,true) != 0:
		printerr("Tiled error: ",log)
		quit(1)
		return
	var doc = JSON.parse_string(FileAccess.get_file_as_string(info))
	if not doc is Dictionary or not bake(doc, Image.load_from_file(png)):
		printerr("Invalid orbital layout or missing output path")
		quit(1)
		return
	quit()

# Bake hulls from the same alpha as the sprite so workers need no texture readback.
func ship_hulls(item: Dictionary) -> Array:
	var image := Image.load_from_file(ProjectSettings.globalize_path("res://assets/" + item.file))
	var mask := BitMap.new()
	mask.create_from_image_alpha(image, 0.5)
	var scale := Vector2(item.width,item.height) / Vector2(image.get_size())
	var contours := []
	for polygon in mask.opaque_to_polygons(Rect2i(Vector2i.ZERO,image.get_size()), 2.1):
		var bounds := Rect2(polygon[0],Vector2.ZERO)
		for p in polygon: bounds = bounds.expand(p)
		if bounds.get_area() < 160: continue # Ignore detached shrapnel.
		var flat := []
		for p in polygon:
			var offset: Vector2 = ((p-Vector2(image.get_size())*0.5)*scale).rotated(item.angle)
			flat.append(snappedf(offset.x,0.1))
			flat.append(snappedf(offset.y,0.1))
		contours.append(flat)
	return contours

func bake(doc: Dictionary, image: Image) -> bool:
	var map := {"id":ID,"name":"[M]碎星战线","environment":"space","width":19200,"height":12800,
		"columns":600,"rows":400,"tileWidth":32,"tileHeight":32,"headquartersReady":true,
		"layers":[],"tilesets":[],"waterRegions":[],"dryRegions":[],"mountainRegions":[],
		"bases":[],"points":[],"sprites":[],"obstacles":[],"terrainChunks":[]}
	if not image or image.get_size()!=Vector2i(PAGE*3,PAGE*2): return false
	var first := 0
	var files := {}
	for ts in doc.tilesets:
		if ts.name=="Objects": first=int(ts.firstgid)
		if ts.name=="Fleet":
			for tile in ts.tiles:
				files[int(ts.firstgid)+int(tile.id)]=str(tile.image).replace("\\","/").split("/assets/")[-1]
	if not first or files.size()!=8: return false
	for layer in doc.layers:
		if layer.type!="objectgroup": continue
		for obj in layer.objects:
			var x := roundi(obj.x*FACTOR)
			var y := roundi(obj.y*FACTOR)
			if layer.name=="Points":
				var objective := {"id":ID+"-point-"+str(int(obj.name)-1),"number":int(obj.name),"name":obj.name,"x":x,"y":y,"radius":210}
				for prop in obj.get("properties",[]):
					if prop.name == "flankDetour": objective.flankDetour = int(prop.value)
				map.points.append(objective)
				continue
			var props := {}
			for prop in obj.get("properties",[]): props[prop.name]=prop.value
			var gid := int(obj.gid)
			var item := {"x":x,"y":y,"width":roundi(obj.width*FACTOR),"height":roundi(obj.height*FACTOR),"angle":deg_to_rad(obj.rotation)}
			if files.has(gid):
				item.file=files[gid]
			elif gid>=first and gid<first+16:
				item.file="maps/"+ID+"/orbital.png"
				item.atlasCell=gid-first
			else: return false
			if not FileAccess.file_exists("res://assets/"+item.file): return false
			if layer.name=="Bases":
				var team := int(obj.name=="PapuaClass")
				if not obj.name in ["ColumbusClass","PapuaClass"]: return false
				var number := int(props.number)
				if number not in [1,2]: return false
				item.merge({"id":ID+"-base-"+str(team)+"-"+str(number-1),"owner":team,"number":number,"name":str(number),
					"ship":obj.name,"hitWidth":props.hitWidth,"hitHeight":props.hitHeight,
					"destroyedFile":"maps/"+ID+"/"+obj.name+"-wreck.png"})
				# One world scale for the original INI's hull, mount positions and gun art.
				var unit: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/units/"+obj.name+".json")).variants[0].unit
				var source := Image.load_from_file(ProjectSettings.globalize_path("res://assets/"+item.file))
				var body: Dictionary = unit.layers.filter(func(layer):return layer.name=="Body")[0]
				item.mountScale = ScaleRules.WORLD * ScaleRules.rig_factor(unit)
				var size := Vector2(source.get_size()) * float(body.scale) * float(item.mountScale)
				if absf(size.x-obj.width*FACTOR)>0.1 or absf(size.y-obj.height*FACTOR)>0.1:
					printerr("Use INI-scaled dimensions in Tiled for ",obj.name,": ",size/FACTOR)
					return false
				item.width = size.x
				item.height = size.y
				item.shipHull = ship_hulls(item)
				if item.shipHull.is_empty(): return false
				item.spriteAngle=item.angle
				item.angle=team*PI
				map.bases.append(item)
			elif layer.name=="Orbit":
				if props.has("hitWidth"):
					item.buildingId=obj.name
					map.obstacles.append({"id":obj.name,"x":x,"y":y,"width":props.hitWidth,"height":props.hitHeight,
						"hp":45000,"material":"structure","nonBlocking":false})
					if item.file.ends_with("-wreck.png"):
						var art := Image.load_from_file(ProjectSettings.globalize_path("res://assets/" + item.file))
						var wreck_size := Vector2(art.get_size()) * ScaleRules.WORLD * ScaleRules.HULL
						if wreck_size.distance_to(Vector2(obj.width,obj.height)*FACTOR) > 0.1:
							printerr("Use ship dimensions in Tiled for ",obj.name,": ",wreck_size/FACTOR)
							return false
						item.width = wreck_size.x
						item.height = wreck_size.y
						var hulls := ship_hulls(item)
						if hulls.is_empty(): return false
						map.obstacles.back().shipHull = hulls
				map.sprites.append(item)
			else: return false
	if map.bases.size()!=4 or map.points.size()!=5: return false
	map.bases.sort_custom(func(a,b):return a.id<b.id)
	for i in 4:
		if map.bases[i].owner!=floori(i/2.0) or map.bases[i].number!=1+i%2: return false
	map.points.sort_custom(func(a,b):return a.number<b.number)
	for i in 5:
		if map.points[i].number!=i+1: return false
	# Both fleets must be able to resupply immediately in front of the longer bow.
	# Map radii are in one-third world units (CityMap.base_radius).
	map.baseRadius = ceilf((maxf(map.bases[0].height,map.bases[2].height)*0.5+55.0)/3.0)
	map.spawns=map.bases.duplicate(true)
	image.convert(Image.FORMAT_RGBA8)
	for y in 2:
		for x in 3:
			var offset := Vector2i(x,y)*PAGE
			var tile := Image.create(PAGE+4,PAGE+4,false,Image.FORMAT_RGBA8)
			tile.blit_rect(image,Rect2i(offset-Vector2i(2,2),tile.get_size()),Vector2i.ZERO)
			var file := "maps/"+ID+"/stars-%d-%d.webp"%[x,y]
			if tile.save_webp("res://assets/"+file,false)!=OK: return false
			map.terrainChunks.append({"file":file,"width":6400,"height":6400,"x":x*6400,"y":y*6400,"padding":2})
	var f := FileAccess.open(DATA,FileAccess.WRITE)
	if not f: return false
	f.store_string(JSON.stringify(map,"",false,true))
	print("Baked orbital tiles ",map.terrainChunks.size()," objects ",map.sprites.size())
	return true
