@tool
extends RefCounted

const INK := Color("072433")
const ICE := Color("dcf7ff")
const CYAN := Color("5ffaf2")
const AMBER := Color("ffd178")
const LOCK_PRIORITY := Color("ffb77c")
const LOCK_PLAYER := Color("74edff")

static func label(c: Control, caption: String, at: Vector2, width: float, height: int, tint: Color, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var font := c.get_theme_default_font()
	var text := c.tr(caption)
	var n := height
	while n > 10 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, n).x > width:
		n -= 1
	var p := (at + Vector2(-width/2, (font.get_ascent(n)-font.get_descent(n))/2)).round()
	c.draw_string_outline(font,p,text,align,width,n,5,INK)
	c.draw_string(font,p,text,align,width,n,tint)

static func ring(c: Control, p: Vector2, r: float, tint: Color, thick: float, angle := 0.0, span := TAU) -> void:
	var steps := maxi(16,ceili(72*span/TAU))
	c.draw_arc(p,r,angle,angle+span,steps,INK,thick+3,true)
	c.draw_arc(p,r,angle,angle+span,steps,tint,thick,true)

static func stroke(c: Control, path: PackedVector2Array, tint: Color, weight := 2.4) -> void:
	c.draw_polyline(path,INK,weight+3,true)
	c.draw_polyline(path,tint,weight,true)

static func shape(c: Control, path: PackedVector2Array, tint: Color) -> void:
	c.draw_colored_polygon(path,tint)
	path.append(path[0])
	c.draw_polyline(path,INK,1.8,true)

static func symbol(c: Control, key: String, p: Vector2, side: float, tint: Color) -> void:
	c.draw_set_transform(p,0,Vector2.ONE*side/32.0)
	match key:
		"fire","secondary":
			var shafts := [-8,0,8] if key=="fire" else [0]
			c.draw_set_transform(p,PI/4,Vector2.ONE*side/32.0)
			for x in shafts:
				var y := -3 if x==0 else 0
				shape(c,[Vector2(x-4,8+y),Vector2(x-4,-7+y),Vector2(x,-13+y),Vector2(x+4,-7+y),Vector2(x+4,8+y)],tint)
				stroke(c,[Vector2(x,11+y),Vector2(x,15+y)],tint,2)
			if key=="secondary":
				for x in [-1,1]: stroke(c,[Vector2(x*8,-7),Vector2(x*12,-10)],tint,2)
		"guard":
			stroke(c,[Vector2(0,-14),Vector2(12,-10),Vector2(12,1),Vector2(9,8),Vector2(0,14),Vector2(-9,8),Vector2(-12,1),Vector2(-12,-10),Vector2(0,-14)],tint)
			stroke(c,[Vector2(0,-9),Vector2(0,9)],tint)
		"tackle","evade":
			for x in [-13,0]:
				shape(c,[Vector2(x,-10),Vector2(x+8,-10),Vector2(x+16,0),Vector2(x+8,10),Vector2(x,10),Vector2(x+8,0)],tint)
			if key=="evade":
				for y in [-5,5]: stroke(c,[Vector2(-16,y),Vector2(-12,y)],tint,1.8)
		"main_wheel","sub_wheel":
			var color := CYAN if key == "main_wheel" else AMBER
			for i in 4:
				ring(c,Vector2.ZERO,11,color,4,i*PI/2+0.16,PI/2-0.32)
			c.draw_circle(Vector2.ZERO,3,color)
		"lock":
			for x in [-1,1]:
				for y in [-1,1]: stroke(c,[Vector2(x*5,y*13),Vector2(x*13,y*13),Vector2(x*13,y*5)],tint,3)
		"lock_priority":
			stroke(c,[Vector2.UP*13,Vector2.RIGHT*13,Vector2.DOWN*13,Vector2.LEFT*13,Vector2.UP*13],tint,3)
			c.draw_circle(Vector2.ZERO,3,tint,true,-1,true)
		"lock_player":
			c.draw_circle(Vector2(0,-6),5.5,tint,true,-1,true)
			c.draw_arc(Vector2(0,11),9,PI,TAU,16,tint,4,true)
		"reload":
			ring(c,Vector2.ZERO,11,tint,2.7,-0.82,4.96)
			shape(c,[Vector2(-16,-10),Vector2(-4,-12),Vector2(-6,-1)],tint)
		"map":
			stroke(c,[Vector2(-14,-10),Vector2(-5,-14),Vector2(5,-10),Vector2(14,-14),Vector2(14,10),Vector2(5,14),Vector2(-5,10),Vector2(-14,14),Vector2(-14,-10)],tint)
			for x in [-5,5]: stroke(c,[Vector2(x,-11),Vector2(x,11)],tint,1.8)
		"settings":
			for i in 3:
				var y := (i-1)*9
				var x: int = [-6,6,-2][i]
				stroke(c,[Vector2(-14,y),Vector2(14,y)],tint,2.5)
				stroke(c,[Vector2(x,y-4),Vector2(x,y+4)],tint,4)
		"pilot":
			ring(c,Vector2(0,-7),6,tint,2.4)
			stroke(c,[Vector2(-11,13),Vector2(-10,6),Vector2(-5,2),Vector2(5,2),Vector2(10,6),Vector2(11,13)],tint)
		"interact":
			ring(c,Vector2(-4,-6),9,tint,2.0,PI*0.85,PI*1.3)
			stroke(c,[Vector2(-6,3),Vector2(-6,-6),Vector2(-4,-8),Vector2(-2,-6),Vector2(-2,-1),Vector2(9,2),Vector2(10,6),Vector2(7,14),Vector2(-4,14),Vector2(-13,5),Vector2(-10,2),Vector2(-6,5)],tint)
		"return":
			stroke(c,[Vector2(-14,5),Vector2(-14,12),Vector2(14,12),Vector2(14,5)],tint)
			stroke(c,[Vector2(0,8),Vector2(0,-12)],tint,3)
			stroke(c,[Vector2(-12,-1),Vector2(0,-13),Vector2(12,-1)],tint,3)
		"chat":
			stroke(c,[Vector2(-14,-11),Vector2(14,-11),Vector2(14,7),Vector2(-2,7),Vector2(-10,14),Vector2(-10,7),Vector2(-14,7),Vector2(-14,-11)],tint)
			for x in [-7,0,7]: c.draw_circle(Vector2(x,-2),1.8,tint)
		"minus","plus":
			stroke(c,[Vector2(-11,0),Vector2(11,0)],tint,4)
			if key=="plus": stroke(c,[Vector2(0,-11),Vector2(0,11)],tint,4)
		"Flight":
			shape(c,[Vector2(0,-14),Vector2(14,9),Vector2(0,4),Vector2(-14,9)],tint)
		"Transform":
			for sign_x in [-1,1]:
				stroke(c,[Vector2(-13,-5)*sign_x,Vector2(10,-5)*sign_x,Vector2(4,-11)*sign_x],tint,3)
		"System","BoostSystem":
			ring(c,Vector2.ZERO,12,tint,2.2,-0.94,5.02)
			shape(c,[Vector2(2,-13),Vector2(-7,2),Vector2(0,1),Vector2(-2,13),Vector2(7,-3),Vector2(1,-2)],tint)
	c.draw_set_transform(Vector2.ZERO,0,Vector2.ONE)

static func action(c: Control, key: String, caption: String, pressed: bool) -> void:
	var center := c.size/2
	var r := minf(center.x,center.y)-3
	var accent := key in ["fire","secondary"]
	var tint := CYAN if key=="fire" else (AMBER if key=="secondary" else ICE)
	if key == "lock_priority": tint = LOCK_PRIORITY
	if key == "lock_player": tint = LOCK_PLAYER
	c.draw_circle(center,r,Color(tint,0.32) if pressed else Color("03162380"))
	ring(c,center,r,tint,3.4 if accent or pressed else 2.1)
	if accent:
		for i in 4: ring(c,center,r-6,tint,1.7,i*PI/2-0.32,0.64)
	var large := key=="fire"
	symbol(c,key,center-Vector2(0,r*0.25),r*0.81,tint)
	label(c,caption,center+Vector2(0,r*0.44),r*1.48,22 if large else (18 if accent else 15),tint)
