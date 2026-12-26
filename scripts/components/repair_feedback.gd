extends Node2D
## Short, local metal chips at the wrench contact. Triggered once per confirmed stroke.
const SOUNDS := ["res://assets/sounds/ToolTap_1.wav","res://assets/sounds/ToolTap_2.wav"]
const LIFE := 0.19
var taps := []

func _ready():
	z_index = 45
	set_process(false)

func reset():
	taps.clear()
	set_process(false)
	queue_redraw()

func play(point:Vector2, angle:float, alternate:bool, listener:Vector2):
	GameAudio.play_at(SOUNDS[int(alternate)],point,listener,"Sfx",0.8)
	taps.append({"at":point,"age":0.0,"angle":angle+(-0.3 if alternate else 0.3)})
	set_process(true)
	queue_redraw()

func _process(delta):
	for i in range(taps.size()-1,-1,-1):
		taps[i].age += delta
		if taps[i].age >= LIFE: taps.remove_at(i)
	queue_redraw()
	if taps.is_empty(): set_process(false)

func _draw():
	for tap in taps:
		var t:float = tap.age/LIFE
		var center:Vector2 = tap.at
		if t < 0.35:
			draw_circle(center,5.0*(1-t),Color(0.53,0.88,1,0.42))
			draw_circle(center,2.6,Color.WHITE)
		for i in 6:
			var ray := Vector2.from_angle(tap.angle+TAU*i/6.0)
			var tip := center+ray*(3.0+(12.0+5.0*(i%3))*t)+Vector2.DOWN*6*t*t
			var ink := Color("ffda89") if i%3==0 else Color("a4eaff")
			ink.a = 1.0-t*t
			draw_line(tip-ray*(1.5+4.5*(1-t)),tip,ink,1.8)
