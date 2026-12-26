extends Node2D
## Local scenery only. Sources, timings and holiday selection come from shared map data.
const NYFacade=preload("res://scripts/maps/ny_facade.gd")
const HKFacade=preload("res://scripts/maps/hk_facade.gd")
const Signs=preload("res://scripts/maps/hk_signs.gd")
const TYPES:={"street":"单头路灯","twin":"双头路灯","signal_n":"信号灯 · 北","signal_s":"信号灯 · 南","signal_w":"信号灯 · 西","signal_e":"信号灯 · 东","fir":"圣诞树","light":"独立灯点",
	"sign_violet":"招牌 · 紫竖牌","sign_rose":"招牌 · 桃红灯箱","sign_red":"招牌 · 红灯箱",
	"sign_blue":"招牌 · 蓝竖牌","sign_gold":"招牌 · 金竖牌","sign_pink":"招牌 · 玫红宽牌"}
const PERIODS:={"":"常规","christmas":"圣诞节","newyear":"新年"}
const MODES:={"night":"夜间照明","always":"常亮","blink":"警示闪烁","glow":"夜间自发光"}
const ICES:=[Color("ffc56b"),Color("5edfd4"),Color("e74a58"),Color("ffedc0")]
var season:=""
var harbour:=false
var grid:NYFacade
var props:=[]
var buildings:=[]
var dead:={}
# CanvasItem caches the draw lists and culls off-camera districts. No PointLight2D
# passes, per-frame nearest-lamp queries, or redraw of unrelated streets on damage.
const BLOCK := 800.0
var blocks:={}
var building_blocks:={}
var day:Node2D
var night:Node2D
var spill_z:=0 # Editor previews keep their local depth.
var permanent_spill:Node2D
var warning_spill:Node2D
var permanent:Node2D
var signals:Node2D
var warning:Node2D
var halo:GradientTexture2D
var phase:=-1
var darkness:=0.0
var last_update:=-10.0

static func holiday(data:Dictionary) -> String:
	var key:String=data.get("holiday","")
	return key if key in PERIODS and key in data.get("holidays",[]) else ""

static func supported(t:Dictionary) -> bool:
	if not t.get("holidays",[]) is Array or not t.get("lighting",[]) is Array:return false
	for k in t.get("holidays",[]):
		if not k in PERIODS:return false
	if t.get("lighting",[]).size()>24:return false
	for l in t.get("lighting",[]):
		if not l is Dictionary or l.get("mode") not in MODES:return false
		if not l.get("color") is String or not l.color.is_valid_html_color():return false
		for k in ["u","v","radius","power"]:
			if typeof(l.get(k)) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(l[k]):return false
		if l.u<0 or l.u>1 or l.v<0 or l.v>1 or l.radius<1 or l.radius>500 or l.power<0 or l.power>3:return false
	return true

func light_layer(callback:Callable) -> Node2D:
	var layer:=Node2D.new()
	var mat:=CanvasItemMaterial.new()
	mat.light_mode=CanvasItemMaterial.LIGHT_MODE_UNSHADED
	mat.blend_mode=CanvasItemMaterial.BLEND_MODE_ADD
	layer.material=mat
	if callback.is_valid():layer.draw.connect(callback)
	add_child(layer)
	return layer

# The child inherits visibility, tint and additive material from the source.
# It never draws a bulb, a glyph or a concentrated spot over a passing actor.
func spill_layer(source:Node2D) -> Node2D:
	var wash:=Node2D.new()
	wash.use_parent_material=true
	wash.z_as_relative=spill_z==0
	wash.z_index=spill_z
	wash.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
	source.add_child(wash)
	return wash

func _ready():
	halo=GradientTexture2D.new()
	halo.width=64
	halo.height=64
	halo.gradient=Gradient.new()
	halo.gradient.offsets=PackedFloat32Array([0,0.24,0.58,1])
	halo.gradient.colors=PackedColorArray([Color.WHITE,Color(1,1,1,0.51),Color(1,1,1,0.13),Color(1,1,1,0)])
	halo.fill=GradientTexture2D.FILL_RADIAL
	halo.fill_from=Vector2(0.5,0.5)
	halo.fill_to=Vector2(1,0.5)
	day=Node2D.new()
	add_child(day)
	night=light_layer(Callable())
	permanent=light_layer(func():draw_custom(permanent,"always"))
	signals=light_layer(draw_signals)
	warning=light_layer(func():draw_custom(warning,"blink"))
	permanent_spill=spill_layer(permanent)
	permanent_spill.draw.connect(func():draw_sources(permanent_spill,"always",props,buildings,true))
	warning_spill=spill_layer(warning)
	warning_spill.draw.connect(func():draw_sources(warning_spill,"blink",props,buildings,true))

func configure(data:Dictionary,ruined:=false,battle_sprites:Array=[]):
	season=holiday(data)
	harbour=data.get("cityStyle","")=="hongkong"
	dead.clear()
	props=[]
	buildings=[]
	var facades:Array=data.get("sprites",[]).filter(func(b):return b.has("buildingId"))
	for o in data.get("decorations",[]):
		if o.get("season","")!="" and o.season!=season:continue
		if o.kind=="fir" and season!="christmas":continue
		if o.kind in Signs.RECTS:
			var facade:=Signs.host(o,facades)
			if not facade.is_empty():
				if ruined:continue
				var sign:Dictionary=o.duplicate()
				sign.host=facade.buildingId
				sign.right=o.x>facade.x
				props.append(sign)
				continue
		props.append(o)
	if grid:
		grid.free()
		grid=null
	if not ruined:
		if data.get("id")=="PVP_NY_1":
			grid=NYFacade.new()
			night.add_child(grid)
			grid.setup(self,facades)
			# The grid handles its own damage. Only batch custom lights separately.
			buildings=facades.filter(func(b):return b.has("lighting") or b.has("holidays"))
		else:
			buildings=facades.filter(func(b):return b.has("lighting") or b.has("holidays") or b.get("windows",false))
		# Runtime HQs are appended after the authored map sprites. Drawing from
		# those records keeps the fixtures aligned with rotation and map scale.
		for sprite in battle_sprites:
			if sprite.file == FORTRESS and sprite.has("buildingId"): buildings.append(sprite)
	rebuild()

func block_for(item:Dictionary) -> Dictionary:
	var key:=Vector2i(floori(item.x/BLOCK),floori(item.y/BLOCK))
	if not blocks.has(key):
		var batch:={"props":[],"buildings":[]}
		var base:=Node2D.new()
		var lit:=Node2D.new()
		day.add_child(base)
		night.add_child(lit)
		lit.use_parent_material=true
		base.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
		base.draw.connect(draw_day.bind(base,batch.props,batch.buildings))
		lit.draw.connect(draw_night.bind(lit,batch.props,batch.buildings))
		batch.base=base
		batch.lit=lit
		var wash:=spill_layer(lit)
		wash.draw.connect(draw_night.bind(wash,batch.props,batch.buildings,true))
		batch.spill=wash
		blocks[key]=batch
	return blocks[key]

func rebuild():
	for block in blocks.values():
		block.base.free()
		block.lit.free()
	blocks.clear()
	building_blocks.clear()

	for b in buildings:
		var block:=block_for(b)
		block.buildings.append(b)
		building_blocks[b.buildingId]=block
	for o in props:
		var host_block:Dictionary=building_blocks.get(o.get("host",""),{})
		if host_block.is_empty():host_block=block_for(o)
		host_block.props.append(o)
	for layer in [permanent,warning,signals,permanent_spill,warning_spill]:layer.queue_redraw()
	last_update=-10

func destroy(key:String):
	if grid:grid.destroy(key)
	if dead.has(key) or not building_blocks.has(key):return
	dead[key]=true
	var block:Dictionary=building_blocks[key]
	block.base.queue_redraw()
	block.lit.queue_redraw()
	block.spill.queue_redraw()
	for layer in [permanent,warning,permanent_spill,warning_spill]:layer.queue_redraw()

func ambient(base:Color,amount:float) -> Color:
	# Snow reflects the light of the city without changing the night schedule.
	if season=="newyear":return base.lerp(Color("927f9c"),amount*0.62)
	if season=="christmas":return base.lerp(Color(0.42,0.52,0.68),amount*0.65)
	if harbour:return base.lerp(Color("646e98"),amount*0.54)
	return base

func set_darkness(amount:float):
	darkness=amount
	night.modulate.a=amount
	night.visible=amount>0.005

func tick(elapsed:float):
	if elapsed>=last_update and elapsed-last_update<0.2:return
	last_update=elapsed
	if grid and night.visible:grid.tick(elapsed)
	warning.visible=fmod(elapsed,1.6)<0.6
	var step:=floori(elapsed)%18
	var next:=int(step>=9)*2+int(step%9>=7)
	if next!=phase:
		phase=next
		signals.queue_redraw()

static func location(o:Dictionary,l:Dictionary) -> Vector2:
	return Vector2(o.x+(l.u-0.5)*o.width,o.y+(l.v-0.5)*o.height)

func glow(layer:Node2D,p:Vector2,c:Color,r:float,power:float,core:=5.0):
	layer.draw_texture_rect(halo,Rect2(p-Vector2.ONE*r,Vector2.ONE*r*2),false,Color(c,0.25*power))
	# Sample the opaque center of the same texture to keep all lights in one batch.
	solid(layer,Rect2(p-Vector2.ONE*(core*0.5),Vector2.ONE*core),Color(c,minf(power,1.0)))

func solid(layer:Node2D,rect:Rect2,c:Color):
	layer.draw_texture_rect_region(halo,rect,Rect2(31,31,2,2),c)

func draw_custom(layer:Node2D,mode:String):
	draw_sources(layer,mode,props,buildings)

func custom_light(layer:Node2D,p:Vector2,light:Dictionary,diffuse:bool):
	var r:float=light.radius
	var c:=Color(light.color)
	if (r>=48.0)==diffuse:
		layer.draw_texture_rect(halo,Rect2(p-Vector2.ONE*r,Vector2.ONE*r*2),false,Color(c,0.25*light.power))
	if not diffuse:solid(layer,Rect2(p-Vector2(2.5,2.5),Vector2(5,5)),Color(c,minf(light.power,1.0)))

func draw_sources(layer:Node2D,mode:String,local_props:Array,local_buildings:Array,diffuse:=false):
	for b in local_buildings:
		if dead.has(b.buildingId):continue
		for l in b.get("lighting",[]):
			if l.mode==mode:custom_light(layer,location(b,l),l,diffuse)
	for o in local_props:
		if o.kind=="light" and o.get("mode","night")==mode:
			custom_light(layer,Vector2(o.x,o.y),o,diffuse)

func draw_signals():
	for o in props:
		if not o.kind.begins_with("signal"):continue
		var green:bool=(o.kind in ["signal_n","signal_s"])==(phase<2)
		var c:=Color("ff3f39")
		if green:c=Color("ffc654") if phase%2 else Color("37ffa7")
		glow(signals,Vector2(o.x,o.y-21+(6 if green else -6)),c,19,0.96,5)

func lantern(layer:Node2D,p:Vector2,lit:bool,k:=1.0):
	var red:=Color("d93223")
	var gold:=Color("ffb347")
	if lit:
		glow(layer,p,Color("ff5f21"),38*k,1.15,5*k)
		solid(layer,Rect2(p-Vector2(8,6)*k,Vector2(16,12)*k),Color(red,0.86))
		solid(layer,Rect2(p-Vector2(5,8)*k,Vector2(10,16)*k),Color(red,0.55))
		for dy in [-10,8]:
			solid(layer,Rect2(p+Vector2(-5,dy)*k,Vector2(10,2)*k),gold)
		solid(layer,Rect2(p+Vector2(-1,10)*k,Vector2(2,7)*k),gold)
	else:
		layer.draw_rect(Rect2(p-Vector2(1,22)*k,Vector2(2,38)*k),gold)
		layer.draw_rect(Rect2(p-Vector2(6,10)*k,Vector2(12,20)*k),gold)
		layer.draw_rect(Rect2(p-Vector2(7,8)*k,Vector2(14,16)*k),red)
		layer.draw_rect(Rect2(p-Vector2(9,6)*k,Vector2(18,12)*k),red)

func fir(layer:Node2D,p:Vector2,lit:bool):
	if not lit:
		draw_ellipse_shadow(layer,p)
		layer.draw_rect(Rect2(p+Vector2(-7,29),Vector2(14,24)),Color("694639"))
	for k in 3:
		var y:=p.y+33-29*k
		var half:=45-8*k
		if not lit:
			for j in range(0,half,4):
				var edge:=half-j
				layer.draw_rect(Rect2(p.x-edge,y-j*1.35,edge*2,6),Color("123c39") if j<9 else Color("236150"))
				layer.draw_rect(Rect2(p.x-edge,y-j*1.35,5,5),Color("cddfe6"))
				layer.draw_rect(Rect2(p.x+edge-5,y-j*1.35,5,5),Color("a5bbc4"))
		else:
			for i in range(-3,4):
				glow(layer,Vector2(p.x+i*(half-8)/3.0,y-4-i*i),ICES[posmod(k+i,4)],15,0.95,4)
	if lit:
		var tip:=p+Vector2(0,-66)
		glow(layer,tip,ICES[0],66,1.45,10)
		solid(layer,Rect2(tip-Vector2(12,2),Vector2(24,4)),ICES[3])
		solid(layer,Rect2(tip-Vector2(2,12),Vector2(4,24)),ICES[3])

func draw_ellipse_shadow(layer:Node2D,p:Vector2):
	layer.draw_set_transform(p+Vector2(0,42),0,Vector2(1,0.35))
	layer.draw_circle(Vector2.ZERO,48,Color(0,0,0,0.36))
	layer.draw_set_transform(Vector2.ZERO)

func festoon_y(b:Dictionary) -> float:
	var family:=HKFacade.family(b)
	if family and b.get("windows",false):
		return b.y+b.height*(14.0/HKFacade.layout(family).size.y-0.5)
	return b.y+b.height*0.23

func draw_day(layer:Node2D,local_props:Array,local_buildings:Array):
	for o in local_props:
		var p:=Vector2(o.x,o.y)
		if o.kind in Signs.RECTS:
			Signs.draw(self,layer,o,false)
			continue
		if o.kind=="fir":
			fir(layer,p,false)
			continue
		if o.kind=="light":continue
		layer.draw_rect(Rect2(p+Vector2(-7,23),Vector2(14,8)),Color("292935"))
		layer.draw_rect(Rect2(p+Vector2(-2,-23),Vector2(7,49)),Color("25212a"))
		layer.draw_rect(Rect2(p+Vector2(-2,-23),Vector2(3,48)),Color("968887"))
		if o.kind.begins_with("signal"):
			layer.draw_rect(Rect2(p+Vector2(-5,-32),Vector2(10,23)),Color("171721"))
			continue
		var arm:=13 if o.kind=="twin" else 10
		var left:float=-arm if o.kind=="twin" else 0
		layer.draw_rect(Rect2(p+Vector2(left,-24),Vector2(arm-left,4)),Color("938688"))
		for sign_dir in ([-1,1] if o.kind=="twin" else [1]):
			layer.draw_rect(Rect2(p+Vector2(arm*sign_dir-5,-26),Vector2(10,6)),Color("d7d6bf"))
		if season=="newyear" and o.get("festive",true):
			lantern(layer,p+Vector2(11,1),false)
		elif season=="christmas" and o.get("festive",true):
			# Rectangular pixel runs batch together with the poles and road furniture.
			layer.draw_rect(Rect2(p-Vector2(10,6),Vector2(20,12)),Color("14634c"))
			layer.draw_rect(Rect2(p-Vector2(6,10),Vector2(12,20)),Color("14634c"))
			layer.draw_rect(Rect2(p-Vector2(5,4),Vector2(10,8)),Color("302f3b"))
			layer.draw_rect(Rect2(p+Vector2(-6,5),Vector2(12,6)),Color("ce2934"))
	for b in local_buildings:
		if dead.has(b.buildingId) or season=="" or not season in b.get("holidays",[]):continue
		var origin:=Vector2(b.x-b.width*0.43,festoon_y(b))
		layer.draw_rect(Rect2(origin,Vector2(b.width*0.86,6)),Color("193735"))
		if season=="newyear":
			for dir in [-1,1]:lantern(layer,Vector2(b.x+dir*b.width*0.35,origin.y+14),false,1.6)

const FORTRESS := preload("res://scripts/core/map_rules.gd").FORTRESS
# Visible emitter rectangles on the 1254 x 1254 fortress texture, in source pixels.
const LAMPS := [
	Rect2(404,364,7,72),Rect2(404,625,7,73),Rect2(845,364,7,71),Rect2(844,625,8,72),
	Rect2(480,935,46,7),Rect2(590,929,75,8),Rect2(728,935,48,7),
	Rect2(234,1012,48,9),Rect2(973,1012,48,9)
]

func draw_fortress(layer:Node2D,b:Dictionary,diffuse:bool):
	layer.draw_set_transform(Vector2(b.x,b.y),b.get("angle",0.0),Vector2(b.width,b.height)/1254.0)
	for bar:Rect2 in LAMPS:
		var p := bar.get_center()-Vector2(627,627)
		var side := bar.size.y > bar.size.x
		var tint := Color("a2d9ff") if side else Color("fff1ce")
		if diffuse:
			# Soft light spills down the ramp. Lamp cores stay below all actors.
			var center := p if side else p+Vector2(0,87)
			var radius := Vector2(156,205) if side else Vector2(198,391)
			layer.draw_texture_rect(halo,Rect2(center-radius,radius*2),false,Color(tint,0.17))
		else:
			var radius := bar.size*0.9+Vector2(43,43)
			layer.draw_texture_rect(halo,Rect2(p-radius,radius*2),false,Color(tint,0.48))
			solid(layer,Rect2(p-bar.size/2,bar.size),Color(tint,0.8))
	layer.draw_set_transform(Vector2.ZERO)

func draw_night(layer:Node2D,local_props:Array,local_buildings:Array,diffuse:=false):
	draw_sources(layer,"night",local_props,local_buildings,diffuse)
	draw_sources(layer,"glow",local_props,local_buildings,diffuse)
	for o in local_props:
		var p:=Vector2(o.x,o.y)
		if o.kind in Signs.RECTS:Signs.draw(self,layer,o,true,diffuse)
		if o.kind=="fir" and not diffuse:fir(layer,p,true)
		if o.kind not in ["street","twin"]:continue
		var c:=Color(o.get("color","ffdb9b"))
		var power:float=o.get("power",1.0)
		var arm:=13 if o.kind=="twin" else 10
		for sign_dir in ([-1,1] if o.kind=="twin" else [1]):
			var tip:=p+Vector2(arm*sign_dir,-23)
			if not diffuse:glow(layer,tip,c,36,power,8)
			var r:float=o.get("radius",145)
			if (r>=48.0)!=diffuse:continue
			var center:=tip+Vector2(arm*sign_dir*2,0)
			layer.draw_texture_rect(halo,Rect2(center-Vector2.ONE*r,Vector2.ONE*2*r),false,Color(c,0.20*power))
		if diffuse:continue
		if season=="newyear" and o.get("festive",true):
			lantern(layer,p+Vector2(11,1),true)
		elif season=="christmas" and o.get("festive",true):
			glow(layer,p+Vector2(0,7),Color("ff3444"),19,1.0)
	for b in local_buildings:
		if dead.has(b.buildingId):continue
		if b.get("file","")==FORTRESS:
			draw_fortress(layer,b,diffuse)
			continue
		var family:=HKFacade.family(b)
		if family and b.get("windows",false):
			HKFacade.paint(self,layer,b,family,diffuse)
		elif not diffuse and b.get("windows",false):
			for row in 3:
				for i in 8:
					if posmod(hash(Vector3i(b.x,i,row)),5)>1:continue
					var corner:=Vector2(b.x+b.width*(i-3.5)*0.105,b.y+b.height*(0.30+row*0.062))
					solid(layer,Rect2(corner-Vector2(6,4),Vector2(12,8)),Color("ffd390",0.74))
		if diffuse or season=="" or not season in b.get("holidays",[]):continue
		var n:=maxi(2,roundi(b.width/16.0))
		for i in n:
			var u:=float(i)/(n-1)
			var p:=Vector2(b.x+(u-0.5)*b.width*0.86,festoon_y(b)+sin(u*3*PI)*6)
			var col:Color=ICES[(i+int(b.x))%4] if season=="christmas" else [ICES[0],ICES[2]][i%2]
			glow(layer,p,col,20,0.94,6)
		if season=="newyear":
			for dir in [-1,1]:lantern(layer,Vector2(b.x+dir*b.width*0.35,festoon_y(b)+14),true,1.6)
			continue
		var star:=Vector2(b.x,festoon_y(b)-b.height*0.10)
		glow(layer,star,ICES[0],38,1.2,9)
		solid(layer,Rect2(star-Vector2(12,1.5),Vector2(24,3)),ICES[3])
		solid(layer,Rect2(star-Vector2(1.5,13),Vector2(3,26)),ICES[3])
