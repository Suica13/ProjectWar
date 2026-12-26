extends Node2D
## Static paint is rendered into the editor's offscreen map only on changes.
const Doc = preload("document.gd")
const NY := "res://maps/PVP_NY_1/"
const GRASS := [17,20,21,18,23,51,48,26,22,19,50,27,49,25,24,16]
var doc:Doc
var hk_atlas:Texture2D
var city:Texture2D
var canal:Texture2D
var shores := {}
var pool:Image
var waves:Texture2D
var layers:={"water":true,"shore":true,"roads":true,"bridges":true}
var baking:=false

func enabled(layer:String) -> bool:
	return baking or layers[layer]

func path_visible(kind:String) -> bool:
	if kind=="river":return enabled("water")
	return enabled("bridges" if kind=="bridge" else "roads")

func _ready():
	texture_filter = TEXTURE_FILTER_NEAREST
	var src := Image.load_from_file(NY+"city.png")
	city = ImageTexture.create_from_image(src)
	pool = Image.load_from_file(NY+"canal.png")
	canal = ImageTexture.create_from_image(pool)
	waves = ImageTexture.create_from_image(pool.get_region(Rect2i(0,384,128,128)))
	texture_repeat = TEXTURE_REPEAT_ENABLED

func _shore(bits:int, tx:int, ty:int,pass_id:int) -> Texture2D:
	var key := pass_id*256+bits*16+ty*4+tx
	if shores.has(key): return shores[key]
	var tile := Image.create(32,32,false,Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var u := (x+0.5)/32
			var v := (y+0.5)/32
			var d := lerpf(lerpf(float(bits&1),float((bits>>1)&1),u),
				lerpf(float((bits>>3)&1),float((bits>>2)&1),u),v)
			var color:Color
			if pass_id==0:
				if d<0.31 or d>=0.60:continue
				color=pool.get_pixel((tx*32+x+ty*32+y)%128,clampi(64+roundi((d-0.5)*43),53,74))
			else:
				if d<(0.60 if pass_id==1 else 0.5):continue
				color=pool.get_pixel(tx*32+x,384+ty*32+y)
			tile.set_pixel(x,y,color)
	var tex := ImageTexture.create_from_image(tile)
	shores[key]=tex
	return tex

func _draw():
	if not doc:return
	var d := doc.data
	var wet := []
	var hk:=d.has("hktiles")
	if hk:
		if not hk_atlas:hk_atlas=load("res://assets/maps/HK_CITY/HK_CITY_legacy.png")
		for i in d.hktiles.size():
			var k:int=d.hktiles[i]
			if not enabled("roads") and k in Doc.HK.ROAD:k=141
			draw_texture_rect_region(hk_atlas,Rect2(i%240*16,i/240*16,16,16),Rect2(k%20*10,k/20*10,10,10))
	# Brush cells represent tile centers. Resolve adjacent center samples into corners.
	for y in range(-1,d.rows):
		for x in range(-1,d.cols):
			var w:=doc.corners(d.water,x,y)
			if hk:
				if w:wet.append(Vector3i(x,y,w))
				if x>=0 and y>=0 and d.cells[y*d.cols+x]!=2:
					var id_override:=16 if d.cells[y*d.cols+x] else 0
					draw_texture_rect_region(city,Rect2(x*32,y*32,32,32),Rect2(0,id_override/8*32,32,32))
				continue
			var g:=doc.corners(d.cells,x,y)
			var id: int = GRASS[g]
			var pick := absi(hash(Vector2i(x,y)))%10
			if g==15 and pick>=6: id=52+pick-6
			if g==0:id=[1,2,6,0,0,0,0,0,0,0][pick]
			var rect := Rect2(x*32+16,y*32+16,32,32)
			draw_texture_rect_region(city,rect,Rect2(id%8*32,id/8*32,32,32))
			if w: wet.append(Vector3i(x,y,w))
	var streets := []
	var spans := []
	var rivers := []
	for o in d.items:
		if o.kind in Doc.PATHS:
			var entry := {"line":Doc.line(o),"width":o.width}
			if o.kind=="bridge": spans.append(entry)
			elif o.kind=="river":
				rivers.append(entry)
				if o.banks and enabled("water"):
					for side in [-1,1]:
						streets.append({"line":parallel_line(entry.line,side*(o.width*0.5+78),true),"width":64})
			else: streets.append(entry)
	# Roads underneath the independent water pass are clipped by the water itself.
	if enabled("roads"):draw_roads(streets)
	if enabled("water"):
		var banks:=enabled("shore")
		if banks:
			draw_banks(rivers)
			for part in wet:
				if part.z!=15:draw_water_cell(part,0)
		# Draw both interiors last. A river merging into a painted lake has no internal wall.
		draw_rivers(rivers)
		for part in wet:draw_water_cell(part,1 if banks else 2)
	if enabled("bridges"):
		if enabled("water"):
			for span in spans:bridge_shadow(span,rivers)
		draw_roads(spans,true)
		for span in spans:bridge_rails(span,rivers)

func draw_water_cell(part:Vector3i,pass_id:int):
	var ix:=posmod(part.x,4)
	var iy:=posmod(part.y,4)
	var p:=Vector2(part.x*32+16,part.y*32+16)
	if part.z==15:
		draw_texture_rect_region(canal,Rect2(p,Vector2(32,32)),Rect2(ix*32,384+iy*32,32,32))
	else:
		draw_texture(_shore(part.z,ix,iy,pass_id),p)

func bridge_shadow(span:Dictionary,rivers:Array):
	var a:Vector2=span.line[0]
	var b:Vector2=span.line[1]
	var axis:=a.direction_to(b)
	var shift:=Doc.RULES.shadow_direction({"lightAngle":doc.data.angle})*16.0
	var length:=a.distance_to(b)
	var start_at:=-1
	for i in range(0,ceili(length)+8,8):
		var wet:=i<length and above_water(a+axis*i+shift,rivers)
		if wet and start_at<0:start_at=i
		elif not wet and start_at>=0:
			var lo:=maxf(16,start_at)
			var hi:=minf(length-16,i)
			if hi>lo:draw_line(a+axis*lo+shift,a+axis*hi+shift,Color(0.02,0.04,0.08,0.33),span.width+12)
			start_at=-1


func above_water(p:Vector2,rivers:Array) -> bool:
	if doc.cell_at(floori(p.x/32),floori(p.y/32))==2:return true
	for river in rivers:
		var pts:PackedVector2Array=river.line
		for i in range(1,pts.size()):
			if Geometry2D.get_closest_point_to_segment(p,pts[i-1],pts[i]).distance_to(p)<river.width/2.0-10:
				return true
	return false

# Keep the PVP_NY_1 rail pixels at native scale. Only the last repeat is clipped.
# The silhouette is projected upward on screen regardless of drag direction.
func bridge_rails(span:Dictionary,rivers:Array):
	var a:Vector2=span.line[0]
	var b:Vector2=span.line[1]
	if a.x>b.x or (a.x==b.x and a.y>b.y):
		var swap:=a
		a=b
		b=swap
	var length:=a.distance_to(b)
	if length<1:return
	var axis:=a.direction_to(b)
	var across:=-axis.orthogonal()
	var half:float=span.width*0.5
	var rise:=Vector2(0,9.0)
	var count:=maxi(1,roundi(length/128))
	draw_set_transform(a,axis.angle())
	for i in range(0,ceili(length),128):
		var w:=minf(128,length-i)
		# The original 64 px deck has its center at y=320, at any road width.
		draw_texture_rect_region(canal,Rect2(i,-half-8,w,14),Rect2(0,280,w,14))
		draw_texture_rect_region(canal,Rect2(i,half-9,w,17),Rect2(0,343,w,17))
	draw_set_transform(Vector2.ZERO)
	# At steep angles, project the handrails above the kerb instead of rotating
	# the full elevation onto its side. Stop the supports at dry approaches.
	for side in [-1,1]:
		var l:Vector2=a+across*half*side
		var r:Vector2=b+across*half*side
		if axis.x<0.7:
			for i in range(0,int(length),20):
				var foot:=l+axis*i
				draw_line(foot,foot-rise,Color("1f262d"),4)
				draw_line(foot,foot-rise,Color("8b8983"),2)
			draw_line(l-rise,r-rise,Color("25292d"),3)
			draw_line(l-rise-Vector2.DOWN,r-rise-Vector2.DOWN,Color("a7a69e"),1)
		for p in [l,r]:
			draw_line(p+Vector2.DOWN*4,p-rise,Color("242a30"),11)
			draw_line(p+Vector2.DOWN*3,p-rise,Color("69665e"),9)
			draw_line(p-rise-axis*5,p-rise+axis*5,Color("a49f8d"),6)
			draw_line(p-rise-axis*5-Vector2.DOWN*2,p-rise+axis*5-Vector2.DOWN*2,Color("d6cdb3"),1)
	if axis.x<0.45 or not enabled("water"):return
	for i in range(1,count):
		var p:=a.lerp(b,float(i)/count)+across*(half+8)
		if above_water(p+rise,rivers) and above_water(p+rise+axis*12,rivers) and above_water(p+rise-axis*12,rivers):
			draw_texture_rect_region(canal,Rect2(p-Vector2(8,2),Vector2(16,14)),Rect2(0,358,12,13))

func draw_roads(paths:Array, bridge:=false):
	# Lay the kerbs of all streets first, then the asphalt, keeping junctions open.
	for band in [[12,Color("383a3d")],[9,Color("a6a298")],[5,Color("65615d")],[0,Color("515155")]]:
		for path in paths:
			var width:float = path.width+band[0]
			var points:PackedVector2Array=path.line
			draw_polyline(points,band[1],width)
			if bridge:continue
			draw_circle(points[0],width/2,band[1])
			draw_circle(points[-1],width/2,band[1])
	for path in paths:
		var points:PackedVector2Array=path.line
		var along := 0.0
		for i in range(1,points.size()):
			var a := points[i-1]
			var b := points[i]
			var length := a.distance_to(b)
			var u := fposmod(-along,32.0)
			if u>16:u-=32
			while u<length:
				var lo := maxf(u,0)
				var hi := minf(u+16,length)
				if hi>lo:
					draw_line(a+a.direction_to(b)*lo,a+a.direction_to(b)*hi,Color("bab7a9"),2)
				u+=32
			along+=length

func parallel_line(points:PackedVector2Array, border:float, extend_road:=false) -> PackedVector2Array:
	var edge:=PackedVector2Array()
	for i in points.size():
		var tangent:=points[mini(points.size()-1,i+1)]-points[maxi(i-1,0)]
		edge.append(points[i]+tangent.normalized().orthogonal()*border)
	# The inside of an offset bend can stop short even though the river reaches
	# the map edge. Continue its tangent to the same boundary, not past inland ends.
	var boundary := Rect2(Vector2.ZERO,doc.extent()).grow(-16.1)
	if extend_road and not boundary.has_point(points[0]):
		edge[0] += edge[1].direction_to(edge[0])*(absf(border)+64)
	if extend_road and not boundary.has_point(points[-1]):
		edge[-1] += edge[-2].direction_to(edge[-1])*(absf(border)+64)
	return edge

func draw_banks(rivers:Array):
	for band in [[30,Color("484649")],[27,Color("908b83")],[16,Color("424044")],[12,Color("66645d")],[5,Color("1d2f35")]]:
		for r in rivers:
			var radius:float=(r.width+band[0])/2
			draw_polyline(r.line,band[1],radius*2)
			draw_circle(r.line[0],radius,band[1])
			draw_circle(r.line[-1],radius,band[1])

func draw_rivers(rivers:Array):
	# Anchor UVs in map space so adjoining bends share the same ripples.
	for r in rivers:
		var points:PackedVector2Array=r.line
		var radius:float=r.width/2.0
		var left:=parallel_line(points,radius)
		var right:=parallel_line(points,-radius)
		for i in range(1,points.size()):
			water_face(PackedVector2Array([left[i-1],left[i],right[i]]))
			water_face(PackedVector2Array([right[i],right[i-1],left[i-1]]))
		for p in [points[0],points[-1]]:
			var ring:=PackedVector2Array()
			for k in 48:ring.append(p+Vector2.from_angle(TAU*k/48)*radius)
			water_face(ring)

func water_face(points:PackedVector2Array):
	if points.size()==3 and absf((points[1]-points[0]).cross(points[2]-points[0]))<0.001:return
	var uv:=PackedVector2Array()
	for p in points:uv.append(p/128)
	draw_colored_polygon(points,Color.WHITE,uv,waves)

