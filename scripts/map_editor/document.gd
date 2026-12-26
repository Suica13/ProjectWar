extends RefCounted
## Editable coordinates are in source pixels. Gameplay positions are derived only at bake time.
const HK = preload("hk_import.gd")
const TILE := 32
const SCALE := 2.5
const SIZES := [Vector2i(64,40),Vector2i(96,60),Vector2i(128,80),Vector2i(160,100)]
const Library = preload("building_library.gd")
const BUILDINGS := Library.BUILTINS
const TREES := ["A","B","C","D","E","F"]
const WEATHER := {"clear":"晴朗","rain":"降雨","fog":"雾","snow":"降雪"}
const TIME := {"day":"白天","dusk":"黄昏","night":"夜晚","dawn":"黎明"}
const RULES := preload("res://scripts/core/map_rules.gd")
const PATHS := ["road","curve","bridge","river"]
const ITEMS := ["building","tree","west","east","point","decor"]
const FOLDER := "user://map_editor"
var data := {}
var past := []
var future := []
var serial := 0
var clean := 0
var current := 0
var stored := ""

func reset(size:Vector2i, title:String, example:bool=false):
	var cells := []
	cells.resize(size.x*size.y)
	cells.fill(0)
	data = {"version":2,"title":title,"cols":size.x,"rows":size.y,"cells":cells,"water":cells.duplicate(),"items":[],"templates":{},"holidays":[],"holiday":"",
		"weather":"clear","time":"day","angle":-10,"next":1}
	var mid := extent()/2
	var hq_rows := [mid.y*0.5,mid.y*1.5] if title.strip_edges().begins_with("[M]") else [mid.y]
	for y in hq_rows:
		add("west",Vector2(264,y))
		add("east",Vector2(extent().x-264,y))
	add("point",mid)
	if example: demo()
	stored = ""
	past.clear()
	future.clear()
	current = 0
	serial = 0
	clean = 0

func extent() -> Vector2:
	return Vector2(data.cols,data.rows)*TILE

func demo():
	# 96 x 60. The approaches, central island, buildings and paths are all editable.
	for y in 60:
		for x in 96:
			var river := absf(x-47.5+cos(y*0.12)*2.8)
			var island := (Vector2(x-47.5,y-29.5)/Vector2(8,8)).length()
			var value := 0
			if river<11 and island>1:
				value = 2
			elif (x>9 and x<23 or x>72 and x<86) and (y>4 and y<12 or y>=48 and y<56):
				value = 1
			elif river<16 and river>=11 and y>20 and y<40:
				value = 1
			if value==2:data.water[y*96+x]=1
			else:data.cells[y*96+x]=value
	for y in [480,960,1440]:
		add("road",Vector2(0,y),Vector2(3072,y),80)
		if y==960:
			add("bridge",Vector2(1024,y),Vector2(1376,y),80)
			add("bridge",Vector2(1696,y),Vector2(2048,y),80)
		else:
			add("bridge",Vector2(1024,y),Vector2(2048,y),80)
	var forest := RandomNumberGenerator.new()
	forest.seed=2138
	for side in [0,1]:
		var dx: int = 1-2*side
		var home: int = 3072*side
		add("road",Vector2(home+dx*864,0),Vector2(home+dx*864,1920),64)
		var arc := add("curve",Vector2(home+dx*240,480),Vector2(home+dx*240,1440),64)
		arc.cx = home+dx*720
		arc.cy = 960
		for y in [480,1440]:
			add("point",Vector2(home+dx*864,y))
		for i in 8:
			var pos := Vector2(home+dx*(592+144*(i%2)),[642,806,1114,1278][i/2])
			add("building",pos,Vector2.ZERO,64,BUILDINGS.keys()[(i+side*3)%8])
		for i in 4:
			add("building",Vector2(home+dx*1008,[216,688,1232,1696][i]),Vector2.ZERO,64,BUILDINGS.keys()[10+i])
		for i in 26:
			var grove := Vector2(home+dx*forest.randi_range(340,680),forest.randi_range(174,336))
			if i>=13:grove.y=1920-grove.y
			add("tree",grove,Vector2.ZERO,64,TREES[i%6])

func bend(a:Vector2,b:Vector2) -> Vector2:
	var mid := a.lerp(b,0.5)
	var n := (b-a).orthogonal()*0.26
	var safe := Rect2(Vector2.ZERO,extent()).grow(-16)
	if not safe.has_point(mid+n): n=-n
	return (mid+n).clamp(safe.position,safe.end)

func add(kind:String, p:Vector2, end:=Vector2.ZERO, width:=64, asset:="") -> Dictionary:
	var o := {"kind":kind,"id":data.next,"x":p.x,"y":p.y}
	data.next += 1
	if kind in PATHS:
		var center := p.lerp(end,0.5)
		if kind in ["curve","river"]: center=bend(p,end)
		if kind=="river":o.banks=true
		o.merge({"ex":end.x,"ey":end.y,"cx":center.x,"cy":center.y,"width":width})
	elif kind=="decor":
		o.asset=asset
		if asset=="fir":o.season="christmas"
		if asset=="light":o.merge({"color":"ffca80","power":1.0,"radius":110,"mode":"night"})
	elif kind in ["tree","building"]:
		o.asset = asset
		if kind=="building": o.hp = template(asset).hp
	data.items.append(o)
	return o

static func start(o:Dictionary) -> Vector2:
	return Vector2(o.x,o.y)

static func end_of(o:Dictionary) -> Vector2:
	return Vector2(o.ex,o.ey)

static func control(o:Dictionary) -> Vector2:
	return Vector2(o.cx,o.cy)

static func line(o:Dictionary) -> PackedVector2Array:
	var a := start(o)
	var b := end_of(o)
	if not o.kind in ["curve","river"]: return PackedVector2Array([a,b])
	var c := control(o)
	var path := PackedVector2Array()
	for i in 41:
		var t := i/40.0
		path.append(a.lerp(c,t).lerp(c.lerp(b,t),t))
	return path

static func path_distance(o:Dictionary, pos:Vector2) -> float:
	var points := line(o)
	var d := INF
	for i in range(1,points.size()):
		d = minf(d, pos.distance_to(Geometry2D.get_closest_point_to_segment(pos,points[i-1],points[i])))
	return d

static func art(o:Dictionary, ruin:=false) -> String:
	match o.kind:
		"west","east":return RULES.FORTRESS
		"point":return RULES.CONTROL_POINT
		"tree":return ("maps/NEWCITY_01/" if o.has("hk_angle") else "maps/DENSE_FOREST/")+"Woods_1_"+o.asset+".png"
	return "maps/PVP_NY_1/"+o.asset+("-ruin.png" if ruin else ".png")

static func span(o:Dictionary) -> float:
	match o.kind:
		"west","east": return 540*RULES.FORTRESS_SCALE/SCALE
		"point": return 252/SCALE
		"tree": return 120.0 if o.has("hk_angle") else 46.0
		"decor": return 48.0 if o.asset=="fir" else 20.0
	return 128.0

func template(key:String) -> Dictionary:
	if key in data.templates:return data.templates[key]
	return Library.base(key)

func building_name(key:String) -> String:
	if key in data.templates:return data.templates[key].title
	return BUILDINGS[key]

func picture(o:Dictionary,dead:=false) -> String:
	if o.kind=="building" and o.asset in data.templates:
		return Library.resolve(data.templates[o.asset],data.time=="night",dead)
	return art(o,dead)

func dimensions(o:Dictionary) -> Vector2:
	if o.kind=="decor" and o.asset in HK.Art.Signs.RECTS:return HK.Art.Signs.size(o.asset)/SCALE
	if o.kind=="building" and o.asset in data.templates:
		var t:Dictionary=data.templates[o.asset]
		return Vector2(t.w,t.h)
	return Vector2.ONE*span(o)

func footprint(o:Dictionary) -> Rect2:
	return Rect2(start(o)-dimensions(o)/2,dimensions(o))

func hitbox(o:Dictionary) -> Rect2:
	var r:=footprint(o)
	if o.kind!="building" or not o.asset in data.templates:return r.grow(-4)
	var hit:Array=data.templates[o.asset].hit
	return Rect2(r.position+Vector2(hit[0],hit[1]),Vector2(hit[2],hit[3]))

func shadow_length(o:Dictionary) -> float:
	if o.kind=="building" and o.asset in data.templates:return data.templates[o.asset].shadow
	return 48

# Built-in art is immutable. Replacement only changes this draft and its history.
func put_template(t:Dictionary,key:String,target:Dictionary,all_matches:bool) -> String:
	if not Library.valid(t) or not Library.available(t,{}):return ""
	var old:=data.duplicate(true)
	var chosen:=key
	if not all_matches or not key in data.templates:
		chosen="custom_"+str(data.next)
		while chosen in data.templates:
			data.next+=1
			chosen="custom_"+str(data.next)
		data.next+=1
	var old_hp:int=template(key).hp if not key.is_empty() else 0
	data.templates[chosen]=t.duplicate(true)
	for o in data.items:
		if o.kind!="building":continue
		if (all_matches and o.asset==key) or (not all_matches and o.id==target.get("id",-1)):
			o.asset=chosen
			if o.hp==old_hp:o.hp=t.hp
	checkpoint(old)
	return chosen

func cell_index(x:int,y:int) -> int:
	return clampi(y,0,data.rows-1)*int(data.cols)+clampi(x,0,data.cols-1)

func cell_at(x:int,y:int) -> int:
	var i:=cell_index(x,y)
	return 2 if data.water[i] else int(data.cells[i]==1)

func corners(layer:Array,x:int,y:int) -> int:
	return int(layer[cell_index(x,y)]) | int(layer[cell_index(x+1,y)])<<1 | int(layer[cell_index(x+1,y+1)])<<2 | int(layer[cell_index(x,y+1)])<<3

func checkpoint(before:Dictionary):
	if data==before: return
	past.append([before,current])
	if past.size()>40: past.pop_front()
	future.clear()
	serial+=1
	current=serial

func history(redo:bool):
	var source := future if redo else past
	if source.is_empty():return
	var dest := past if redo else future
	dest.append([data,current])
	var entry = source.pop_back()
	data=entry[0]
	if not stored.is_empty(): data.title=stored
	current=entry[1]

func dirty() -> bool:
	return current!=clean

static func valid(v) -> bool:
	if not v is Dictionary or (v.get("version")!=1 and v.get("version")!=2): return false
	for k in ["cols","rows","next","angle"]:
		if typeof(v.get(k)) not in [TYPE_FLOAT,TYPE_INT]: return false
	if (not Vector2i(v.cols,v.rows) in SIZES and not v.has("hktiles")) or v.cols!=int(v.cols) or v.rows!=int(v.rows):return false
	if not v.get("title") is String or not v.get("weather") in WEATHER or not v.get("time") in TIME:return false
	if not v.get("cells") is Array or v.cells.size()!=v.cols*v.rows or not v.get("items") is Array:return false
	for n in v.cells:
		if typeof(n) not in [TYPE_INT,TYPE_FLOAT] or n!=int(n) or n<0 or n>(2 if v.version==1 or v.has("hktiles") else 1):return false
	if v.version==2:
		if not v.get("water") is Array or v.water.size()!=v.cells.size():return false
		for n in v.water:
			if typeof(n) not in [TYPE_INT,TYPE_FLOAT] or (n!=0 and n!=1):return false
	var templates=v.get("templates",{})
	if not templates is Dictionary:return false
	var checked:={}
	for key in templates:
		if not key is String or not key.begins_with("custom_") or not Library.valid(templates[key]):return false
		if not Library.available(templates[key],checked):return false
	var ids := {}
	for o in v.items:
		if not o is Dictionary or (o.get("kind") not in ITEMS and o.get("kind") not in PATHS):return false
		var fields := ["x","y","id"]
		if o.kind in PATHS: fields.append_array(["ex","ey","cx","cy","width"])
		if o.kind=="building": fields.append("hp")
		for k in fields:
			if typeof(o.get(k)) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(o[k]):return false
		if ids.has(o.id) or o.id>=v.next:return false
		ids[o.id]=true
		if o.kind in PATHS and (o.width<32 or o.width>(640 if o.kind=="river" else 192)):return false
		if o.kind=="river" and not o.get("banks") is bool:return false
		if o.kind=="building" and (o.hp<1 or o.hp>200000):return false
		if o.kind=="building" and o.get("asset") not in BUILDINGS and o.get("asset") not in templates: return false
		if o.kind=="tree" and o.get("asset") not in TREES:return false
	return HK.valid(v)

func save_as(title:String) -> String:
	title=title.strip_edges()
	if title.is_empty() or not title.is_valid_filename() or title.length()>40 or title.begins_with("."):
		return "请用 1 到 40 个有效文件名字符"
	var dir := ProjectSettings.globalize_path(FOLDER)
	if DirAccess.make_dir_recursive_absolute(dir)!=OK:return "无法创建草稿目录"
	var path := dir.path_join(title+".json")
	var file := FileAccess.open(path+".tmp",FileAccess.WRITE)
	if not file:return "无法写入草稿"
	var record := data.duplicate()
	record.title=title
	file.store_string(JSON.stringify(record))
	file.flush()
	var error := file.get_error()
	file.close()
	if error!=OK or DirAccess.rename_absolute(path+".tmp",path)!=OK:return "保存失败，请检查磁盘空间和目录权限"
	data.title=title
	stored=title
	clean=current
	return ""

func open_draft(title:String) -> bool:
	if not title.is_valid_filename():return false
	var v = JSON.parse_string(FileAccess.get_file_as_string(FOLDER.path_join(title+".json")))
	if not valid(v):return false
	for k in ["cols","rows","next"]: v[k]=int(v[k])
	if v.version==1:
		# Old water cells replaced terrain. Their original underlay was paving.
		v.water=v.cells.map(func(n):return int(n==2))
		v.cells=v.cells.map(func(n):return int(n==1))
		v.version=2
	for i in v.cells.size():
		v.cells[i]=int(v.cells[i])
		v.water[i]=int(v.water[i])
	for o in v.items:o.id=int(o.id)
	if not v.has("templates"):v.templates={}
	if not v.has("holiday"):v.holiday=""
	if not v.has("holidays"):v.holidays=[]
	data=v
	stored=title
	past.clear()
	future.clear()
	current=0
	clean=0
	serial=0
	return true

