extends RefCounted
const TILE := 240.0
const PALETTE := {0:"4a5459",20:"596769",40:"6a7471",60:"80847c"}
const GOLD := Color("d1b46b")
const STEEL := Color("313d42")

static func paint(canvas:CanvasItem,map:Dictionary,factor:float=1.0):
	factor *= float(map.get("battleScale",1.0))
	map = map.get("deckSource",map)
	canvas.draw_set_transform(Vector2.ZERO,0,Vector2.ONE*factor)
	var bounds := Vector2(map.width,map.height)
	_deck(canvas,Rect2(Vector2.ZERO,bounds),0)
	canvas.draw_line(Vector2(0,bounds.y/2),Vector2(bounds.x,bounds.y/2),Color("a69b69"),4)
	for region in map.get("terraces",[]):
		var r := Rect2(region.x,region.y,region.width,region.height)
		var z := int(region.z)
		_deck(canvas,r,z)
		if r.size.x < 400:
			canvas.draw_rect(r,Color("0818224c"))
			_edge(canvas,r.position,Vector2.DOWN,r.size.y,Vector2.RIGHT)
			_edge(canvas,Vector2(r.end.x,r.position.y),Vector2.DOWN,r.size.y,Vector2.LEFT)
			_label(canvas,r.get_center()+Vector2(0,45),str(int(r.size.x)),26)
		else:
			_edge(canvas,Vector2(r.position.x,r.end.y),Vector2.RIGHT,r.size.x,Vector2.DOWN)
			_edge(canvas,r.position,Vector2.DOWN,r.size.y-320,Vector2.LEFT)
			_label(canvas,Vector2(r.position.x+280,490),"+"+str(z),102)
			_label(canvas,Vector2(r.position.x+280,364),"T E R R A C E   /   0"+str(z/20),22)
		if r.end.x == map.terraces[2].x+map.terraces[2].width: _edge(canvas,Vector2(r.end.x,0),Vector2.DOWN,r.size.y,Vector2.RIGHT)
	for water in map.get("waterRegions",[]):
		_pool(canvas,Rect2(water.x,water.y,water.width,water.height),int(water.z))
	for ramp in map.get("ramps",[]):
		var r := Rect2(ramp.x,ramp.y,240,ramp.height)
		canvas.draw_rect(r,Color("526064"))
		for y in [r.position.y,r.end.y-10]:
			canvas.draw_rect(Rect2(r.position.x,y,240,10),STEEL)
			for i in 6: canvas.draw_rect(Rect2(r.position.x+i*40+5,y,20,8),GOLD)
		for i in 3:
			var p := r.position+Vector2(40+i*80,r.size.y/2)
			var dir := 1 if ramp.high > ramp.low else -1
			canvas.draw_line(p+Vector2(34,-142),p+Vector2(34,142),Color("3c484c"),3)
			for dy in [-64,0,64]:
				var mid := p+Vector2(0,dy)
				canvas.draw_polyline(PackedVector2Array([mid+Vector2(-16*dir,-22),mid+Vector2(9*dir,0),mid+Vector2(-16*dir,22)]),Color("c7d2c3"),6)
	if map.has("sectors"):
		for edge in map.sectors:
			var x: float = edge if int(map.bases[0].owner)==1 else bounds.x-edge
			canvas.draw_dashed_line(Vector2(x,0),Vector2(x,bounds.y),GOLD,8,72)
		for p in map.points:
			_label(canvas,Vector2(p.x,p.y-370),str(p.name),80)
		for block in map.obstacles:
			var r := Rect2(block.x-block.width/2,block.y-block.height/2,block.width,block.height)
			canvas.draw_rect(Rect2(r.position+Vector2(18,20),r.size),Color("12191d85"))
			canvas.draw_rect(r,STEEL)
			canvas.draw_rect(r.grow(-6),Color("788384"))
			canvas.draw_rect(r.grow(-17),Color("525d61"))
			for y in [r.position.y+12,r.end.y-26]:
				for i in 5:
					canvas.draw_rect(Rect2(r.position.x+14+32*i,y,22,14),GOLD)
	else:
		_label(canvas,Vector2(1560,1770),"R A N G E    /    0 0",29)
	canvas.draw_set_transform(Vector2.ZERO)

static func _label(canvas:CanvasItem,at:Vector2,value:String,pixels:int):
	canvas.draw_string(ThemeDB.fallback_font,at-Vector2(225,0),value,HORIZONTAL_ALIGNMENT_CENTER,450,pixels,Color("e3ead67f"))

static func _deck(canvas:CanvasItem,area:Rect2,z:int):
	var tint := Color(PALETTE[z])
	canvas.draw_rect(area,tint.darkened(0.10))
	for y in range(ceili(area.size.y/TILE)):
		for x in range(ceili(area.size.x/TILE)):
			var p := area.position + Vector2(x,y)*TILE
			var extent := (area.end-p).min(Vector2.ONE*TILE)
			canvas.draw_rect(Rect2(p,extent).grow(-1),tint if (x+y)%2==0 else tint.darkened(0.033))
			canvas.draw_rect(Rect2(p+Vector2(9,9),Vector2(5,5)),Color("202f3655"))

static func _edge(c:CanvasItem,p:Vector2,axis:Vector2,length:float,down:Vector2):
	var end := p+axis*length
	c.draw_line(p+down*20,end+down*20,Color("121d24a8"),40)
	c.draw_line(p+down*8,end+down*8,STEEL,17)
	c.draw_line(p,end,Color("bec8bd"),4)
	c.draw_line(p-down*12,end-down*12,Color("3c4445"),12)
	for i in range(0,int(length)-19,40):
		var a := p+axis*i
		c.draw_line(a-down*8,a-down*16+axis*18,GOLD,7)
		if i%120==0:c.draw_line(a+down*3,a+down*16,Color("1a272c"),6)

static func _pool(c:CanvasItem,r:Rect2,z:int):
	var shallow := z == -10
	c.draw_rect(r,Color("40777c") if shallow else Color("203e50"))
	var rng := RandomNumberGenerator.new()
	rng.seed = 638
	for i in int(r.get_area()/1750):
		var pos := r.position+Vector2(rng.randf_range(0,r.size.x-40),rng.randf_range(0,r.size.y-5))
		c.draw_rect(Rect2(pos,Vector2(rng.randi_range(6,38),rng.randi_range(2,5))),Color("95d6de19"))
	if shallow:
		c.draw_rect(r,Color("91c9bf"),false,4)
		c.draw_rect(r.grow(-12),Color("92d0cd66"),false,2)
		for x in [r.position.x+430,r.end.x-430]:
			_label(c,Vector2(x,r.position.y+92),"SHALLOW   /   −10",38)
	else:
		c.draw_rect(r,Color("85b2b9"),false,3)
		_label(c,r.get_center()+Vector2(0,50),str(z),96)
		_label(c,r.get_center()-Vector2(0,70),"D E E P    /    0 1",24)
