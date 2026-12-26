extends SceneTree
## Standalone Tiled peninsula study. No map registration or writes to playable maps.
const DIR := "res://maps/templates/"
const NY := "res://maps/PVP_NY_1/"
const TILE := 32
const SHEET_COLS := 32
# Existing atlas: city GIDs 1..56, canal 57..440, custom coast starts at 441.
const FIRST := 441
var pieces := []
var known := {}
var water_tiles := []
var segments := []
var canal := Image.load_from_file(NY+"tilesets/PVP_NY_1_canal.png")
var roads := Image.load_from_file(NY+"tilesets/PVP_NY_1_roads.png")

func _initialize():
	var cfg = JSON.parse_string(FileAccess.get_file_as_string(DIR+"peninsula.json"))
	if not cfg is Dictionary or not generate(cfg):
		printerr("Check peninsula dimensions, bend radius and road clearance.")
		quit(1)
		return
	quit()

func add_tile(img: Image, wet: bool) -> int:
	# Equal pixels with different gameplay tags must keep separate IDs.
	var key := str(int(wet))+Marshalls.raw_to_base64(img.get_data())
	if not known.has(key):
		known[key] = pieces.size()
		if wet: water_tiles.append(pieces.size())
		pieces.append(img)
	return FIRST+int(known[key])

# Project to closest point on a connected line. x = signed distance (land positive),
# y = cumulative arc length. Both use source pixels, not world coordinates.
func project(p: Vector2, nearby: Array) -> Vector2:
	var best := INF
	var result := Vector2.ZERO
	for s in nearby:
		var local: Vector2 = p-s.start
		var along := clampf(local.dot(s.dir),0,s.length)
		var d := local.distance_squared_to(s.dir*along)
		if d < best:
			best = d
			result = Vector2(sqrt(d)*signf(local.cross(s.dir)),s.arc+along)
	return result

func generate(cfg: Dictionary) -> bool:
	var rx := int(cfg.radiusX)
	var ry := int(cfg.radiusY)
	var neck := int(cfg.straight)
	var margin := int(cfg.waterMargin)
	var steps := int(cfg.segmentsPerQuadrant)
	var offset := float(cfg.roadInset)*TILE
	if steps<4 or steps>128 or margin<2 or neck<1 or offset<72 or min(rx,ry)<6: return false
	if min(rx,ry)**2/float(max(rx,ry))*TILE <= offset+36: return false
	var cols := 2*(rx+margin)
	var rows := neck+ry+margin
	if cols*rows>32000: return false
	var center := Vector2(margin+rx,neck)*TILE
	var start := Vector2(margin,-1)*TILE
	var arc := 0.0
	# Generate half the shoreline and mirror it, as in the southern end of NY.
	for i in steps+1:
		var t := PI*0.5*i/steps
		var end := center+Vector2(-rx*cos(t),ry*sin(t))*TILE
		var length := start.distance_to(end)
		segments.append({"start":start,"dir":start.direction_to(end),"length":length,"arc":arc,
			"bounds":Rect2(start,end-start).abs().grow(offset+36)})
		arc += length
		start = end
	var layers := {"Ground":[],"Roads":[],"Water":[]}
	for y in rows:
		for x in cols:
			var mirror := x>=cols/2
			var cell := Vector2(cols-1-x if mirror else x,y)*TILE
			var mid := cell+Vector2.ONE*16
			var nearby := []
			for s in segments:
				if s.bounds.intersects(Rect2(cell,Vector2.ONE*TILE)): nearby.append(s)
			var d := project(mid,segments).x
			layers.Ground.append(18)
			var asphalt := 0
			var bank := 0
			if d < -40:
				bank = 57+192+x%4+16*(y%4)
			elif d < offset+60:
				var curb := Image.create(TILE,TILE,false,Image.FORMAT_RGBA8)
				var street := Image.create(TILE,TILE,false,Image.FORMAT_RGBA8)
				for v in TILE:
					for u in TILE:
						var coord := project(cell+Vector2(31.5-u if mirror else u+0.5,v+0.5),nearby)
						var row := floori(64-coord.x)
						var col := floori(coord.y)%128
						if row>80:
							curb.set_pixel(u,v,canal.get_pixel((x*TILE+u)%128,384+(y*TILE+v)%128))
						elif row>=28:
							curb.set_pixel(u,v,canal.get_pixel(col,row))
						var h := floori(absf(coord.x-offset))
						if h<=35:
							street.set_pixel(u,v,roads.get_pixel(col,63 if h==0 else 63-maxi(h,2)))
				if curb.get_used_rect().has_area(): bank = add_tile(curb,d<0)
				if street.get_used_rect().has_area(): asphalt = add_tile(street,false)
			layers.Roads.append(asphalt)
			layers.Water.append(bank)
	return save_tiles(cols,rows,layers)

func save_tiles(cols: int, rows: int, layers: Dictionary) -> bool:
	var sheet := Image.create(SHEET_COLS*TILE,ceili(pieces.size()/float(SHEET_COLS))*TILE,false,Image.FORMAT_RGBA8)
	for i in pieces.size():
		sheet.blit_rect(pieces[i],Rect2i(0,0,TILE,TILE),Vector2i(i%SHEET_COLS,i/SHEET_COLS)*TILE)
	if sheet.save_png(DIR+"shore.png")!=OK: return false
	var ts := FileAccess.open(DIR+"shore.tsx",FileAccess.WRITE)
	if not ts: return false
	ts.store_line('<tileset name="Shore" tilewidth="32" tileheight="32" columns="%d" tilecount="%d">'%[SHEET_COLS,pieces.size()])
	ts.store_line('<image source="shore.png" width="%d" height="%d"/>'%[sheet.get_width(),sheet.get_height()])
	for id in water_tiles: ts.store_line('<tile id="%d" type="Water"/>'%id)
	ts.store_line('</tileset>')
	var map := FileAccess.open(DIR+"peninsula.tmx",FileAccess.WRITE)
	if not map: return false
	map.store_line('<map version="1.10" orientation="orthogonal" renderorder="right-down" width="%d" height="%d" tilewidth="32" tileheight="32" infinite="0">'%[cols,rows])
	map.store_line('<tileset firstgid="1" source="../PVP_NY_1/tilesets/PVP_NY_1_terrain.tsx"/>')
	map.store_line('<tileset firstgid="57" source="../PVP_NY_1/tilesets/PVP_NY_1_canal.tsx"/>')
	map.store_line('<tileset firstgid="%d" source="shore.tsx"/>'%FIRST)
	var id := 1
	for layer in layers:
		map.store_line('<layer id="%d" name="%s" width="%d" height="%d"><data encoding="csv">'%[id,layer,cols,rows])
		for y in rows:
			var line: Array = layers[layer].slice(y*cols,(y+1)*cols)
			map.store_line(",".join(line)+("," if y+1<rows else ""))
		map.store_line('</data></layer>')
		id += 1
	map.store_line('</map>')
	print("Peninsula ",cols," x ",rows,", unique tiles ",pieces.size(),", wet ",water_tiles.size())
	return true

