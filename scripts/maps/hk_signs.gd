extends RefCounted
## Paired projecting signs in tile_3. Rects omit the pavement pixels.
const Facade=preload("res://scripts/maps/hk_facade.gd")
const SHEET=preload("res://assets/maps/HK_CITY/HK_CITY_legacy.png")
const RECTS:={
	"sign_violet":Rect2i(116,60,4,10),"sign_rose":Rect2i(116,70,4,5),
	"sign_red":Rect2i(116,81,4,5),"sign_blue":Rect2i(115,90,5,10),
	"sign_gold":Rect2i(116,100,4,10),"sign_pink":Rect2i(114,110,6,10)}
const COLORS:={"sign_violet":"c26bff","sign_rose":"ff5399","sign_red":"ff5031",
	"sign_blue":"29ddff","sign_gold":"ffbd36","sign_pink":"ff3883"}
const INK:={"sign_violet":0x83,"sign_rose":0xd7,"sign_red":0x6f,
	"sign_blue":0x49,"sign_gold":0x4c,"sign_pink":0x4b}
const SCALE:=8.0
static var glyphs:={}

static func size(kind:String) -> Vector2:
	return Vector2(RECTS[kind].size)*SCALE

static func host(o:Dictionary, buildings:Array) -> Dictionary:
	# Bind on placement. Detached signs are legal standalone props.
	var best:=33.0
	var result:={}
	for b in buildings:
		if absf(o.y-b.y)>b.height/2:continue
		# Three sprites have five transparent columns at each edge.
		var edge:float=b.width*(0.375 if Facade.family(b) in [1,2,7] else 0.5)
		var distance:=absf(absf(o.x-b.x)-edge)
		if distance<best:
			best=distance
			result=b
	return result

static func source(kind:String,right:bool) -> Rect2i:
	var region:Rect2i=RECTS[kind]
	if right:region.position.x=160
	return region

static func strokes(kind:String,right:bool) -> Array:
	var region:=source(kind,right)
	if not glyphs.has(region):
		var src:=SHEET.get_image()
		if src.is_compressed():src.decompress()
		var pixels:=[]
		for y in region.size.y:
			for x in region.size.x:
				var c:=src.get_pixel(region.position.x+x,region.position.y+y)
				if c.r8==INK[kind] or (kind=="sign_rose" and c.r8 in [0xba,0xab]):
					pixels.append(Vector2(x,y)*SCALE)
		glyphs[region]=pixels
	return glyphs[region]

static func draw(street,layer:Node2D,o:Dictionary,lit:bool,diffuse:=false):
	if street.dead.has(o.get("host","")):return
	var kind:String=o.kind
	var right:bool=o.get("right",false)
	var p:=Vector2(o.x,o.y)
	var span:=size(kind)
	var rect:=Rect2(p-span/2,span)
	if not lit:
		var rail:=Vector2(22 if right else -22,0)
		for h in [-1,1]:
			var a:=p+Vector2(0,h*span.y*0.32)
			layer.draw_line(a-rail,a,Color("272633"),5)
			layer.draw_line(a-rail,a,Color("776e70"),2)
		layer.draw_rect(rect.grow(2),Color("191522"))
		layer.draw_texture_rect_region(SHEET,rect,Rect2(source(kind,right)))
		return
	var power:float=o.get("power",1.0)
	var hue:=Color(o.get("color",COLORS[kind]))
	var radius:float=o.get("radius",68)
	var pool:=span+Vector2.ONE*radius*2
	if (radius>=48.0)==diffuse:
		layer.draw_texture_rect(street.halo,Rect2(p-pool/2,pool),false,Color(hue,0.37*power))
	if diffuse:return
	street.solid(layer,rect,Color(hue,0.21*power))
	var tube:=Color(hue.lerp(Color.WHITE,0.33),0.92*power)
	for offset in strokes(kind,right):
		street.solid(layer,Rect2(rect.position+offset,Vector2.ONE*SCALE),tube)
	# Bright outer rail and end caps. Keep the frame dimmer than the lettering.
	for y in [rect.position.y,rect.end.y-2]:
		street.solid(layer,Rect2(rect.position.x,y,span.x,2),Color(hue,0.84*power))
	var edge:=rect.end.x-2 if right else rect.position.x
	street.solid(layer,Rect2(edge,rect.position.y,2,span.y),Color(hue,0.78*power))

