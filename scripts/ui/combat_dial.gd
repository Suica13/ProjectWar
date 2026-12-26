extends ColorRect
## Shared, seam-free backdrop. The owning Control draws labels and item art.
const ACCENT := Color("64fff0")
const ALERT := Color("ff8374")
const INK := Color("061621")

func _init():
	mouse_filter = MOUSE_FILTER_IGNORE
	show_behind_parent = true
	material = ShaderMaterial.new()
	material.shader = preload("res://shaders/weapon_dial.gdshader")

func layout(center: Vector2, radius: float, step: float, bearing: Vector2, accent: Color):
	size = Vector2.ONE * radius * 2.0
	position = center - size * 0.5
	material.set_shader_parameter("focus_dir",bearing)
	material.set_shader_parameter("sector_limit",cos(minf(PI,step*0.7)))
	material.set_shader_parameter("accent",accent)

static func pointer(canvas: Control, center: Vector2, radius: float, angle: float, step: float, tint: Color):
	var direction := Vector2.from_angle(angle)
	var span := minf(0.56,step*0.38)
	canvas.draw_arc(center,radius*0.986,angle-span,angle+span,48,tint,3,true)
	var tip := center+direction*(radius+2)
	var edge := center+direction*(radius+10)
	var side := direction.orthogonal()*8
	canvas.draw_colored_polygon(PackedVector2Array([tip,edge+side,edge-side]),tint)

static func label(canvas: Control, at: Vector2, text: String, width: float, px: int, tint: Color):
	var font := canvas.get_theme_default_font()
	while px>10 and font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:
		px-=1
	var start := (at+Vector2(-width/2,(font.get_ascent(px)-font.get_descent(px))/2)).round()
	canvas.draw_string_outline(font,start,text,HORIZONTAL_ALIGNMENT_CENTER,width,px,3,INK)
	canvas.draw_string(font,start,text,HORIZONTAL_ALIGNMENT_CENTER,width,px,tint)

static func title(canvas: Control, at: Vector2, text: String, tint: Color):
	var width := clampf(canvas.get_theme_default_font().get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,18).x+54,160,460)
	var slab := PackedVector2Array([at+Vector2(-width/2,-16),at+Vector2(width/2,-16),at+Vector2(width/2-12,16),at+Vector2(-width/2+12,16)])
	canvas.draw_colored_polygon(slab,Color("061621dc"))
	canvas.draw_line(slab[0],slab[1],tint,2,true)
	label(canvas,at,text,width-24,18,Color.WHITE)
