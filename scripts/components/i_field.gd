extends Node2D
## A GP03D field belongs to the hull. Interception runs only on confirmed hits.
const FX := "I_Field_2"
const LIFE := 0.86
const RADII := Vector2(398,348)
const RECT := Rect2(-RADII * 1.16, RADII * 2.32)
var actor: WarCombatActor
var capacity: float
var charge: float
var reduction: float
var piercing_reduction: float
var recovery: float
var last_pulse := -INF
var last_angle := 0.0
var age := LIFE
var registry: Array

func initialize(unit: WarCombatActor, spec: Dictionary) -> void:
	actor = unit
	var world := actor.get_parent()
	if world != null and "projectile_system" in world and world.projectile_system != null:
		registry = world.projectile_system.i_fields
		if self not in registry: registry.append(self)
	capacity = float(spec.capacity)
	reduction = clampf(float(spec.reduction),0,1)
	piercing_reduction = clampf(float(spec.piercingReduction),0,1)
	recovery = maxf(0,float(spec.get("nativeRecoverySpeed",0)))
	last_pulse = -INF
	z_index = 380
	set_charge(capacity)
	stop()

func detach() -> void:
	stop()
	registry.erase(self)

func _exit_tree() -> void:
	registry.erase(self)

# Intercept only incoming rays aimed through the normal hurt volume. The
# glow itself must not turn near misses into damage, or extend weapon range.
func intercept(origin: Vector2, axis: Vector2, travel: float, reach: float, width := 0.0) -> float:
	if charge<=0 or actor.hp<=0 or actor.invulnerable>0 or actor.awaiting_deployment: return INF
	var delta := actor.position-origin
	var along := delta.dot(axis)
	if along<=0 or along>travel+RADII.x: return INF
	var hull := sqrt(actor.hit_radius_squared)+width*.5
	var offset := delta.cross(axis)
	if absf(offset)>hull or along-sqrt(maxf(0,hull*hull-offset*offset))>reach: return INF
	var p := delta/RADII
	var ray := axis/RADII
	var projection := ray.dot(p)
	var edge := p.length_squared()-1.0
	if edge<0: return INF
	var segment := edge/(projection+sqrt(maxf(0,projection*projection-ray.length_squared()*edge)))
	return segment if segment<=travel else INF

func set_charge(value: float) -> void:
	charge = clampf(value,0,capacity)
	actor.set_defense_bars(charge / capacity,actor.armor_fraction)

func recover(delta: float) -> void:
	if charge < capacity and recovery > 0:
		set_charge(charge + recovery * delta)

func absorb(beam: float, weapon: Dictionary, towards: Vector2) -> float:
	if beam <= 0 or charge <= 0: return 0.0
	var piercing := int(weapon.get("penetrationCount",1)) > 1
	var absorbed := minf(charge,beam * (piercing_reduction if piercing else reduction))
	if absorbed <= 0: return 0.0
	set_charge(charge - absorbed)
	var world = actor.get_parent()
	if world == null or not world.has_method("asset_effect"): return absorbed
	var angle := actor.facing if towards.is_zero_approx() else towards.angle()
	# Sustained beams still deal every tick. Limit visual events independently.
	if world.elapsed-last_pulse > 0.135 or absf(angle_difference(last_angle,angle)) > 0.55:
		last_pulse = world.elapsed
		last_angle = angle
		world.asset_effect(FX,actor.position,angle,false,false,{"i_field":actor.actor_id})
	return absorbed

func pulse(angle: float) -> void:
	if actor.fog_hidden or actor.silhouette or actor.awaiting_deployment or actor.hp <= 0: return
	if material == null:
		var shader := ShaderMaterial.new()
		shader.shader = preload("res://shaders/i_field.gdshader")
		material = shader
	var axis := Vector2.from_angle(angle)
	material.set_shader_parameter("contact",(axis / RADII).normalized())
	age = 0
	_process(0)
	show()
	set_process(true)

func stop() -> void:
	hide()
	set_process(false)

func _process(delta: float) -> void:
	age += delta
	if age >= LIFE or actor.hp <= 0 or actor.fog_hidden or actor.silhouette or actor.awaiting_deployment:
		stop()
		return
	position = actor.visual.position
	material.set_shader_parameter("age",age/LIFE)

func _draw() -> void:
	draw_rect(RECT,Color.WHITE)
