extends Node2D
# Short pulses use the automatic weapon clock. Only the authority alters HP.
const ID := "Pilot_Welder"
const REPAIR_PER_SECOND := 1000.0
const DAMAGE_PER_SECOND := 100.0
const REACH := 24.0
const PERIOD := 0.1
var life := 0.0
var contact := -1.0
var clock := 0.0
var driver: WarCombatActor
var flame := MultiMeshInstance2D.new()

func _ready() -> void:
	# Reuse the thruster's soft gas falloff, with the nozzle anchored at the tool tip.
	var quad := QuadMesh.new()
	quad.size = Vector2(42,36)
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_2D
	mesh.use_custom_data = true
	mesh.mesh = quad
	mesh.instance_count = 1
	mesh.set_instance_transform_2d(0, Transform2D(PI, Vector2(15,0)))
	flame.multimesh = mesh
	var shader := ShaderMaterial.new()
	shader.shader = preload("res://shaders/propulsion_jet.gdshader")
	flame.material = shader
	add_child(flame)
	set_process(false)

static func pulse(world, actor: WarCombatActor) -> void:
	if not actor.on_foot() or actor.weapon_data().id != ID or actor.hp <= 0 or actor.awaiting_deployment or actor.stun_remaining > 0 or actor.exit_remaining > 0: return
	var origin := actor.shot_origin(ID)
	var axis := Vector2.from_angle(actor.facing)
	var nearest := REACH
	var victim: WarCombatActor
	for unit in world.spatial.nearby(origin, REACH + 42.0):
		if unit == actor or unit.hp <= 0 or unit.exploded or unit.awaiting_deployment or unit.entry_remaining > 0: continue
		if not actor.UnitEnvironment.melee_contact(actor,unit): continue
		var offset: Vector2 = unit.position - origin
		var along := offset.dot(axis)
		var radius_sq: float = unit.hit_radius_squared
		var across := offset.cross(axis)
		if along < 0.0 or across * across > radius_sq: continue
		var distance := maxf(0.0, along - sqrt(radius_sq - across * across))
		if distance > nearest or not world.line_clear(actor.position, origin + axis * distance): continue
		victim = unit
		nearest = distance
	actor.invulnerable = 0
	if world.is_authority and victim != null:
		if victim.team == actor.team:
			victim.hp = minf(victim.attributes.hp, victim.hp + PERIOD * REPAIR_PER_SECOND)
		else:
			victim.apply_weapon_hit({"id":ID,"name":"焊枪","type":"welder","category":"repair","trueDamage":DAMAGE_PER_SECOND*PERIOD,"areaDamage":true},origin,actor)
	var hit := nearest if victim != null else -1.0
	present(world,actor,hit)
	if world.network != null and world.is_authority:
		world.combat_event.emit(actor,"networkShot",{"weld":hit})

static func present(world, actor: WarCombatActor, hit: float) -> void:
	if world.headless_worker or not actor.on_foot() or actor.weapon_data().id != ID: return
	GameAudio.play_at(actor.weapon_data().sound,actor.position,world.player.position,"Sfx",1.0,actor==world.player)
	var fx = actor.get_node_or_null("WelderFX")
	if fx == null:
		fx = new()
		fx.name = "WelderFX"
		fx.driver = actor
		fx.z_index = 4
		actor.add_child(fx)
	fx.contact = hit
	fx.life = PERIOD + 0.035
	fx.show()
	fx.set_process(true)

func _process(delta: float) -> void:
	life -= delta
	clock += delta
	if life <= 0 or driver.hp <= 0 or not driver.on_foot() or driver.weapon_data().id != ID:
		hide()
		set_process(false)
		return
	position = driver.visual.muzzle_position(driver.slot) - driver.position - Vector2.DOWN * driver.elevation
	rotation = driver.facing
	var reach := 10.0 if contact < 0 else clampf(contact+2.5,4,REACH)
	flame.scale = Vector2(reach/23.5, 0.76)
	flame.multimesh.set_instance_custom_data(0,Color(0,1.0+0.06*sin(clock*40),0.95,0.045*sin(clock*29)))
	queue_redraw()

func _draw() -> void:
	if contact < 0: return
	var end := Vector2(contact,0)
	for i in 6:
		var t := fposmod(clock*8.0+i*0.39,1.0)
		var ray := Vector2.from_angle(i*2.4 + floorf(clock*8.0+i*0.39)*1.6)
		var start := end + ray*t*(4.0+i)
		draw_line(start,start+ray*2.1,Color(0.35,0.83,1.0,1.0-t),1.1,true)
