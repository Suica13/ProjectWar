extends RefCounted
const Doc = preload("document.gd")
const PAGE := 1024
# Each quarter-tile samples the same shoreline field as terrain.gd.
const STEP := 8
var textures := []
var resolved := {}

func trial_art(ref:String) -> String:
	if not Doc.Library.imported(ref):return ref
	if not resolved.has(ref):
		var file:="_editor_session/%d_"%get_instance_id()+ref.get_file()
		var texture:=Doc.Library.texture(ref)
		texture.take_over_path("res://assets/"+file)
		textures.append(texture)
		resolved[ref]=file
	return resolved[ref]

static func water(doc:Doc) -> String:
	var w := int(doc.data.cols)*4
	var h := int(doc.data.rows)*4
	var bits := PackedByteArray()
	bits.resize(w*h)
	bits.fill(48)
	for y in range(-1,doc.data.rows):
		for x in range(-1,doc.data.cols):
			var mask:=doc.corners(doc.data.water,x,y)
			var a:=mask&1
			var b:=(mask>>1)&1
			var c:=(mask>>2)&1
			var d:=(mask>>3)&1
			if a+b+c+d==0:continue
			for j in 4:
				var row := y*4+2+j
				if row<0 or row>=h:continue
				for i in 4:
					var col := x*4+2+i
					if col<0 or col>=w:continue
					var u := (i+0.5)/4
					if lerpf(lerpf(a,b,u),lerpf(d,c,u),(j+0.5)/4)>=0.5:
						bits[row*w+col]=49
	# Roads stop at water. Only explicit decks override the completed water mask.
	for kind in ["river","bridge"]:
		for o in doc.data.items:
			if o.kind!=kind:continue
			var points := Doc.line(o)
			for k in range(1,points.size()):
				var a := points[k-1]
				var b := points[k]
				var rect := Rect2(a,b-a).abs().grow(o.width/2.0)
				for j in range(maxi(0,int(rect.position.y/STEP)),mini(h,int(rect.end.y/STEP)+1)):
					for i in range(maxi(0,int(rect.position.x/STEP)),mini(w,int(rect.end.x/STEP)+1)):
						var p := (Vector2(i,j)+Vector2.ONE*0.5)*STEP
						if Geometry2D.get_closest_point_to_segment(p,a,b).distance_to(p)<=o.width/2.0:
							bits[j*w+i]=49 if kind=="river" else 48
	return bits.get_string_from_ascii()

static func validate(doc:Doc) -> String:
	var checked:={}
	for t in doc.data.templates.values():
		if not Doc.Library.available(t,checked):return "建筑贴图丢失，请检查 "+t.title
	var teams := [0,0]
	var points := 0
	var taken := []
	for o in doc.data.items:
		if o.kind in Doc.PATHS:
			if Doc.start(o).distance_to(Doc.end_of(o))<16:return "有路段过短，请拉开两端或删除"
			continue
		if o.kind in ["tree","decor"]:continue
		var p := Doc.start(o)
		if o.kind=="point":points+=1
		if o.kind in ["west","east"]:
			teams[int(o.kind=="east")]+=1
			if doc.cell_at(int(p.x/32),int(p.y/32))==2:return "请把基地放在陆地"
			for path in doc.data.items:
				if path.kind=="river" and Doc.path_distance(path,p)<path.width/2.0:return "请把基地移出河道"
		var rect := doc.hitbox(o) if o.kind=="building" else doc.footprint(o)
		if not Rect2(Vector2.ZERO,doc.extent()).encloses(rect):return "物件超出地图边界，检查 %d, %d"%[p.x/32,p.y/32]
		for prior in taken:
			if prior[0].intersects(rect) and not Doc.HK.legacy_pair(prior[1],o) and not Doc.HK.legacy_pair(o,prior[1]):return "建筑或据点重叠，检查 %d, %d"%[p.x/32,p.y/32]
		taken.append([rect,o])
	if str(doc.data.title).strip_edges().begins_with("[M]") and teams!=[2,2]:return "[M] 地图双方各需要 2 座基地"
	if teams.min()<1 or teams.max()>3:return "双方各需要 1 至 3 座基地"
	if points==0:return "至少放置一个据点"
	return ""

func build(doc:Doc, surface:Image) -> Dictionary:
	textures.clear()
	resolved.clear()
	var d := doc.data
	var extent := doc.extent()*Doc.SCALE
	var map := {"name":d.title,"id":"EDITOR_LOCAL","environment":"ground","width":int(extent.x),"height":int(extent.y),
		"columns":int(d.cols)*4,"rows":int(d.rows)*4,"tileWidth":20,"tileHeight":20,"waterTileMask":water(doc),
		"terrainChunks":[],"obstacles":[],"sprites":[],"points":[],"bases":[],"spawns":[],"headquartersReady":true,
		"weather":d.weather,"weatherIntensity":0.85,"timeMode":"fixed","timeOfDay":d.time,"lightAngle":d.angle}
	map.holidays=d.get("holidays",[])
	map.holiday=Doc.HK.Art.holiday(d)
	if d.has("hktiles"):map.cityStyle="hongkong"
	var counts := [0,0]
	var existing:={}
	for a in d.items:
		if a.has("marker"):existing[a.marker]=true
	for o in d.items:
		if o.kind in Doc.PATHS:continue
		var pos := Doc.start(o)*Doc.SCALE
		var obj := {"x":pos.x,"y":pos.y}
		match o.kind:
			"decor":
				if not map.has("decorations"):map.decorations=[]
				map.decorations.append(Doc.HK.decoration(o))
			"west","east":
				var team := int(o.kind=="east")
				var label := ("XYZ" if team else "ABC")[counts[team]]
				if o.has("marker"):label=o.marker.trim_prefix("base-")
				else:
					for letter in ("XYZ" if team else "ABC"):
						if not existing.has("base-"+letter):
							label=letter
							existing["base-"+letter]=true
							break
				counts[team]+=1
				obj.merge({"owner":team,"id":"base-"+label,"number":o.get("number",counts[team]),"name":str(o.number) if o.has("number") else label,"angle":PI if team and d.has("hktiles") else 0})
				map.bases.append(obj)
				if counts[team]==1:map.spawns.append(obj)
			"point":
				var n:int=map.points.size()+1
				obj.merge({"number":n,"name":str(n),"id":"point-"+str(n),"radius":180})
				if o.has("marker"):obj.merge({"id":o.marker,"name":str(int(o.number)),"number":o.number},true)
				elif d.has("hktiles"):obj.id="draft-point-"+str(o.id)
				map.points.append(obj)
			"building","tree":
				var size := doc.dimensions(o)*Doc.SCALE
				obj.merge({"width":size.x,"height":size.y,"file":trial_art(doc.picture(o))})
				if o.kind=="building":
					var key:String=o.get("marker","draft-"+str(int(o.id)))
					if o.asset in d.templates:
						var template:Dictionary=d.templates[o.asset]
						for k in ["lighting","windows","holidays"]:
							if k in template:obj[k]=template[k]
					obj.merge({"buildingId":key,"destroyedFile":trial_art(doc.picture(o,true)),"shadowLength":doc.shadow_length(o)})
					var box:=doc.hitbox(o)
					var at:=box.get_center()*Doc.SCALE
					map.obstacles.append({"id":key,"x":at.x,"y":at.y,"width":box.size.x*Doc.SCALE,"height":box.size.y*Doc.SCALE,"hp":o.hp})
				else:
					obj.canopy=true
					obj.angle=o.get("hk_angle",0)
				map.sprites.append(obj)
	map.spawns.sort_custom(func(a,b):return a.owner<b.owner)
	if not d.has("hktiles"):map.bases.sort_custom(func(a,b):return a.owner<b.owner or (a.owner==b.owner and a.number<b.number))
	# The battle loader and minimap load the same cached resources. No project import,
	# disk writes or reuse of a live map ID is necessary.
	for y in range(0,surface.get_height(),PAGE):
		for x in range(0,surface.get_width(),PAGE):
			var w := mini(PAGE,surface.get_width()-x)
			var h := mini(PAGE,surface.get_height()-y)
			var img := Image.create(w+4,h+4,false,surface.get_format())
			img.blit_rect(surface,Rect2i(x-2,y-2,w+4,h+4),Vector2i.ZERO)
			var file := "_editor_session/%d_%d_%d.png"%[get_instance_id(),x,y]
			var tex := ImageTexture.create_from_image(img)
			tex.take_over_path("res://assets/"+file)
			textures.append(tex)
			map.terrainChunks.append({"file":file,"x":x*Doc.SCALE,"y":y*Doc.SCALE,"width":w*Doc.SCALE,"height":h*Doc.SCALE,"padding":2})
	return map

