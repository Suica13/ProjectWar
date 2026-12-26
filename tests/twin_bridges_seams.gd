extends SceneTree
## Run from the project checkout after baking Twin Bridges.
const SRC := "res://maps/PVP_NY_1/"
const DATA := "res://data/maps/PVP_NY_1.json"
var failures := 0
var total := 0

func check(ok: bool, label: String) -> void:
	total += 1
	if not ok:
		printerr("FAIL ", label)
		failures += 1

func edges(image: Image, rect: Rect2i) -> Array:
	var x := rect.position.x
	var y := rect.position.y
	var w := rect.size.x
	var h := rect.size.y
	return [
		image.get_region(Rect2i(x,y,w,1)).get_data(),
		image.get_region(Rect2i(x+w-1,y,1,h)).get_data(),
		image.get_region(Rect2i(x,y+h-1,w,1)).get_data(),
		image.get_region(Rect2i(x,y,1,h)).get_data()
	]

func check_lawns() -> void:
	var source := Image.load_from_file(SRC+"tilesets/PVP_NY_1_terrain.png")
	var parser := XMLParser.new()
	if parser.open(SRC+"tilesets/PVP_NY_1_terrain.tsx") != OK:
		check(false,"city.tsx")
		return
	var profiles := {}
	while parser.read() == OK:
		if parser.get_node_type() != XMLParser.NODE_ELEMENT or parser.get_node_name() != "wangtile": continue
		var id := int(parser.get_named_attribute_value("tileid"))
		var w := parser.get_named_attribute_value("wangid").split(",")
		# Tiled stores corners clockwise, starting at the top right.
		var corners := w[7]+w[1]+w[3]+w[5]
		var pos := Vector2i(id%8, floori(id/8.0))*32
		var rim := edges(source,Rect2i(pos,Vector2i(32,32)))
		if profiles.has(corners):
			check(profiles[corners] == rim, "matching borders for terrain variant "+str(id))
		else:
			profiles[corners] = rim
	check(profiles.size()==16,"all grass/paving combinations")
	for a in profiles:
		for b in profiles:
			if a[1]+a[2] == b[0]+b[3]:
				check(profiles[a][1]==profiles[b][3],"grass east "+a+" to "+b)
			if a[3]+a[2] == b[0]+b[1]:
				check(profiles[a][2]==profiles[b][0],"grass south "+a+" to "+b)

func check_roads() -> void:
	var source := Image.load_from_file(SRC+"tilesets/PVP_NY_1_roads.png")
	# Bits in each mask indicate the north, east, south and west exits.
	var masks := [10,5,15,11,3,9,12,6,14,13,7,15,10,5,4,8]
	var profile := source.get_region(Rect2i(0,31,1,66)).get_data()
	for id in masks.size():
		var pos := Vector2i(id%4, floori(id/4.0))*128
		var rim := edges(source,Rect2i(pos,Vector2i(128,128)))
		for side in 4:
			if masks[id] & (1<<side):
				check(rim[side].slice(31*4,97*4)==profile,"road %d edge %d" % [id,side])

func check_city() -> void:
	var city = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	var map := Image.create(int(city.columns)*32,int(city.rows)*32,false,Image.FORMAT_RGBA8)
	for chunk in city.terrainChunks:
		var page := Image.new()
		if page.load_webp_from_buffer(FileAccess.get_file_as_bytes("res://assets/"+chunk.file)) != OK:
			check(false,chunk.file)
			return
		page.convert(Image.FORMAT_RGBA8)
		var inset := Vector2i.ONE*int(chunk.padding)
		map.blit_rect(page,Rect2i(inset,page.get_size()-inset*2),Vector2i(roundi(chunk.x*32.0/city.tileWidth),roundi(chunk.y*32.0/city.tileHeight)))
	# Repeated open water must match on either side of the peninsula.
	for cell in [Vector2i(36,60),Vector2i(116,60),Vector2i(40,80),Vector2i(116,80)]:
		var pos: Vector2i = cell*32
		var rim := edges(map,Rect2i(pos,Vector2i(128,128)))
		for side in [1,2]:
			var delta := Vector2i.RIGHT if side==1 else Vector2i.DOWN
			var neighbor := edges(map,Rect2i(pos+delta*128,Vector2i(128,128)))
			check(rim[side]==neighbor[(side+2)%4],"canal "+str(cell)+" edge "+str(side))
	for bridge in [28,108]:
		for i in range(1,6):
			var x: int = (bridge+4*i)*32
			var edge := Rect2i(x,72*32,1,128)
			var right := map.get_region(edge).get_data()
			edge.position.x -= 1
			check(map.get_region(edge).get_data()==right,"bridge "+str(x))

	# Road surface must continue under the trim, even at the abutments.
	var asphalt := Image.load_from_file(SRC+"tilesets/PVP_NY_1_roads.png")
	asphalt.convert(Image.FORMAT_RGBA8)
	var lane := asphalt.get_region(Rect2i(0,38,128,49)).get_data()
	for bridge in [28,108]:
		for span in 6:
			var deck := Rect2i(bridge*32+span*128,72*32+38,128,49)
			check(map.get_region(deck).get_data()==lane,"deck %d span %d" % [bridge,span])
		# Compare the repeated lengths of railing between the stone end caps.
		var left := Rect2i(bridge*32+80,72*32+23,96,79)
		var right := Rect2i(left.position+Vector2i(128,0),left.size)
		check(map.get_region(left).get_data()==map.get_region(right).get_data(),"continuous rails "+str(bridge))

	# Straight quays and the grass brush share the same paving texture.
	var tiles := Image.load_from_file(SRC+"tilesets/PVP_NY_1_terrain.png")
	tiles.convert(Image.FORMAT_RGBA8)
	var paving := tiles.get_region(Rect2i(32,64,32,32))
	var strips := {48:Rect2i(0,0,12,32),19:Rect2i(20,0,12,32),49:Rect2i(0,0,32,12),18:Rect2i(0,20,32,12)}
	for id: int in strips:
		var rect: Rect2i = strips[id]
		var origin := Vector2i(id%8,floori(id/8.0))*32
		check(tiles.get_region(Rect2i(origin+rect.position,rect.size)).get_data()==paving.get_region(rect).get_data(),"paving "+str(id))

func check_overlays() -> void:
	var canal := Image.load_from_file(SRC+"tilesets/PVP_NY_1_canal.png")
	var sea := Rect2i(0,384,128,128)
	var rim := edges(canal,sea)
	for side in 2:
		check(rim[side]==rim[side+2],"water wrap "+str(side))
		# A solid line on both edges also matches, but leaves a visible grid.
		var shades := {}
		for k in 128:
			var pos := Vector2i(k,0) if side==0 else Vector2i(127,k)
			shades[canal.get_pixelv(sea.position+pos)] = true
		check(shades.size()>8,"ripples cross water edge "+str(side))
	for block in 3:
		var trim := canal.get_region(Rect2i(128*block,256,128,128))
		for band in [Rect2i(0,0,128,23),Rect2i(0,38,128,49),Rect2i(0,116,128,12)]:
			check(trim.get_region(band).get_used_rect().has_area()==false,"transparent bridge %d %s" % [block,band])

func _initialize() -> void:
	check_overlays()
	check_lawns()
	check_roads()
	check_city()
	print("SEAM CHECKS ",total," failures=",failures)
	quit(failures)
