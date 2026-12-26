extends RefCounted
## Coordinates are expressed in the original House_HK_* pixel grid.
## Sample the seven source textures once, then reuse the existing additive
## street atlas. No timers, per-window nodes, or edits to building textures.
const PREFIX := "maps/NEWCITY_01/House_HK_"
const SIGNS := {1:Rect2i(8,31,10,4),4:Rect2i(3,31,15,4),5:Rect2i(3,41,14,4),
	6:Rect2i(3,21,10,4),7:Rect2i(15,16,10,4)}
const NEON := [Color("ff427b"),Color("27e2ff"),Color("ff503b"),Color("45ffbd"),Color("ffac42"),Color("b47bff")]
const ROOMS := [Color("ffbb73"),Color("ffdf96"),Color("ffe5c9"),Color("91ccff"),Color("69d9ed"),Color("c5ddff")]
static var layouts:={}

static func family(b:Dictionary) -> int:
	var path:String=b.get("file","")
	if not path.begins_with(PREFIX):return 0
	var id:=int(path.get_basename().right(1))
	return id if id>=1 and id<=7 and path==PREFIX+str(id)+".png" else 0

static func layout(id:int) -> Dictionary:
	if layouts.has(id):return layouts[id]
	var texture:Texture2D=load("res://assets/"+PREFIX+str(id)+".png")
	var src:=texture.get_image()
	if src.is_compressed():src.decompress()
	var panes:Array[Rect2i]=[]
	var letters:Array[Rect2i]=[]
	var levels:=PackedFloat32Array()
	var sign:Rect2i=SIGNS.get(id,Rect2i())
	if sign.has_area():
		# Keep the pixel lettering, including the two-tone strokes on the blue sign.
		for y in range(sign.position.y+1,sign.end.y-1):
			var base:=src.get_pixel(sign.position.x+int(id==7 and y==18),y)
			for x in range(sign.position.x,sign.end.x):
				var c:=src.get_pixel(x,y)
				if c.get_luminance()>base.get_luminance()+0.045:
					letters.append(Rect2i(x,y,1,1))
	if id in [2,3]:
		# Ribbon glazing. Split only at a change in glass colour. Skip the
		# concrete spine separating the two wings of the wider office.
		var spans:=[Vector2i(8,31)] if id==2 else [Vector2i(3,26),Vector2i(31,37)]
		for y in [18,22,26,30]:
			for span in spans:
				var x:int=span.x
				while x<span.y:
					var start:=x
					var glass:=src.get_pixel(x,y+1)
					x+=1
					while x<span.y and src.get_pixel(x,y+1)==glass:x+=1
					if glass.r<0.18:continue
					panes.append(Rect2i(start,y,x-start,3))
					levels.append(clampf((glass.r-0.18)*6,0.0,1.0))
	elif id==7:
		# The three recessed bands sit behind the balcony railings.
		for y in [21,27,33]:
			for x in range(10,30,4):
				panes.append(Rect2i(x,y,3,2))
				levels.append(0.5)
	else:
		for y in range(16,src.get_height()-9,5):
			for x in range(8 if id==1 else 3,src.get_width()-(8 if id==1 else 5),5):
				panes.append(Rect2i(x,y,4,4))
				# The lighter glass has a narrow right-hand reflection.
				levels.append(1.0 if src.get_pixel(x+1,y).r>0.14 else 0.0)
	layouts[id]={"size":Vector2(src.get_size()),"panes":panes,"levels":levels,"letters":letters,"sign":sign}
	return layouts[id]

static func spill(street,layer:Node2D,p:Vector2,span:Vector2,hue:Color,strength:float):
	layer.draw_texture_rect(street.halo,Rect2(p-span/2,span),false,Color(hue,strength))

static func paint(street,layer:Node2D,b:Dictionary,id:int,diffuse:=false):
	var plan:=layout(id)
	var size:Vector2=plan.size
	var extent:=Vector2(b.width,b.height)
	layer.draw_set_transform(Vector2(b.x,b.y)-extent/2,0,extent/size)
	# Position is the same in Tiled, the draft and the battle. A building's
	# pattern remains fixed through time-of-day changes and block redraws.
	var variant:=posmod(hash(Vector2i(roundi(b.x),roundi(b.y))),65521)
	var tone:Color=NEON[posmod(variant+id,NEON.size())]
	if diffuse:
		# Diffuse, coloured light reflected by the shop front and the pavement.
		var ground:=Vector2(size.x/2,size.y)
		spill(street,layer,ground,Vector2(size.x*1.65,19),tone,0.155)
		spill(street,layer,ground+Vector2(0,3),Vector2(size.x*0.91,7),tone,0.12)
		layer.draw_set_transform(Vector2.ZERO)
		return
	var cold:=id==3 or id==7 or (id==4 and variant%2==0)
	var window_count:int=plan.panes.size()
	for i in window_count:
		var glass:float=plan.levels[i]
		var pane:=Rect2(plan.panes[i])
		var key:=posmod(hash(Vector2i(variant,i)),65521)
		if key%100 >= 24+glass*50:continue
		var cool:bool=floori(key/100.0)%10 < (8 if cold else 2)
		var hue:Color=ROOMS[(3 if cool else 0)+floori(key/1000.0)%3]
		var level:float=(0.33+0.38*glass)*(0.73+0.09*(key%5))
		if pane.size.y==4:
			# A darker curtain, a lit room and a bright strip behind the mullion.
			street.solid(layer,pane,Color(hue,level*0.29))
			street.solid(layer,Rect2(pane.position+Vector2(1,1),Vector2(2,3)),Color(hue,level*0.67))
			street.solid(layer,Rect2(pane.position+Vector2(1,1),Vector2(2,1)),Color(hue,level*0.22))
		else:
			street.solid(layer,pane,Color(hue,level*0.49))
			street.solid(layer,Rect2(pane.position+Vector2.DOWN,Vector2(pane.size.x,1)),Color(hue,level*0.52))
		spill(street,layer,pane.get_center(),pane.size+Vector2(6,6),hue,level*0.17)
	var sign:=Rect2(plan.sign)
	if sign.has_area():
		var center:=sign.get_center()
		spill(street,layer,center,sign.size+Vector2(17,12),tone,0.36)
		street.solid(layer,sign,Color(tone,0.26))
		for pixel in plan.letters:street.solid(layer,Rect2(pixel),tone.lerp(Color.WHITE,0.36))
		if id!=7:
			var start:=sign.end.x+1
			var width:=size.x-start-(8 if id==1 else 3)
			var strip:=Rect2(start,sign.position.y+2,width,0.5)
			street.solid(layer,strip,Color(tone,0.84))
			spill(street,layer,strip.get_center(),Vector2(width+4,5),tone,0.33)
			for x in range(int(sign.position.x),int(size.x)-(8 if id==1 else 3),5):
				var foot:=Vector2(x,size.y-4)
				var shop:Color=ROOMS[(variant+x)%ROOMS.size()]
				street.solid(layer,Rect2(foot,Vector2(4,4)),Color(shop,0.14))
				street.solid(layer,Rect2(foot+Vector2(1,2),Vector2(2,2)),Color(shop,0.42))
			spill(street,layer,Vector2(center.x,size.y),Vector2(24,11),tone,0.24)
	# Architectural neon along selected fasciae, never across the blank rooftop.
	if id==3 or (id in [4,5,7] and variant%3==0):
		var x:=28.0 if id==3 else (6.0 if id==7 else 1.0)
		var height:=17.0 if id==3 else size.y-19.0
		street.solid(layer,Rect2(x,15,0.7,height),Color(tone,0.83))
		spill(street,layer,Vector2(x,15+height/2),Vector2(7,height+6),tone,0.34)
		street.solid(layer,Rect2(x-2,14.5,5,0.6),tone)
	layer.draw_set_transform(Vector2.ZERO)

