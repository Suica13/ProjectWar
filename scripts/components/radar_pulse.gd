extends Node2D
## One local sweep per authoritative radar scan. Radius is purely visual.
const Plans := preload("res://scripts/maps/field_structures.gd")
const SWEEP := preload("res://shaders/radar_scan.gdshader")
const DURATION := 1.5
const SOUND := "res://assets/sounds/Detect_1.ogg"
const PERIOD := 3.0
var sweep := ShaderMaterial.new()
var world
var site: Dictionary
var last_cycle := -1

static func cycle(now:float, start:float) -> int:
	return floori((now-start+0.001)/PERIOD)

func _init(battle, radar:Dictionary):
	world = battle
	site = radar
	name = "RadarPulse"
	visible = false
	position = Plans.radar_base_offset()
	z_as_relative = false
	z_index = 4
	sweep.shader = SWEEP
	material = sweep

func _process(_delta:float):
	if world.suspended: return
	var now:float = world.elapsed
	var index := cycle(now, site.scan_start)
	var age:float = maxf(0,now-site.scan_start-index*PERIOD)
	if (world.ended or index < 0 or age >= DURATION or site.hp <= 0 or not site.online
			or world.strategic != null and world.strategic.jammed(site.body.position)):
		visible = false
		return
	if last_cycle != index:
		last_cycle = index
		GameAudio.play_at(SOUND,site.body.position,world.player.position,"Sfx",0.52)
	visible = true
	sweep.set_shader_parameter("phase",age / DURATION)

func _draw():
	draw_rect(Rect2(-146,-146,292,292),Color.WHITE)
