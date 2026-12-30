extends SceneTree
## Exercise the same renderer used for predicted shots and remote snapshots.
const Interest = preload("res://scripts/network/battle_interest.gd")
const Codec = preload("res://scripts/network/battle_codec.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failures += 1

func run() -> void:
	create_timer(30).timeout.connect(func(): quit(99))
	var BeamBatch = load("res://scripts/components/beam_batch.gd")
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	session.settings.particles = true
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	var actor = world.player
	actor.configure(session.default_config("RX_78_2"))
	var slot: int = actor.weapon_ids.find("EF_RX_78_2_BR")
	var weapon: Dictionary = actor.weapon_data(slot)
	var shots = world.projectile_system
	var point: Vector2 = world.camera.position
	world.render_rect = Rect2(point - Vector2(500, 500), Vector2(1000, 1000))
	shots.fire(actor, point, Vector2.RIGHT, weapon)
	var local = shots.active[0]
	var tint: Color = local.bolt_tint
	check(tint.is_equal_approx(Color("ff78c7")), "rifle inherits authored beam tint")
	check(local.trail_style == -1, "no legacy beam segments")
	var effect: Dictionary = world.effects.back()
	var expected := point - Vector2(0, actor.elevation)
	var mount: Dictionary = weapon.muzzle.get("mounts", [weapon.muzzle])[0]
	check(weapon.get("calibratedMuzzle",false) and mount.point.y==-24,"RX-78 rifle supplies its own tip")
	check(local.bolt_origin.is_equal_approx(expected) and effect.position.is_equal_approx(expected), "flash and pulse share corrected barrel tip")
	check(local.start == point and local.position == point, "visual offset leaves collision start unchanged")
	check(BeamBatch.muzzle_tip(Vector2.ZERO, PI / 2, "EF_BeamGun").is_equal_approx(Vector2(0, 26.65)), "gun correction rotates with barrel")
	check(BeamBatch.muzzle_tip(point, PI, "EF_RX_77_2_BR") == point, "aligned muzzle remains unchanged")
	check(local.bolt_rifle and local.bolt_scale.is_equal_approx(Vector2(1.72, 0.75)), "rifle is longer and narrower")
	var snapshot := {
		"phase": "playing", "actors": [], "render_weapons": {8: weapon},
		"shots": [[0, weapon.id, point, Vector2.RIGHT, local.speed, 0, local.life, 1, false, Vector2.ZERO, 1, 8, {"bolt_origin": local.bolt_origin}]],
		"events": [["effect", effect.asset, point, 0, 0, effect.attachment]]
	}
	var interest := Interest.new()
	interest.view(2, world.render_rect)
	var remote := Codec.unpack(Codec.pack(interest.select(snapshot, 2, false)))
	check(remote.events[0][5].bolt_tint.is_equal_approx(tint), "remote muzzle tint")
	shots.restore_snapshot({"weapon": remote.render_weapons[8], "position": point + Vector2(45, 0),
		"start": point, "direction": local.direction, "id": weapon.id, "life": 1, "age": 0.02, "bolt_origin": remote.shots[0][12].bolt_origin})
	check(shots.active[1].bolt_origin == local.bolt_origin and shots.active[1].bolt_rifle, "remote pulse retains barrel origin despite spread")
	check(shots.active[1].bolt_tint.is_equal_approx(tint), "remote projectile tint")
	check(BeamBatch.bolt_color({"category": "machine_gun", "projectile": weapon.projectile}).a == 0, "other categories retain sprites")
	check(BeamBatch.bolt_color({"category": "beam_gun", "projectile": {"texture": "res://assets/projectiles/MG_1.png"}}).a == 0, "custom textures retain sprites")
	check(BeamBatch.bolt_color({"category": "beam_gun", "projectile": {"texture": "res://assets/projectiles/Beam_1_Yellow.png"}}).is_equal_approx(Color("ffe16b")), "yellow gun without trail")
	var blue := {"category": "cannon", "projectile": {"texture": "res://assets/projectiles/Beam_2_Blue.png"}}
	check(BeamBatch.bolt_color(blue).is_equal_approx(Color("55ccff")), "blue cannon uses beam presentation")
	var green: Dictionary = weapon.duplicate(true)
	green.hitEffect = "Beam_Hit_2_Green"
	check(BeamBatch.bolt_color(green).is_equal_approx(Color("60ff97")), "green impact overrides stock pink")
	var victim = world.actors[1]
	local.position = point + Vector2(550, 0)
	local.age = 0.24
	var pierce := weapon.duplicate(true)
	pierce.penetrationCount = 2
	shots.play_impact(local, pierce, victim)
	check(not world.effects.back().attachment.stop, "piercing sparks do not collapse the beam")
	local.shield_hit = true
	shots.play_impact(local, pierce, victim)
	var end_fx: Dictionary = Codec.unpack(Codec.pack(world.effects.back().attachment))
	check(end_fx.get("rifle_impact", false), "rifle impact profile survives network serialization")
	var gun := pierce.duplicate(true)
	gun.category = "beam_gun"
	shots.play_impact(local, gun, victim)
	check(not world.effects.back().attachment.has("rifle_impact"), "same beam texture on beam gun keeps original impact")
	check(end_fx.stop and end_fx.contact and end_fx.beam_end == local.bolt_origin, "shield stops beam at contact")
	check(is_equal_approx(end_fx.drain, 198.0 * 1.72 / local.speed), "drain follows length and speed")
	local.position = point + Vector2(55, 0)
	shots.play_impact(local, weapon, victim)
	check(world.effects.back().attachment.drain < end_fx.drain, "point blank beam only drains the portion fired")
	if DisplayServer.get_name() != "headless":
		var view := SubViewport.new()
		view.size = Vector2i(360, 120)
		view.world_2d = World2D.new()
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		view.transparent_bg = true
		root.add_child(view)
		var layer = BeamBatch.new()
		view.add_child(layer)
		for detailed in [true, false]:
			layer.begin(4)
			var gun_scale := Vector2(1, 0.75)
			layer.bolt(Vector2(280, 15), Vector2(0, 15), 0.22, gun_scale, tint, detailed, 1800.0)
			layer.bolt(Vector2(280, 45), Vector2(245, 45), 0.02, gun_scale, tint, detailed, 1800.0)
			layer.bolt(Vector2(280, 75), Vector2(20, 75), 0.12, local.bolt_scale, tint, detailed, 2250.0)
			layer.bolt(Vector2(280, 105), Vector2(20, 105), 0.12, gun_scale, tint, detailed, 1800.0)
			layer.finish()
			await process_frame
			await RenderingServer.frame_post_draw
			var image := view.get_texture().get_image()
			check(image.get_pixel(265, 15).r > 0.7, "lit head with particles %s" % detailed)
			check(image.get_pixel(110, 15).r > 0.65, "detached beam keeps its full length")
			check(image.get_pixel(230, 45).r < 0.1, "no wake behind origin")
			check(image.get_pixel(300, 15).r < 0.1, "no beam beyond tip")
			check(image.get_pixel(32, 75).r > 0.7 and image.get_pixel(32, 105).r < 0.65, "rifle still connected after gun releases")
			var trail := image.get_pixel(42, 15).r
			check(trail > 0.04 and trail < 0.8 if detailed else trail < 0.01, "faint wake respects particle setting")
		var target := Vector2(306, 60)
		var start := Vector2(8, 60)
		for elapsed in [0.0, 0.05, 0.09, 0.20]:
			layer.begin(1)
			layer.bolt(target, start, 0.2 + elapsed, Vector2(1, 0.75), tint, true, 1800.0, elapsed)
			layer.finish()
			await process_frame
			await RenderingServer.frame_post_draw
			var frame := view.get_texture().get_image()
			if elapsed < 0.11:
				check(frame.get_pixel(291, 60).r > 0.8 and frame.get_pixel(311, 60).r < 0.01, "head stops at target")
				check((frame.get_pixel(148, 60).r > 0.85) == (elapsed == 0.0), "tail advances during impact")
			else:
				check(layer.count == 0, "tail and wake have both dissipated")
		# Keep both the visible light and alpha inside the flare, even on a
		# transparent preview or with a rotated small muzzle.
		view.size = Vector2i(490, 210)
		layer.begin(2)
		layer.flash(Vector2(130, 105), 0, 0.0, tint, false, true)
		layer.flash(Vector2(370, 105), PI / 2, 0.0, tint, true, false)
		layer.finish()
		await process_frame
		await RenderingServer.frame_post_draw
		var flares := view.get_texture().get_image()
		for corner in [Vector2i(12, 15), Vector2i(248, 195), Vector2i(430, 180)]:
			var pixel := flares.get_pixelv(corner)
			check(pixel.a == 0.0 and pixel.r == 0.0, "no rectangular spill at %s" % corner)
		check(flares.get_pixel(175, 136).r > 0.0, "muzzle light reaches the surroundings")
		check(flares.get_pixel(130, 105).r > 0.9 and flares.get_pixel(370, 105).r > 0.9, "hot muzzle cores remain visible")
		# Sample the lit ground outside the 18 px half-height of the additive quad.
		var ground := ColorRect.new()
		ground.size = view.size
		ground.color = Color(0.48, 0.48, 0.48)
		ground.z_index = -1
		view.add_child(ground)
		layer.set_darkness(1.0, 1)
		for drain in [0.0, 0.075]:
			layer.begin(1)
			layer.bolt(Vector2(420,105), Vector2(0,105), 0.3, Vector2(1.72,0.75), tint, true, 2200, drain)
			layer.finish()
			await process_frame
			await RenderingServer.frame_post_draw
			var spill := view.get_texture().get_image()
			var unlit := spill.get_pixel(245,190).r
			var rear := spill.get_pixel(130,130).r - unlit
			var front := spill.get_pixel(370,130).r - unlit
			check(layer.lights_used == 1 and front > 0.02, "light reaches the front of the beam")
			check(rear > 0.02 if drain == 0.0 else absf(rear) < 0.01, "light follows the retracting tail")
		layer.begin(1)
		layer.bolt(Vector2(160,180), Vector2(30,50), 0.2, Vector2.ONE, tint, false, 1800)
		# Light selection is finalized with the rest of the MultiMesh batch.
		layer.finish()
		var lamp = layer.lights[0]
		check(lamp.transform.x.normalized().is_equal_approx(Vector2.ONE.normalized()), "light follows shot direction")
		layer.begin(1)
		layer.bolt(Vector2(160,180), Vector2(30,50), 0.2, Vector2.ONE, tint, false, 1800)
		layer.cast_glow(target, tint, 64, 2.0)
		layer.cast_glow(Vector2.ZERO, tint, 64, 0.25)
		layer.finish()
		check(lamp.visible and layer.lights_used == 1 and is_equal_approx(lamp.energy, 2.0 * tint.a), "strongest glow wins the frame")
		check(lamp.texture == BeamBatch.ROUND_LIGHT and lamp.transform.is_equal_approx(Transform2D(0, target)), "reuse restores round light")
		layer.begin(0)
		layer.finish()
		check(layer.batch.visible_instance_count == 0 and not lamp.visible, "last shot clears")
	print("BEAM ARC failures=", failures)
	quit(1 if failures else 0)
