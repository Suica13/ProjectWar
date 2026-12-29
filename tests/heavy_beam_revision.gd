extends SceneTree
## Real weapon mounts, queued release, presentation snapshots and burst pixels.
const Codec = preload("res://scripts/network/battle_codec.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failures += 1

func run() -> void:
	create_timer(35).timeout.connect(func(): quit(99))
	var Beam = load("res://scripts/components/beam_batch.gd")
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.ai_enabled = false
	var actor = world.player
	var shots = world.projectile_system
	var point: Vector2 = world.camera.position
	var layer = Beam.new()
	root.add_child(layer)
	actor.configure(session.default_config("RGM_79", "bazooka"))
	actor.position = point
	var rocket: Dictionary = actor.weapon_data(actor.slot)
	check(rocket.id == "EF_HypeBazooka" and Beam.shell_profile(rocket) == Beam.ROCKET, "physical bazooka has its own profile")
	shots.fire(actor, actor.visual.muzzle_position(actor.slot), Vector2.RIGHT, rocket)
	var muzzle: Dictionary = world.effects.back()
	check(muzzle.attachment.get("shell_flash") == Beam.ROCKET, "rocket muzzle profile")
	check(muzzle.pulse.bounds.has_point(muzzle.position), "cached flash includes nozzle")
	var pooled := {"position":point, "angle":0.8, "duration":0.6, "attachment":{"shell_hit":2,"blast_size":120}}
	Beam.prepare_pulse(pooled)
	var pulse = pooled.pulse
	check(pulse.bounds.has_point(point + Vector2(119,0)), "rotated blast bounds preserve visible edge")
	pooled.attachment = {"shield_block":true}
	Beam.prepare_pulse(pooled)
	check(pulse.kind == 0, "pooled shield contact discards old blast")
	for medium in [2, 0, 1]:
		pooled.attachment = {"destruction":medium}
		pooled.duration = world.combat_fx.duration(Beam.DEATH_ASSETS[medium])
		Beam.prepare_pulse(pooled)
		var frames := 14 if medium == 1 else 10
		check(pooled.pulse == pulse and pulse.profile == medium and is_equal_approx(pulse.seconds, frames / 9.0), "reused pulse uses authored frame count and medium")
		layer.begin(1)
		layer.submit_pulse(pulse, 1.5 / 9.0, false)
		layer.finish()
		check(layer.bursts.visible_instance_count == 1 and layer.count == 0, "one sprite replaces procedural unit explosion")
		var animated: Color = layer.bursts.get_instance_custom_data(0)
		check(is_equal_approx(animated.r, 1.5) and animated.g == medium and animated.b == frames, "fractional sheet frame and correct medium")
		layer.begin(1)
		layer.submit_pulse(pulse, pulse.seconds, true)
		layer.finish()
		check(layer.bursts.visible_instance_count == 0, "destruction expires without looping to ignition")
	check(muzzle.position.distance_to(actor.visual.sprites.EF_HypeBazooka.to_global(Vector2(-0.5, -33))) < 0.1, "rocket light starts at barrel edge")
	var projectile = shots.active.back()
	check(rocket.projectile.forwardOffset == 0 and is_equal_approx(projectile.exhaust_offset, 11.96), "rocket motor follows texture tail at calibrated muzzle")
	check(shots.ROCKET_TRAIL.width > rocket.projectile.trail.width and shots.ROCKET_TRAIL.lifetime > rocket.projectile.trail.lifetime, "rocket smoke is wider and persists")
	shots.restore_snapshot({"weapon":{"category":"bazooka","projectile":rocket.projectile}, "id":rocket.id,
		"position":point,"direction":Vector2.RIGHT,"life":1.0,"age":0.1})
	check(shots.active.back().exhaust_offset == projectile.exhaust_offset, "reduced remote rocket retains exhaust")
	check(shots.active.back().trail_data == shots.ROCKET_TRAIL and shots.active.back().trail_style == projectile.trail_style, "same cached smoke style locally and remotely")
	shots.active.pop_back()
	projectile.shield_hit = true
	shots.play_impact(projectile, rocket, world.actors[1])
	var impact: Dictionary = Codec.unpack(Codec.pack(world.effects.back().attachment))
	check(impact.get("shell_hit") == Beam.ROCKET and impact.get("shield_block", false), "rocket detonation and shield together")
	layer.begin(4)
	layer.shell(point, 0, 0, muzzle.attachment, true)
	layer.shell(point, 0, 0, {"shell_flash": 2}, true)
	layer.shell(point, 0, 0, impact, true)
	check(layer.batch.get_instance_transform_2d(1).x.length() < 0.65 * layer.batch.get_instance_transform_2d(2).x.length(), "compact rocket flash")
	var rocket_radius := preload("res://scripts/core/weapon_distances.gd").outer(rocket)
	check(is_equal_approx(layer.batch.get_instance_transform_2d(3).x.length(), 2 * rocket_radius), "shockwave stops at damage radius")
	check(Beam.shell_duration(muzzle.attachment) >= 0.24 and Beam.shell_duration({"shell_flash": 1}) >= 0.15, "readable rocket and MG muzzle duration")
	for profile in [2,3,Beam.MORTAR_FLASH]:
		var launch := {"shell_flash":profile}
		var age: float = Beam.CANNON_FLASH_SECONDS+0.02
		layer.begin(1)
		layer.shell(point,0,age,launch,true)
		check(layer.count==1, "cannon exhaust outlasts the flame")
		layer.begin(1)
		layer.shell(point,0,age,launch,false)
		check(layer.count==0, "no empty smoke pass on low detail")
		layer.shell(point,0,Beam.shell_duration(launch),launch,true)
		check(layer.count==0, "cannon exhaust expires")
	layer.finish()
	check(is_equal_approx(Beam.shell_duration(impact), Beam.BLAST_SECONDS * 1.25), "rocket explosion linger")
	check(Beam.small_muzzle({"template": "head_vulcan_burst"}, "MG_Fire_1") and not Beam.small_muzzle({"template": "machine_gun_auto"}, "MG_Fire_1"), "vulcan flash differs from rifle calibre")
	check(Beam.BLOCK_SECONDS <= 0.16, "shield flash is transient")
	actor.configure(session.default_config("RX_79_G", "missile_launcher"))
	var missile: Dictionary = actor.weapon_data(actor.slot)
	check(Beam.shell_profile(missile) == Beam.MISSILE, "separate missile launch profile")
	var start: Vector2 = actor.visual.muzzle_position(actor.slot) - Vector2(0, actor.elevation)
	var launcher = actor.visual.sprites[actor.visual.muzzle_layer(missile, missile.muzzle)]
	var edge_y: float = launcher.get_rect().position.y + launcher.texture.get_image().get_used_rect().position.y
	check(absf(launcher.to_local(start).y - edge_y) < 0.01, "missile starts at the tube opening")
	layer.begin(1)
	layer.shell(start, 0, 0, {"shell_flash": Beam.MISSILE}, true)
	check(layer.batch.get_instance_transform_2d(0).x.length() < 100, "compact missile flash")
	for spec in [
		["MS_05SP", "kit_2", "ZN_LongRangeBeamSniperRifle"],
		["RGM_79_G_SP", "kit_2", "EF_LongRangeBeamSniperRifle"],
		["EMS_10_1", "kit_2", "ZN_135mmAntiShipSniper"],
		["MS_10", "kit_1", "ZN_BeamBazooka"],
		["MS_09R", "kit_0", "ZN_BeamBazooka"],
		["MS_09R_CharCustom", "kit_2", "ZN_BeamBazooka"],
		["RX_77_2", "kit_2", "EF_RX_77_2_BR"],
	]:
		session.unit_experience[spec[0]] = 16000
		actor.configure(session.default_config(spec[0], spec[1]))
		actor.position = point
		var slot := -1
		for index in actor.model.main_slots:
			if actor.weapon_data(index).id == spec[2]: slot = index
		check(slot >= 0, "equipped %s" % spec[2])
		if slot < 0: continue
		actor.slot = slot
		actor.visual.weapon_slot = slot
		var weapon: Dictionary = actor.weapon_data(slot)
		var mount: Dictionary = weapon.muzzle.mounts[0]
		for scoped in [false, true]:
			actor.order_scoped = scoped
			actor.facing = 0.85 if scoped else -0.6
			actor.visual.play_attack(weapon.clip)
			actor.visual.attack_time = 0.12
			var tip: Vector2 = actor.visual.muzzle_position(slot) - Vector2(0, actor.elevation)
			var sprite = actor.visual.sprites[actor.visual.muzzle_layer(weapon, mount)]
			var im: Image = sprite.texture.get_image()
			var y := im.get_used_rect().position.y
			var first := im.get_width()
			var last := 0
			for x in im.get_width():
				if im.get_pixel(x, y).a > 0:
					first = mini(first, x)
					last = maxi(last, x)
			var edge: Vector2 = sprite.to_global(sprite.get_rect().position + Vector2((first + last + 1) * 0.5, y))
			check(tip.distance_to(edge) < 0.1, "%s barrel edge scoped=%s" % [spec[2], scoped])
		actor.order_scoped = false
		if spec[0] == "MS_09R":
			var origin: Vector2 = actor.visual.muzzle_position(slot)
			shots.fire(actor,origin,Vector2.RIGHT,weapon)
			var tip := origin - Vector2(0,actor.elevation)
			check(shots.active.back().position.is_equal_approx(origin), "Rick Dom shot starts at animated muzzle")
			check(shots.active.back().bolt_origin.is_equal_approx(tip) and world.effects.back().position.is_equal_approx(tip), "Rick Dom light and bolt share mounted barrel")
		if spec[0] == "MS_09R_CharCustom":
			for color in Beam.COLORS:
				var recolored := weapon.duplicate(true)
				recolored.beamColor = color
				check(Beam.bolt_color(recolored).is_equal_approx(Beam.COLORS[color]), "heavy colour " + color)
			shots.fire(actor, point, Vector2.RIGHT, weapon)
			var shot = shots.active.back()
			check(shot.bolt_heavy and is_equal_approx(shot.bolt_scale.x, 1.6 * float(weapon.projectile.get("scale", 1)) * float(weapon.projectile.get("lengthScale", 1))) and shot.bolt_scale.y > 2 * Beam.WIDTH_SCALE, "heavy body")
			check(world.effects.back().attachment.get("heavy", false), "heavy muzzle")
			shot.position = point + Vector2(420, 0)
			shots.play_impact(shot, weapon, world.actors[1])
			var fx: Dictionary = Codec.unpack(Codec.pack(world.effects.back().attachment))
			check(fx.has("fireball") and fx.contact and fx.stop, "detonation snapshot")
			check(fx.tint.is_equal_approx(shot.bolt_tint), "fireball takes projectile colour")
			layer.begin(2)
			layer.impact(shot.position, 0, 0.04, fx, true)
			check(layer.count == 2, "tail feeds expanding fireball")
			layer.begin(2)
			layer.impact(shot.position, 0, Beam.impact_duration(fx), fx, true)
			check(layer.count == 0, "fireball and wake expire")
			layer.finish()
			var hml := {"category": "cannon", "id": "AEUG_HML", "projectile": weapon.projectile}
			check(Beam.heavy_beam(hml) and Beam.bolt_color(hml).a > 0, "HML import profile")
		if spec[0] == "RX_77_2":
			actor.arsenal.reset()
			actor.secondary_slot = -1
			actor.order_fire = true
			var before: int = world.effects.size()
			for tick in 160:
				actor.arsenal.step(1.0 / 60)
				if tick not in [18, 124, 159]: continue
				actor.position += Vector2(52, -14)
				actor.facing += 0.6
				layer.begin(1)
				layer.charge(actor, slot, actor.arsenal.charge, weapon)
				layer.finish()
				var t: Transform2D = layer.batch.get_instance_transform_2d(0)
				var state: Color = layer.batch.get_instance_custom_data(0)
				var expected: Vector2 = actor.visual.muzzle_position(slot) - Vector2(0, actor.elevation)
				check(t.origin.distance_to(expected) < 0.1, "charge follows moving muzzle")
				check((state.g >= 1) == (tick >= 120), "ready threshold")
				check(state.a == (6.0 if tick >= 120 else 7.0), "orbs switch to filaments only at full charge")
			check(world.effects.size() == before, "no stationary copy on start or ready")
			actor.order_fire = false
			actor.arsenal.step(1.0 / 60)
			layer.begin(1)
			layer.gather(actor)
			layer.finish()
			check(layer.count == 1, "no blank frame before emission")
			actor.arsenal.step(0.25)
			var flash: Dictionary = world.effects.back()
			check(flash.attachment.get("charged_rifle",false) and flash.pulse.kind==38, "charged rifle wave on release")
			var remote := {"position":flash.position,"angle":flash.angle,"duration":flash.duration,
				"attachment":Codec.unpack(Codec.pack(flash.attachment))}
			Beam.prepare_pulse(remote)
			check(remote.pulse.kind==38, "charged muzzle survives replication")
			shots.fire(actor,actor.visual.muzzle_position(slot),Vector2.RIGHT,weapon)
			check(world.effects.back().pulse.kind==1, "unmodified rifle tap keeps its standard flash")
	actor.configure(session.default_config("WhiteBase", "standard"))
	var cannon: Dictionary = actor.weapon_data(actor.weapon_ids.find("PegasusClass_Turret_MegaBeamCannon"))
	shots.fire(actor, point, Vector2.RIGHT, cannon)
	var shell = shots.active.back()
	check(shell.bolt_heavy and shell.bolt_tint.a > 0, "ship cannon uses heavy beam")
	shots.restore_snapshot({"weapon": {"category": "cannon", "projectile": cannon.projectile},
		"id": cannon.id, "position": point, "direction": Vector2.RIGHT, "start": point, "life": 1,
		"age": 0.1, "bolt_origin": point, "bolt_tint": shell.bolt_tint, "bolt_heavy": true})
	check(shots.active.back().bolt_scale == shell.bolt_scale, "remote cannon width survives reduced weapon snapshot")
	if DisplayServer.get_name() != "headless":
		var view := SubViewport.new()
		view.size = Vector2i(320, 320)
		view.world_2d = World2D.new()
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		view.transparent_bg = true
		root.add_child(view)
		var burst = Beam.new()
		view.add_child(burst)
		var center := Vector2(160, 160)
		# Sample the shock front after it reaches the damage boundary.
		for radius in [60.0, 135.0]:
			burst.begin(1)
			burst.shell(center, 0, Beam.BLAST_SECONDS * 0.49, {"shell_hit": Beam.ROCKET, "blast_size": radius}, false)
			burst.finish()
			await process_frame
			await RenderingServer.frame_post_draw
			var ring := view.get_texture().get_image()
			check(ring.get_pixel(160 + roundi(radius * 0.97), 160).r > 0.12, "wave reaches actual outer radius")
			check(ring.get_pixel(161 + int(radius), 160).a == 0.0, "no wave beyond damage radius")
		var fx := {"tint": Color("55ccff"), "size": Beam.HEAVY_SCALE, "fireball": 150.0,
			"elevation": 0.0, "contact": true, "stop": true, "age": 0.4,
			"beam_end": center, "speed": 1500.0, "drain": 0.12}
		for detailed in [true, false]:
			var initial := 0.0
			for age in [0.0, 0.18, 0.67]:
				burst.begin(2)
				burst.impact(center, 0, age, fx, detailed)
				burst.finish()
				await process_frame
				await RenderingServer.frame_post_draw
				var image := view.get_texture().get_image()
				var flank := image.get_pixel(160, 100)
				check(image.get_pixel(22, 22).a == 0.0, "fireball has no square perimeter")
				if age == 0.0:
					check(image.get_pixel(160, 160).r > 0.8, "white hot ignition")
					initial = flank.b
				elif age < 0.3:
					check(flank.b > initial and flank.b > flank.r, "blue front expands from contact")
				else:
					check(flank.b < 0.15, "emission dies away")
	print("HEAVY BEAM failures=", failures)
	quit(1 if failures else 0)
