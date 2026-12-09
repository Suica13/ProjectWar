extends RefCounted

const LABELS = {"elite":"歼灭精英小队", "hold":"占领并守住 30 秒", "cargo":"回收重要物资", "base":"摧毁野战基地", "delivery":"物资提交区", "exit":"撤离区", "supply":"米迪亚补给点"}
const SYMBOLS = {"elite":"1","hold":"2","cargo":"3","base":"4","delivery":"3B","exit":"撤","supply":"+","entry0":"A","entry1":"B"}
const ENEMIES = 12
const WORLD_SCALE := 1.25

static func generate(map:Dictionary, operation_seed:int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = operation_seed
	# Reflect the terrain and its gameplay masks together so preview and simulation agree.
	var flip_x:=rng.randf()<0.5
	var flip_y:=rng.randf()<0.5
	for chunk in map.terrainChunks:
		if flip_x:chunk.x=map.width-chunk.x-chunk.width
		if flip_y:chunk.y=map.height-chunk.y-chunk.height
		chunk.flip_x=flip_x;chunk.flip_y=flip_y
	for key in ["waterTileMask","mountainTileMask"]:
		var mask:String=map[key]
		var rows:=PackedStringArray()
		for row in range(int(map.rows)):
			var y:int=int(map.rows)-1-row if flip_y else row
			var line:=mask.substr(y*int(map.columns),int(map.columns))
			rows.append(line.reverse() if flip_x else line)
		map[key]="".join(rows)
	var corners := [Vector2(400,400), Vector2(5600,400), Vector2(400,3600), Vector2(5600,3600)]
	var sites := []
	for y in [900,2050,3150]:
		for x in [1350,3000,4650]:
			sites.append(Vector2(x+rng.randi_range(-230,230),y+rng.randi_range(-170,170)))
	var markers := {}
	for key in ["entry0","entry1","exit","elite","hold","cargo","base","delivery","supply"]:
		var pool:Array = corners if key in ["entry0","entry1","exit"] else sites
		var p:Vector2 = pool.pop_at(rng.randi_range(0,pool.size()-1))
		p=dry_land(map,p)
		markers[key] = {"id":key,"x":p.x,"y":p.y,"name":LABELS.get(key,"空降入口 "+str(SYMBOLS[key]))}
	var patrol_route := ["elite","hold","delivery","cargo"]
	for i in range(patrol_route.size()-1,0,-1):
		var j:=rng.randi_range(0,i)
		var swap=patrol_route[i]
		patrol_route[i]=patrol_route[j];patrol_route[j]=swap
	map.patrol_route=patrol_route
	map.enemy_roster=[]
	for index in range(ENEMIES):
		var pool:=["MS_07B","MS_09"] if index<3 else ["MS_06F","MS_06F","MS_09"]
		map.enemy_roster.append(pool[rng.randi_range(0,pool.size()-1)])
	map.expedition = markers
	map.name = "边境合约模式"
	map.points = []
	map.bases = []
	for spec in [["supply",0],["base",1]]:
		var base:Dictionary = markers[spec[0]].duplicate()
		base.merge({"owner":spec[1],"number":1,"angle":0,"hp":24000})
		map.bases.append(base)
	map.sprites = []
	map.obstacles = []
	# Scatter small wooded barriers, keeping clear approaches around mission sites.
	var forest:PackedByteArray="0".repeat(int(map.columns*map.rows)).to_ascii_buffer()
	for i in range(38):
		var p := Vector2(rng.randf_range(240,5760),rng.randf_range(240,3760))
		p=dry_land(map,p)
		if markers.values().any(func(m):return p.distance_to(Vector2(m.x,m.y))<530):continue
		for row in range(-3,4):
			for col in range(-3,4):
				var x:=clampi(int(p.x/map.tileWidth)+col,0,int(map.columns)-1)
				var y:=clampi(int(p.y/map.tileHeight)+row,0,int(map.rows)-1)
				if col*col+row*row<=10:forest[y*int(map.columns)+x]=49
		map.sprites.append({"file":"maps/DENSE_FOREST/Woods_1_B.png","x":p.x,"y":p.y,"width":270,"height":270,"canopy":true})
		map.obstacles.append({"id":"grove%d"%i,"x":p.x,"y":p.y,"width":96,"height":96,"hp":15000})
	map.forestTileMask=forest.get_string_from_ascii()
	# Scale world geometry and tile dimensions together, preserving mask alignment.
	for key in ["width", "height", "tileWidth", "tileHeight"]: map[key] *= WORLD_SCALE
	for collection in [map.terrainChunks, map.sprites, map.obstacles, map.bases, map.expedition.values()]:
		for item in collection:
			for key in ["x", "y", "width", "height"]:
				if item.has(key): item[key] *= WORLD_SCALE

static func dry_land(map:Dictionary, point:Vector2) -> Vector2:
	var origin:=Vector2i(point/Vector2(map.tileWidth,map.tileHeight))
	for radius in range(16):
		for y in range(-radius,radius+1):
			for x in range(-radius,radius+1):
				if maxi(absi(x),absi(y))!=radius:continue
				var cell:=origin+Vector2i(x,y)
				if cell.x<4 or cell.y<4 or cell.x>=map.columns-4 or cell.y>=map.rows-4:continue
				var index:=cell.y*int(map.columns)+cell.x
				if map.waterTileMask[index]=="0" and map.mountainTileMask[index]=="0":
					return (Vector2(cell)+Vector2.ONE*0.5)*Vector2(map.tileWidth,map.tileHeight)
	return point
