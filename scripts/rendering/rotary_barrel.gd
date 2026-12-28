extends Node2D
## Project a spinning six-tube cluster onto the exposed parts of the gun.
## The source Sprite2D still owns the shroud, shield, paint and hit testing.
const SHIELDS := ["ZN_GattlingShield_Blue.png", "ZN_GattlingShield_Brown.png",
	"ZN_GattlingShield_Blue_Damaged.png", "ZN_GattlingShield_Brown_Damaged.png"]
const DRIVE := 0.095
const COAST := 0.36
# Keep six tube crossings below 15 Hz so a 30 fps view still reads forward.
const REVOLUTIONS := 2.2
var slot: int
var shield: bool
var phase := 0.0
var speed := 0.0
var last_shot := -1.0
var last_time := -1.0
var tip: Vector2

static func supports(file: String) -> bool:
	return file == "EF_Minigun_PR.png" or file in SHIELDS

func _init(index: int, file: String):
	slot = index
	shield = file in SHIELDS
	tip = Vector2(0,-15.5) if shield else Vector2(-1,-29)
	use_parent_material = true
	hide()

func fire(now: float) -> void:
	if not visible or now-last_shot > DRIVE+COAST:
		last_time = now
		speed = 0.28
	last_shot = now
	show()
	queue_redraw()

func sample(now: float, stopped: bool) -> void:
	var age := now - last_shot
	if stopped or age >= DRIVE + COAST or age < -0.1 or not get_parent().visible:
		hide()
		return
	var dt := clampf(now-last_time,0.0,0.1)
	if dt == 0.0: return
	last_time = now
	speed = move_toward(speed, 1.0 if age < DRIVE else 0.0, dt / (0.105 if age < DRIVE else COAST))
	phase = fposmod(phase + dt * TAU * REVOLUTIONS * speed, TAU)
	queue_redraw()

# Sample the painted steel from the current sprite, including the broken
# shield variant. No texture readback or shader replacement on the unit.
func _shafts(tex: Texture2D, y: float, height: float, radius: float) -> void:
	var steel := Rect2(10,12,1,1) if shield else Rect2(10,30,1,1)
	var bed := Rect2(tip.x-radius,y,radius*2.0,height)
	draw_texture_rect_region(tex, bed, steel, Color(0.21,0.21,0.24))
	for i in 6:
		var angle := phase + TAU*i/6.0
		var z := cos(angle)
		if z <= 0.0: continue
		var x := tip.x + sin(angle) * radius * 0.84
		var w := radius * (0.17 + 0.39*z)
		var face := Rect2(x-w*0.5,y,w,height).intersection(bed)
		var light := (0.54+0.66*z)*(1.0 if shield else 1.34)
		draw_texture_rect_region(tex,face,steel,Color(light,light,light))
		draw_rect(Rect2(face.position,Vector2(face.size.x*0.39,height)),Color(0.77,0.84,0.99,0.5*z*speed))
		draw_rect(Rect2(face.position,Vector2(face.size.x,0.86)),Color(1,0.61,0.26,0.75*z*speed))
		# Offset the collar notches so the eye can track an individual tube.
		if height >= 6.0:
			var collar := face.position + Vector2(0,height*(0.24+0.19*(i%3)))
			draw_rect(Rect2(collar,Vector2(face.size.x,0.95)),Color(0.05,0.06,0.09,0.75*z))
			draw_rect(Rect2(collar+Vector2.DOWN,Vector2(face.size.x,0.48)),Color(0.83,0.9,1.0,0.55*z))

func _draw() -> void:
	var gun := get_parent() as Sprite2D
	if gun.texture == null: return
	if shield:
		_shafts(gun.texture,-12.5,7,1.75)
		_shafts(gun.texture,-3.5,4,1.75)
	else:
		_shafts(gun.texture,-23,3,2.5)
		_shafts(gun.texture,-14,15,2.5)
	# The three ports roll around the face, inside the fixed outer lip.
	for i in 3:
		var a := phase + TAU*i/3.0
		var center := tip + Vector2(1.7*sin(a),1.85+0.92*cos(a))
		draw_rect(Rect2(center-Vector2(0.68,0.48),Vector2(1.36,0.96)),Color(0.035,0.035,0.06))
		draw_line(center+Vector2(-0.52,0.50),center+Vector2(0.52,0.50),Color(0.97,0.78,0.57,0.82*speed),0.45)
