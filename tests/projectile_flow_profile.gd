extends SceneTree
# Launch, collide and retire real volleys. Compare signatures across builds
# before comparing headless CPU timings.
const DT := 1.0 / 60.0
const SHOT := {
	"id":"flow", "type":"shell", "damage":1.0, "damageComponents":{"shell":1.0},
	"tuning":{"speed":1200.0,"range":1500.0}, "pellets":8,
	"projectile":{"speedVariation":0.08,"spreadAngle":2.0,
		"trail":{"width":5,"lifetime":0.16,"texture":"res://assets/projectiles/MG_1.png"}},
}
func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.select_map("TRAINING")
	session.room.team_size = 8
	session.room.enemies = 7
	session.settings.particles = true
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	var shots = world.projectile_system
	if "--field-wall" in OS.get_cmdline_user_args():
		# A player-built wall outside the firing lanes must not disable batching.
		world.city.add_obstacle({"id":"flow_wall", "x":500, "y":500, "width":90, "height":30, "owner":0})
		print("PROJECTILES field-wall terrain=", shots.probe_terrain)
	world.render_rect = Rect2(1000, 500, 2600, 2000)
	var elevated := "--airborne" in OS.get_cmdline_user_args()
	var shields := "--shields" in OS.get_cmdline_user_args()
	for i in world.actors.size():
		var a = world.actors[i]
		if shields:
			a.configure(session.default_config("RGM_79_G"))
			a.facing = PI if a.team else 0
			a.visual.rotation = a.facing
		a.set_deployment_pending(false)
		a.position = Vector2(1500+a.team*960,1000+(i%8)*132)
		a.invulnerable = 0
		a.hp = 10000000
		a.shield_hp = 1000000 if shields else 0
		if elevated: a.elevation = 2.5 + i*2
	world.spatial.rebuild(world.actors)
	await physics_frame
	var failed := false
	for volleys in [8, 32, 80]:
		var spawn_us := 0
		var step_us := 0
		var peak := 0
		var checked := 0
		var trace := 0
		var retired := 0
		shots.rng.seed = 79000
		for wave in 4:
			var begin := Time.get_ticks_usec()
			for i in volleys:
				var owner = world.actors[i%8]
				shots.fire(owner, owner.position, Vector2.RIGHT, SHOT)
			spawn_us += Time.get_ticks_usec()-begin
			peak = maxi(peak, shots.active.size())
			if shots.active.size()!=volleys*8: failed=true
			for tick in 110:
				var before: int = shots.active.size()
				begin = Time.get_ticks_usec()
				shots.step(DT)
				step_us += Time.get_ticks_usec()-begin
				checked += before
				retired += before-shots.active.size()
				if tick%7 == 0 and not shots.active.is_empty():
					var p = shots.active[shots.active.size()>>1]
					if elevated: trace = hash([trace,p.elevation])
					trace = hash([trace,p.position,p.remaining,p.life,p.direction,p.age,shots.active.size(),shots.trails.size()])
			if not shots.active.is_empty() or not shots.trails.is_empty(): failed = true
			for actor in world.actors:
				trace = hash([trace,actor.hp,actor.dp])
				if shields: trace = hash([trace,actor.shield_hp])
			world.effects.clear()
		print("PROJECTILES peak=", peak, " flight_steps=",checked," retired=",retired," trace=",trace,
			" spawn_us/shot=",float(spawn_us)/maxi(1,retired)," step_us/shot=",float(step_us)/maxi(1,checked))
	world.queue_free()
	await process_frame
	await process_frame
	quit(1 if failed else 0)
