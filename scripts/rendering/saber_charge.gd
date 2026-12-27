extends Node2D
## Local to the drawn saber. Particles follow the same animated spine as the edge.
const GLOW := preload("res://shaders/combat_falloff.tres")
var edge_color := Color("ff359e")
var spark_color := Color("ffbee7")

func tint_edge(color: Color) -> void:
	edge_color = Color.from_hsv(color.h,clampf(color.s,0.58,0.92),1.0)
	spark_color = edge_color.lerp(Color.WHITE,0.66)
var spine := PackedVector2Array()
var clock: float
var strength: float
var ready_age: float
@onready var session := get_node("/root/Session")

func _ready() -> void:
	var additive := CanvasItemMaterial.new()
	additive.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = additive

func update_charge(points: PackedVector2Array, now: float, state: Vector2) -> void:
	spine = points
	clock = now
	strength = state.x
	ready_age = state.y
	queue_redraw()

func _glow(point: Vector2, radius: float, alpha: float) -> void:
	var size := Vector2.ONE*radius
	draw_texture_rect(GLOW,Rect2(point-size,size*2.0),false,Color(edge_color,alpha))

func _spark(point: Vector2, tail: Vector2, width: float, alpha: float) -> void:
	var edge := tail.orthogonal().normalized()*width
	var tint := Color(spark_color,alpha)
	_glow(point,width*4.4,alpha*0.74)
	draw_primitive(PackedVector2Array([point-tail.normalized()*width,point+edge,point+tail,point-edge]),
		PackedColorArray([tint,tint,Color(edge_color,0),tint]),PackedVector2Array())

func _blade_halo() -> void:
	# A single bright pulse opens into a soft rim around the original edge.
	# Follow the same spine during the slash without growing its hit geometry.
	var flash := 1.0-smoothstep(0.0,0.16,ready_age)
	var span := spine[0].distance_to(spine[-1])
	var radius := (7.5+3.5*flash)*clampf(span/26.0,0.58,1.0)
	var tint := Color(edge_color.lerp(Color.WHITE,flash*0.71),(0.24+0.32*flash)*strength*clampf(span/42.0,0.28,1.0))
	for i in 11:
		var point := spine[roundi((spine.size()-1)*i/10.0)]
		var extent := Vector2.ONE*radius*(0.78 if i==10 else 1.0)
		draw_texture_rect(GLOW,Rect2(point-extent,extent*2.0),false,tint)

func _draw() -> void:
	if spine.size()<2: return
	var hilt := spine[0]
	if ready_age < 0:
		# A few long streaks accelerate into one point at the grip.
		_glow(hilt,7.0+8.0*strength,0.35+0.52*strength)
		if not session.settings.particles: return
		for i in 7:
			var p := fposmod(clock*(1.68+0.12*(i%4))+i*0.618,1.0)
			var ray := Vector2.from_angle(i*2.40+0.16*sin(clock+i))
			var distance := (22.0+4.0*(i%3))*(1.0-p*p)
			var alpha := smoothstep(0.0,0.35,p)*(0.48+0.5*strength)
			_spark(hilt+ray*distance,ray*(5.0+9.0*p),0.65+0.35*p,alpha)
		return
	# On reaching full charge the stored energy vents out of the hilt.
	_blade_halo()
	var flash := 1.0-smoothstep(0.0,0.27,ready_age)
	_glow(hilt,9.0+8.0*flash,(0.46+flash*0.72)*strength)
	if not session.settings.particles: return
	for i in 13:
		var seed := i*0.618034
		var p := ready_age*(2.7+fmod(seed,1.3))
		var opening := p<1.0
		if not opening: p = fposmod((p-1.0)*0.67+seed,1.0)
		var angle := sin(seed*7.3)*(1.68 if opening else 0.66)
		var ray := hilt.direction_to(spine[-1]).rotated(angle)
		var reach := (18.0+fmod(seed*17.0,22.0))*(1.0 if opening else 0.88)
		var point := hilt+ray*reach*p*(1.6-0.6*p)
		var alpha := (1.0-smoothstep(0.26,1.0,p))*strength
		_spark(point,-ray*minf(11.0,reach*p),0.85 if opening else 0.60,alpha)
