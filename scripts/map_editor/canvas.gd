extends Control
const Doc = preload("document.gd")
const Terrain = preload("terrain.gd")
const TEAL := Color("69e4dc")
const GOLD := Color("ffd27a")
const PAINT := ["paving","grass","water"]
const MARK := {"west":Color("65d9ff"),"east":Color("ff8984"),"point":Color("ffda8c")}
signal changed
signal cursor_info(text:String)
var doc:Doc
var surface:SubViewport
var ground:Terrain
var street
var show_decor:=true
var tile_id:=60
var prop:="street"
var zoom := 1.0
var offset := Vector2.ZERO
var tool := "select"
var asset := "office_pair"
var radius := 2
var width := 64
var river_width := 256
var banks := true
var bucket := false
var erase_water := false
var snap := true
var grid := false
var collision := false
var ruins := false
var selected := {}
var textures := {}
var cursor := Vector2.ZERO
var drag := ""
var before := {}
var anchor := Vector2.ZERO
var previous := Vector2.ZERO
var last_tree := Vector2.ZERO
var original := {}
var fitted := true
var inside := false

func setup(document:Doc):
	doc=document
	clip_contents=true
	texture_filter=TEXTURE_FILTER_NEAREST
	mouse_default_cursor_shape=Control.CURSOR_CROSS
	surface=SubViewport.new()
	surface.disable_3d=true
	surface.gui_disable_input=true
	surface.render_target_update_mode=SubViewport.UPDATE_DISABLED
	add_child(surface)
	street=Doc.HK.Art.new()
	add_child(street)
	ground=Terrain.new()
	ground.doc=doc
	surface.add_child(ground)
	mouse_entered.connect(func():inside=true;queue_redraw())
	mouse_exited.connect(func():inside=false;queue_redraw())
	resized.connect(func():
		if fitted:fit())
	refresh(true)
	fit.call_deferred()

func update_street():
	if not is_instance_valid(street):return
	street.configure(Doc.HK.preview_data(doc),ruins)
	street.set_darkness({"night":1.0,"day":0.0,"dusk":0.42,"dawn":0.38}[doc.data.time])
	street.tick(0)

func paint_tile(p:Vector2):
	if not Rect2(Vector2.ZERO,doc.extent()).has_point(p):return
	var i:=int(p.y/16)*240+int(p.x/16)
	doc.data.hktiles[i]=tile_id
	doc.data.cells[doc.cell_index(int(p.x/32),int(p.y/32))]=2
	refresh(true)

func hidden(o:Dictionary) -> bool:
	if o.kind!="decor":return false
	return not show_decor or (o.get("season","")!="" and o.season!=Doc.HK.Art.holiday(doc.data))

func refresh(terrain:=false, baking:=false):
	if not baking and drag not in ["paint","tiles","trees","path","start","end","control"]:update_street()
	if terrain:
		surface.size=Vector2i(doc.extent())
		ground.baking=baking
		ground.queue_redraw()
		surface.render_target_update_mode=SubViewport.UPDATE_ONCE
	queue_redraw()

func fit():
	fitted=true
	zoom=minf((size.x-32)/doc.extent().x,(size.y-32)/doc.extent().y)
	zoom=maxf(zoom,0.02)
	offset=((size-doc.extent()*zoom)*0.5).round()
	update_cursor()

func update_cursor():
	var c := Vector2i(cursor/32)
	cursor_info.emit("%d%%    /    %d, %d 格"%[roundi(zoom*100),c.x,c.y])
	queue_redraw()

func zoom_at(p:Vector2, scale_by:float):
	var next := clampf(zoom*scale_by,0.05,3.0)
	offset=p-(p-offset)*(next/zoom)
	zoom=next
	fitted=false
	update_cursor()

func tex(path:String) -> Texture2D:
	if not textures.has(path): textures[path]=Doc.Library.texture(path)
	return textures[path]

func align(p:Vector2) -> Vector2:
	return (p.snapped(Vector2.ONE*16) if snap else p.round()).clamp(Vector2.ZERO,doc.extent())

func pick(p:Vector2) -> Dictionary:
	var order: Array = doc.data.items.duplicate()
	order.reverse()
	for o in order:
		if o.kind in Doc.PATHS or hidden(o):continue
		if doc.footprint(o).has_point(p):return o
	for on_top in [true,false]:
		for o in order:
			if (o.kind=="bridge")==on_top and o.kind in Doc.PATHS and ground.path_visible(o.kind) and Doc.path_distance(o,p)<=o.width/2.0+3.0/zoom:return o
	return {}

func paint_value() -> int:
	return int(not erase_water) if tool=="water" else PAINT.find(tool)

func paint_cells() -> Array:
	return doc.data.water if tool=="water" else doc.data.cells

func paint(p:Vector2):
	var layer:=paint_cells()
	var value:=paint_value()
	var cell := Vector2i(p/32)
	for y in range(maxi(0,cell.y-radius+1),mini(doc.data.rows,cell.y+radius)):
		for x in range(maxi(0,cell.x-radius+1),mini(doc.data.cols,cell.x+radius)):
			if Vector2i(x,y).distance_to(cell)>radius-0.5:continue
			layer[y*int(doc.data.cols)+x]=value

func flood(p:Vector2):
	var cell:=Vector2i(p/32)
	var cols:=int(doc.data.cols)
	var layer:=paint_cells()
	var target:int=layer[cell.y*cols+cell.x]
	var new_value:=paint_value()
	if target==new_value:return
	var stack: Array[Vector2i]=[cell]
	var region:=Rect2i(0,0,cols,doc.data.rows)
	while not stack.is_empty():
		var at:Vector2i=stack.pop_back()
		if not region.has_point(at) or layer[at.y*cols+at.x]!=target:continue
		layer[at.y*cols+at.x]=new_value
		for dir in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
			stack.append(at+dir)

func remove_selected():
	if selected.is_empty():return
	var old := doc.data.duplicate(true)
	doc.data.items.erase(selected)
	selected={}
	doc.checkpoint(old)
	refresh(true)
	changed.emit()

func cancel():
	if drag!="" and drag!="pan":
		doc.data=before
		selected={}
		refresh(true)
		changed.emit()
	drag=""
	before={}
	queue_redraw()

func begin(p:Vector2):
	if not Rect2(Vector2.ZERO,doc.extent()).has_point(p):return
	before=doc.data.duplicate(true)
	anchor=align(p)
	previous=p
	if tool=="select":
		if selected.get("kind","") in Doc.PATHS:
			var handles := {"start":Doc.start(selected),"end":Doc.end_of(selected)}
			if selected.kind in ["curve","river"]:handles["control"]=Doc.control(selected)
			for key in handles:
				if p.distance_to(handles[key])*zoom<=10:
					drag=key
					return
		selected=pick(p)
		if not selected.is_empty():
			drag="move"
			original=selected.duplicate()
		changed.emit()
	elif tool=="erase":
		selected=pick(p)
		remove_selected()
	elif tool=="tile":
		drag="tiles"
		paint_tile(p)
	elif tool in PAINT:
		if bucket:
			flood(p)
			doc.checkpoint(before)
			changed.emit()
		else:
			drag="paint"
			paint(p)
		refresh(true)
	elif tool=="tree":
		drag="trees"
		last_tree=anchor
		selected=doc.add("tree",anchor,Vector2.ZERO,width,Doc.TREES[int(doc.data.next)%6])
	elif tool in Doc.PATHS:
		drag="path"
	else:
		var att := prop if tool=="decor" else asset
		var bound := doc.dimensions({"kind":tool,"asset":att})/2.0
		var pos := anchor.clamp(bound,doc.extent()-bound)
		selected=doc.add(tool,pos,Vector2.ZERO,width,att)
		doc.checkpoint(before)
		changed.emit()
	queue_redraw()

func move_to(p:Vector2):
	var dest := align(p)
	if drag=="tiles":
		var count:=maxi(1,ceili(previous.distance_to(p)/8))
		for i in count:paint_tile(previous.lerp(p,float(i+1)/count))
		previous=p
	elif drag=="paint":
		var steps := maxi(1,ceili(previous.distance_to(p)/14.0))
		for i in steps:paint(previous.lerp(p,(i+1.0)/steps))
		previous=p
		refresh(true)
	elif drag=="trees":
		while dest.distance_to(last_tree)>=48:
			last_tree=last_tree.move_toward(dest,48)
			selected=doc.add("tree",last_tree,Vector2.ZERO,width,Doc.TREES[int(doc.data.next)%6])
	elif drag=="move":
		var delta := dest-anchor
		var bound := Vector2.ZERO if original.kind in Doc.PATHS else doc.dimensions(original)/2.0
		var low := Doc.start(original)
		var high := low
		if original.kind in Doc.PATHS:
			low=low.min(Doc.end_of(original))
			high=high.max(Doc.end_of(original))
		delta=delta.clamp(bound-low,doc.extent()-bound-high)
		selected.x=original.x+delta.x
		selected.y=original.y+delta.y
		if original.kind in ["building","decor"]:update_street()
		if original.kind in Doc.PATHS:
			selected.ex=original.ex+delta.x
			selected.ey=original.ey+delta.y
			selected.cx=clampf(original.cx+delta.x,0,doc.extent().x)
			selected.cy=clampf(original.cy+delta.y,0,doc.extent().y)
			refresh(true)
	elif drag in ["start","end","control"]:
		var prefix := {"start":"","end":"e","control":"c"}[drag] as String
		selected[prefix+"x"]=dest.x
		selected[prefix+"y"]=dest.y
		refresh(true)
	queue_redraw()

func finish(p:Vector2):
	if drag=="" or drag=="pan":
		drag=""
		return
	if drag=="path":
		var dest := align(p)
		if anchor.distance_to(dest)>=16:
			selected=doc.add(tool,anchor,dest,river_width if tool=="river" else width)
			if tool=="river":selected.banks=banks
			refresh(true)
	else:
		move_to(p)
	doc.checkpoint(before)
	before={}
	drag=""
	changed.emit()
	queue_redraw()

func _gui_input(event):
	if event is InputEventMouseMotion:
		if drag=="pan":
			offset+=event.relative
			fitted=false
		cursor=(event.position-offset)/zoom
		if drag!="":move_to(cursor)
		update_cursor()
	if event is InputEventMouseButton:
		cursor=(event.position-offset)/zoom
		if event.pressed:
			if event.button_index in [MOUSE_BUTTON_WHEEL_DOWN,MOUSE_BUTTON_WHEEL_UP]:
				zoom_at(event.position,1.18 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1/1.18)
			elif event.button_index in [MOUSE_BUTTON_RIGHT,MOUSE_BUTTON_MIDDLE] or Input.is_key_pressed(KEY_SPACE):
				cancel()
				drag="pan"
			elif event.button_index==MOUSE_BUTTON_LEFT:
				begin(cursor)
			accept_event()
		elif event.button_index==MOUSE_BUTTON_LEFT:finish(cursor)
		elif drag=="pan":drag=""

func _draw():
	if not doc or size.x<1:return
	draw_rect(Rect2(Vector2.ZERO,size),Color("07131e"))
	street.position=offset
	street.scale=Vector2.ONE*zoom/Doc.SCALE
	street.visible=show_decor
	var bounds := Rect2(offset,doc.extent()*zoom)
	var light:=Doc.RULES.BattleClock.new({"timeOfDay":doc.data.time}).tint(0)
	var tint:Color=street.ambient(Color(light.x,light.y,light.z),street.darkness)
	street.modulate=Color.WHITE
	draw_texture_rect(surface.get_texture(),bounds,false,tint)
	draw_set_transform(offset,0,Vector2.ONE*zoom)
	if grid:
		var step := 32 if zoom>=0.35 else 128
		for x in range(0,doc.extent().x,step):
			draw_line(Vector2(x,0),Vector2(x,doc.extent().y),Color(0.83,0.96,1,0.24),1/zoom)
		for y in range(0,doc.extent().y,step):
			draw_line(Vector2(0,y),Vector2(doc.extent().x,y),Color(0.83,0.96,1,0.24),1/zoom)
	var shadow := Doc.RULES.shadow_direction({"lightAngle":doc.data.angle})
	var labels := []
	var counts := {"west":0,"east":0,"point":0}
	for o in doc.data.items:
		if o.kind in Doc.PATHS or hidden(o):continue
		var p := Doc.start(o)
		var s := Doc.span(o)
		var r := doc.footprint(o)
		if o.kind=="decor":
			if o==selected:draw_rect(r.grow(2/zoom),GOLD,false,2/zoom)
			continue
		var dead:bool=ruins and o.kind=="building"
		var texture := tex(doc.picture(o,dead))
		if o.kind not in ["point","tree"] and not dead:
			draw_texture_rect(texture,Rect2(r.position+shadow*doc.shadow_length(o)/Doc.SCALE,r.size),false,Color(0.03,0.06,0.12,0.34))
		if o.has("hk_angle"):
			draw_set_transform(offset+p*zoom,o.hk_angle,Vector2.ONE*zoom)
			draw_texture_rect(texture,Rect2(-r.size/2,r.size),false,tint)
			draw_set_transform(offset,0,Vector2.ONE*zoom)
		else:draw_texture_rect(texture,r,false,tint)
		if o.kind in MARK:
			counts[o.kind]+=1
			var label := str(counts[o.kind])
			if o.kind!="point":
				label=("ABC" if o.kind=="west" else "XYZ").substr(counts[o.kind]-1,1)
			if o.kind!="point" and o.has("marker"):label=String.chr((90-int(o.number)+1) if o.kind=="east" else (65+int(o.number)-1))
			labels.append([p,label,MARK[o.kind]])
			draw_arc(p,s*0.57,0,TAU,48,MARK[o.kind],2.0/zoom)
		if collision and o.kind!="tree":
			var hit := doc.hitbox(o)
			if o.kind=="point":hit=Rect2(p-Vector2.ONE*72,Vector2.ONE*144)
			elif o.kind!="building":hit=r.grow(-s*0.15)
			draw_rect(hit,Color(1,0.4,0.25,0.32))
			draw_rect(hit,Color("ff916b"),false,1/zoom)
		if o==selected:draw_rect(r.grow(2/zoom),GOLD,false,2/zoom)
	if selected.get("kind","") in Doc.PATHS and ground.path_visible(selected.kind):
		draw_polyline(Doc.line(selected),GOLD,2/zoom)
		var dots := [Doc.start(selected),Doc.end_of(selected)]
		if selected.kind in ["curve","river"]:
			dots.append(Doc.control(selected))
			for i in 2:draw_line(dots[i],dots[2],Color(1,1,1,0.65),1/zoom)
		for v in dots:
			draw_circle(v,7/zoom,Color("081822"))
			draw_circle(v,5/zoom,GOLD)
	if inside or drag=="path":
		var p := align(cursor)
		if tool in PAINT:
			var cell := (cursor/32).floor()*32+Vector2.ONE*16
			draw_arc(cell,16 if bucket else (radius-0.5)*32,0,TAU,48,TEAL,1.5/zoom)
		elif drag=="path" and p!=anchor:
			var preview := {"kind":tool,"x":anchor.x,"y":anchor.y,"ex":p.x,"ey":p.y}
			var center := doc.bend(anchor,p)
			preview.cx=center.x
			preview.cy=center.y
			draw_polyline(Doc.line(preview),Color(0.29,0.98,0.93,0.55),river_width if tool=="river" else width)
		elif tool=="tile":
			draw_rect(Rect2((cursor/16).floor()*16,Vector2.ONE*16),TEAL,false,1/zoom)
		elif tool=="decor":
			if prop in Doc.HK.Art.Signs.RECTS:
				var signs=Doc.HK.Art.Signs
				var span:Vector2=signs.size(prop)/Doc.SCALE
				var frame:=Rect2(p-span/2,span)
				draw_texture_rect_region(signs.SHEET,frame,Rect2(signs.source(prop,false)))
				draw_rect(frame,TEAL,false,1/zoom)
			else:draw_arc(p,12.0,0,TAU,24,TEAL,2/zoom)
		elif tool in Doc.ITEMS:
			var ghost := {"kind":tool,"asset":"A" if tool=="tree" else asset}
			var s := doc.dimensions(ghost)
			draw_texture_rect(tex(doc.picture(ghost,ruins and tool=="building")),Rect2(p-s/2,s),false,tint*Color(1,1,1,0.66))
		elif tool in Doc.PATHS:
			draw_circle(p,4/zoom,TEAL)
	draw_set_transform(Vector2.ZERO)
	draw_rect(bounds,Color("7395a5"),false,1)
	var font := get_theme_default_font()
	for tag in labels:
		var center:Vector2=offset+tag[0]*zoom
		draw_circle(center,12,Color("081827"))
		draw_arc(center,12,0,TAU,36,tag[2],1.5)
		draw_string(font,center+Vector2(-11,5),tag[1],HORIZONTAL_ALIGNMENT_CENTER,22,14,tag[2])

