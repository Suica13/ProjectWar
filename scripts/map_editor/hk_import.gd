extends RefCounted
## Conversion boundary between legacy world coordinates and the map editor.
const Art = preload("res://scripts/maps/street_props.gd")
const ROAD := [0,1,5,6,25,40,60,80]
const TILES := {"沥青":60,"人行道":141,"广场":144,"中央绿带":65,"横线":40,"竖线":25,"横斑马线":6,"竖斑马线":5}
const HOUSES := ["商厦","唐楼","写字楼","百货大楼","酒店","街市","商住楼"]
const SCALE := 2.5

static func read(doc,id:String) -> bool:
	if id not in ["NEWCITY_01","HK_XMAS","HK_NEWYEAR"]:return false
	var path:="res://data/maps/"+id+".json"
	if not FileAccess.file_exists(path):return false
	var src=JSON.parse_string(FileAccess.get_file_as_string(path))
	if not src is Dictionary or src.get("cityStyle")!="hongkong":return false
	doc.reset(Vector2i(120,75),src.name)
	var d:Dictionary=doc.data
	d.items.clear()
	d.next=1
	d.cells.fill(2)
	d.hktiles=[]
	for i in 36000:
		d.hktiles.append(maxi(src.layers[0].tiles[i] if not src.layers[1].tiles[i] else src.layers[1].tiles[i],1)-1)
	d.weather="snow" if id=="HK_XMAS" else "clear"
	d.time="night" if src.timeOfDay=="night" else "day"
	d.holidays=src.holidays
	d.holiday=src.holiday
	var boxes:={}
	for box in src.obstacles:boxes[box.id]=box
	for b in src.bases:
		var o:Dictionary=doc.add("west" if b.owner==0 else "east",Vector2(b.x,b.y)/SCALE)
		o.marker=b.id
		o.number=int(b.number)
	for b in src.points:
		var o:Dictionary=doc.add("point",Vector2(b.x,b.y)/SCALE)
		o.marker=b.id
		o.number=int(b.number)
	for b in src.sprites:
		var pos:=Vector2(b.x,b.y)/SCALE
		if b.has("canopy"):
			var tree:Dictionary=doc.add("tree",pos,Vector2.ZERO,64,b.file.get_basename().right(1))
			tree.hk_angle=b.angle
			continue
		if not b.has("buildingId"):continue
		var box:Dictionary=boxes[b.buildingId]
		var family:=int(b.file.get_basename().right(1))
		var key:="custom_hk"+str(family)
		if not key in d.templates:
			d.templates[key]={"title":"港岛 · "+HOUSES[family-1],"w":b.width/SCALE,"h":b.height/SCALE,
				"hit":[(b.width-box.width)*0.5/SCALE,(b.height-box.height)*0.5/SCALE,box.width/SCALE,box.height/SCALE],
				"day":b.file,"ruin":b.destroyedFile,"night":"","night_ruin":"","hp":box.hp,"shadow":b.shadowLength,
				"holidays":b.get("holidays",[]),"lighting":b.lighting,"windows":b.windows}
		var o:Dictionary=doc.add("building",pos,Vector2.ZERO,64,key)
		o.marker=b.buildingId
	for p in src.decorations:
		var o:Dictionary=doc.add("decor",Vector2(p.x,p.y)/SCALE,Vector2.ZERO,64,p.kind)
		if p.has("season"):o.season=p.season
	return true

static func decoration(o:Dictionary) -> Dictionary:
	var item:={"kind":o.asset,"x":o.x*SCALE,"y":o.y*SCALE}
	for k in ["color","power","radius","mode","season","festive"]:
		if k in o:item[k]=o[k]
	return item

static func preview_data(doc) -> Dictionary:
	var d:Dictionary=doc.data
	var map:={"cityStyle":"hongkong" if d.has("hktiles") else "","decorations":[],"sprites":[],"holidays":d.get("holidays",[]),"holiday":d.get("holiday","")}
	for o in d.items:
		if o.kind=="decor":map.decorations.append(decoration(o))
		elif o.kind=="building" and o.asset in d.templates:
			var t:Dictionary=d.templates[o.asset]
			map.sprites.append({"x":o.x*SCALE,"y":o.y*SCALE,"width":t.w*SCALE,"height":t.h*SCALE,
				"file":doc.picture(o),"buildingId":str(o.id),"holidays":t.get("holidays",[]),"windows":t.get("windows",false),"lighting":t.get("lighting",[])})
	return map

static func valid(d:Dictionary) -> bool:
	if not Art.supported(d) or d.get("holiday","") not in Art.PERIODS:return false
	if d.has("hktiles"):
		if d.cols!=120 or d.rows!=75 or not d.hktiles is Array or d.hktiles.size()!=36000:return false
		for n in d.hktiles:
			if typeof(n) not in [TYPE_INT,TYPE_FLOAT] or n!=int(n) or n<0 or n>=400:return false
	var ids:={}
	for o in d.items:
		if o.has("marker"):
			if not o.marker is String or ids.has(o.marker) or not o.marker.begins_with({"building":"newcity-building-","point":"point-","west":"base-","east":"base-"}.get(o.kind,"!")):return false
			ids[o.marker]=true
			if o.kind!="building" and typeof(o.get("number")) not in [TYPE_INT,TYPE_FLOAT]:return false
		if o.has("hk_angle") and typeof(o.hk_angle) not in [TYPE_INT,TYPE_FLOAT]:return false
		if o.kind!="decor":continue
		if o.get("asset") not in Art.TYPES or o.get("season","") not in Art.PERIODS:return false
		if not o.get("festive",true) is bool:return false
		if not Art.supported({"lighting":[{"mode":o.get("mode","night"),"color":o.get("color","ffdc99"),"radius":o.get("radius",150),"power":o.get("power",1),"u":0,"v":0}]}):return false
		if o.asset=="light" and not (o.has("color") and o.has("radius") and o.has("power")):return false
	return true

# The original eastern HQ's artwork overlaps two apartment corners. Their solid
# rectangles remain independent. Only grandfather the original placements.
static func legacy_pair(a:Dictionary,b:Dictionary) -> bool:
	if a.get("marker")!="base-Y":return false
	if a.x!=3512 or a.y!=1240:return false
	return (b.get("marker")=="newcity-building-323" and b.x==3648 and b.y==1104) or (b.get("marker")=="newcity-building-354" and b.x==3392 and b.y==1088)

