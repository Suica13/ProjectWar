extends SceneTree
const Resources = preload("res://scripts/core/unit_resources.gd")
var failures := 0
func _initialize(): call_deferred("run")
func check(ok, title):
 print("PASS: " if ok else "FAIL: ", title)
 if not ok: failures += 1
func run():
 var session = root.get_node("Session")
 session.reset_formation(); session.create_room(); session.room.team_size = 1; session.room.enemies = 1; session.settings.particles = true
 var world = load("res://scripts/battle_world.gd").new(); root.add_child(world); world.set_physics_process(false)
 var actor = world.player
 actor.configure(session.default_config("RGM_79")); actor.presentation_active = true; actor.in_space = false; actor.over_water = false; actor.elevation = 1
 actor.boosting = true; actor.visual.boosting = true; actor.visual.moving = true; actor.velocity = Vector2(100, 0)
 check(actor.model.unit.layers.all(func(layer): return not str(layer.name).contains("Boost")), "no legacy flame sprite layers")
 check(not actor.model.has("exhausts"), "unused imported mount copy removed")
 var fx = world.propulsion_fx
 fx.step(0.04); fx.jet_tick = -1; fx._process(0)
 check(fx.jet_batch.visible_instance_count > 0, "shader jets render without legacy sprites")
 check(not fx.trails.is_empty(), "mounted trails still emit")
 var original = fx._outlets(actor)
 var mounts = fx.mounts(actor)
 check(original.size() == mounts.size() and not original.is_empty(), "compiled jets match authored mounts")
 for i in mounts.size():
  var point: Vector2 = Vector2(mounts[i].y,mounts[i].x) * fx.outlet_scale(actor)
  check((original[i].jet * Vector2(15,0)).is_equal_approx(point), "quad origin stays on the moving nozzle")
 var platform = actor.sfs_unit
 actor.sfs_unit = {"id":"test_platform","vehicleController":{"exhausts":[{"x":2,"y":-30,"size":1.5}]}}
 var mounted = fx._outlets(actor)
 check(mounted.size() == 1 and mounted[0].point == Vector2(-30,2) and mounted[0].width == 1.5, "mounted SFS uses platform offsets at full scale")
 actor.sfs_unit = platform
 check(is_same(fx._outlets(actor),original), "dismount restores the cached hull without rebuilding")
 var flow = fx.exhausts[actor.actor_id]
 flow.update(10.0, actor.position, Vector2.RIGHT, Vector2.RIGHT*400)
 check(is_zero_approx(flow.bend), "straight flight has a stable exhaust")
 flow.update(10.02, actor.position, Vector2.DOWN, Vector2.RIGHT*400)
 check(flow.bend > 0.5, "turning trails retain the previous heading")
 flow.update(11.0, actor.position, Vector2.DOWN, Vector2.DOWN*400)
 check(is_zero_approx(flow.bend), "old trails reset after a gap")
 fx.burst(actor, "landing", 89)
 check(not fx.bursts.is_empty() and fx.bursts.back().count == 24, "geometric landing particles still emit")
 var first: Dictionary = fx.bursts.front()
 check(first.gpu_count == 24, "full burst writes only active sparks")
 for i in range(fx.MAX_BURSTS): fx.burst(actor, "landing", 0)
 var newest: Dictionary = fx.bursts.back()
 fx.retire_particle(first)
 check(newest.gpu_slot == first.gpu_slot and newest.gpu_count == 8, "short burst reuses full burst slot")
 check(fx.slot_generations[newest.gpu_slot] == newest.gpu_generation, "stale retirement cannot invalidate a reused burst")
 if DisplayServer.get_name() != "headless":
  check(fx.batch.get_instance_color(newest.gpu_slot).a > 0 and fx.batch.get_instance_color(newest.gpu_slot+8).a == 0, "no stale spark or stale retirement at wrap")
 for i in range(fx.LIMIT+1):
  fx.submit_trail(Vector2.ONE, Vector2.ZERO, Vector2.ZERO, 1.0, Color.WHITE, 1.0)
 check(fx.trails.size() == fx.LIMIT, "trail expiry queue remains bounded after wrap")
 actor.boosting = false
 fx.step(1.1); fx._process(0)
 check(fx.trails.is_empty() and fx.batch.visible_instance_count == 0, "all particles retire after wrap")
 actor.boosting = true
 session.settings.particles = false; fx.step(0.04); fx.jet_tick = -1; fx._process(0)
 check(fx.jet_batch.visible_instance_count > 0 and fx.trails.is_empty(), "particle toggle preserves main jet")
 check(root.get_node("Catalog").effects.has("Boost_Start"), "live ignition effect retained")
 var fixture = {"variants": [{"unit": {"layers": [{"name": "BoostLoop", "texture": "old.png"}, {"name": "Body", "texture": "body.png"}], "materials": {"textures": {"old.png": "old", "body.png": "body"}}, "vehicleController": {"exhausts": [{"x": 4, "y": -8}]}}, "weapons": [], "exhausts": [1]}]}
 var groups = [{"variants": [{"layers": ["RX_77_2_Cannon"]}, {"layers": ["RX_77_2_SML"]}]}]
 fixture.variants[0].loadout = {"groups": groups.duplicate(true)}
 fixture = Resources.resolve(Resources.pack(fixture))
 check(fixture.variants[0].loadout.groups == groups, "save and reload preserve equipment layer references")
 var unit = fixture.variants[0].unit
 check(unit.layers.size() == 1 and not unit.materials.textures.has("old.png") and unit.vehicleController.exhausts.size() == 1, "editor cleanup preserves current vehicle mount settings")
 for other in world.actors:
  if other != actor: other.presentation_active = false
 session.settings.particles = true
 actor.boosting = false; actor.visual.boosting = false
 fx.jet_tick = -1; fx._process(0)
 check(fx.jet_batch.visible_instance_count == 0, "healthy ground walking has no cruise flame")
 actor.parts.break_part(actor, "leftLeg")
 fx.step(0.04); fx.jet_tick = -1; fx._process(0)
 check(actor.parts.boost_pose and fx.jet_batch.visible_instance_count > 0 and not fx.trails.is_empty() and not actor.boosting, "broken leg movement emits cruise jets and trails without boost")
 actor.visual.moving = false; actor.velocity = Vector2.ZERO
 fx.step(1.1); fx.jet_tick = -1; fx._process(0)
 check(fx.jet_batch.visible_instance_count == 0 and fx.trails.is_empty(), "broken leg jets stop at rest")
 world.queue_free(); await process_frame
 print("PROPULSION RESOURCES failures=", failures); quit(failures)
