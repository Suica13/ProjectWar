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
 fx.burst(actor, "landing", 89)
 check(not fx.bursts.is_empty() and fx.bursts.back().count == 24, "geometric landing particles still emit")
 session.settings.particles = false; fx.step(0.04); fx.jet_tick = -1; fx._process(0)
 check(fx.jet_batch.visible_instance_count > 0 and fx.trails.is_empty(), "particle toggle preserves main jet")
 check(root.get_node("Catalog").effects.has("Boost_Start"), "live ignition effect retained")
 var fixture = {"variants": [{"unit": {"layers": [{"name": "BoostLoop", "texture": "old.png"}, {"name": "Body", "texture": "body.png"}], "materials": {"textures": {"old.png": "old", "body.png": "body"}}, "vehicleController": {"exhausts": [{"x": 4, "y": -8}]}}, "weapons": [], "exhausts": [1]}]}
 Resources.clean_propulsion(fixture)
 var unit = fixture.variants[0].unit
 check(unit.layers.size() == 1 and not unit.materials.textures.has("old.png") and unit.vehicleController.exhausts.size() == 1, "editor cleanup preserves current vehicle mount settings")
 world.queue_free(); await process_frame
 print("PROPULSION RESOURCES failures=", failures); quit(failures)
