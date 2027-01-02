extends SceneTree

const GUN := "EF_Railgun_79_D_RG"
const STEP := 1.0 / 60
var failures := 0
var checks := 0
var shots := []
var feedback := []
var actor
var arsenal
var slot: int

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	checks += 1
	if not ok:
		failures += 1
		push_error("Rail charge: " + label)

func release(frames: int, secondary := false):
	var before := shots.size()
	actor.order_secondary = secondary
	actor.order_fire = not secondary
	for frame in frames: arsenal.step(STEP)
	check(shots.size() == before and arsenal.jobs.is_empty(), "no shot while charging")
	actor.order_fire = false
	actor.order_secondary = false
	arsenal.step(STEP)
	arsenal.step(STEP)
	check(shots.size() == before + 1, "one shot on release")

func run():
	preload("res://scripts/training/training_session.gd").prepare()
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	actor = world.player
	var entry = root.get_node("Catalog").entries.filter(func(e): return e.id == "RGM_79_D")[0]
	actor.configure(root.get_node("Session").default_config(entry.id, entry.kits[0].id))
	actor.set_deployment_pending(false)
	actor.entry_remaining = 0
	actor.stun_remaining = 0
	actor.guarding = false
	actor.order_aim = Vector2.RIGHT
	actor.order_target = actor.position + Vector2.RIGHT * 800
	slot = actor.weapon_ids.find(GUN)
	check(slot in actor.model.main_slots, "real desert kit equips the railgun")
	actor.slot = slot
	arsenal = actor.arsenal
	arsenal.reset()
	actor.visual.weapon_slot = slot
	actor.visual.update_pose(0.1)
	actor.fired.connect(func(_unit, _origin, _dir, data): shots.append(data))
	actor.feedback.connect(func(_unit, event, _data): feedback.append(event))
	var card = load("res://scripts/ui/weapon_card.gd")
	var button = load("res://scenes/battle/components/weapon_card.tscn").instantiate()
	root.add_child(button)
	var ai = load("res://scripts/ai/combat.gd")
	var data: Dictionary = actor.weapon_data(slot)
	check(data.type == "shell" and data.chargeSeconds == 2, "ballistic weapon with two second charge")
	check(card.ammo_counts(actor, slot) == Vector2i(3, 15), "magazine and reserve shown separately")
	var ammo_text: String = load("res://scripts/ui/menu_widgets.gd").weapon_ammo_text(data)
	check(ammo_text == "弹匣3/15  过热率50%/90%", "hangar shows both resources")
	for locale in root.get_node("Session").client_translations:
		check(str(locale.get_message(data.name)) == data.localization[locale.locale].name, "localized weapon name " + locale.locale)
		check(str(locale.get_message(ammo_text)) == ("Mag 3/15  Heat 50%/90%" if locale.locale == "en" else "残弾3/15  熱量50%/90%"), "localized readout " + locale.locale)
	check(actor.weapon_data(actor.weapon_ids.find("EF_Railgun_79_D_MS")).get("chargeSeconds", 0) == 0, "missile launcher unaffected")
	release(3)
	check(shots.size() == 1 and shots[0].damage == 10000 and not shots[0].visualFx.get("railCharged", false), "tap round")
	check(card.ammo_counts(actor, slot) == Vector2i(2, 15) and arsenal.heats[slot] == 50, "tap spends one loaded round and heat")
	button.update_weapon(actor,slot,STEP)
	check(button.ammo_label.text == "2/15" and is_equal_approx(button.fill,2.0/3.0), "cool card shows magazine fill")
	var normal = world.projectile_system.active.back()
	check(normal.weapon.projectile.fxStyle == "railgun" and not normal.weapon.projectile.get("railCharged",false), "normal flight art")
	arsenal.reload_weapon(slot)
	arsenal.step(3.5)
	check(card.ammo_counts(actor, slot) == Vector2i(3, 14) and arsenal.heats[slot] > 0, "manual reload transfers only missing rounds without clearing heat")
	arsenal.reset()
	release(120)
	check(feedback.count("chargeReady") == 1 and shots.size() == 2 and arsenal.heats[slot] == 90, "full charge cue and heat")
	if shots.size() == 2:
		var full: Dictionary = shots.back()
		check(full.damage == 15000 and full.damageComponents.shell == 11250 and full.damageComponents.shellAP == 3750 and full.damageProfile.direct.dp == 950, "charged shell damage and DP: %s" % [full.damageProfile])
		check(full.tuning.speed == 2100 and full.projectile.spreadAngle < data.projectile.spreadAngle, "faster and tighter full shot")
		check(full.visualFx == {"shot":"railgun","fire":"railgun","impact":"railgun","railCharged":true}, "charged rail effects")
		var projectile = world.projectile_system.active.back()
		check(projectile.weapon.projectile.railCharged and is_equal_approx(normal.remaining,projectile.remaining), "charged flight art and range match")
		check(not data.visualFx.has("railCharged") and data.heat.perShot == 50, "release leaves shared source intact")
		var codec = load("res://scripts/network/battle_codec.gd")
		var owner = load("res://scripts/network/owner_replication.gd")
		var wire = owner.new({"Codec":codec, "compact_inputs":true}).shot_payload(actor,full)
		var copy = owner.resolve_shot(actor,codec.unpack(codec.pack_bytes({"shot":wire})).shot,1)
		check(copy.damage == full.damage and copy.visualFx == full.visualFx and copy.heat.perShot == 90, "charged owner event survives compact network path")
	# Fire the last loaded round while hot. Both clocks must run and both gates apply.
	arsenal.step(1.5)
	actor.ammo[slot] = 1
	release(2)
	check(arsenal.locked[slot] and arsenal.reloads[slot] == 3.5 and actor.ammo[slot] == 0, "last shot starts overheat and automatic reload")
	arsenal.step(3.5)
	check(card.ammo_counts(actor, slot) == Vector2i(3,12) and arsenal.heats[slot] == 47.5, "cool while reloading")
	button.update_weapon(actor,slot,STEP)
	check(button.ammo_label.text == "3/12" and button.recovering and is_equal_approx(button.fill,0.525), "locked card shows cooling and reloaded rounds")
	check(not arsenal.trigger(slot) and not ai.ready(actor,slot), "lock remains after reload")
	arsenal.step(3.17)
	check(not arsenal.locked[slot] and ai.ready(actor,slot), "lock clears at zero")
	actor.ammo[slot] = 0
	arsenal.reserves[slot] = 1
	check(not ai.ready(actor,slot) and not arsenal.trigger(slot), "no direct reserve bypass")
	actor.order_fire = true
	arsenal.step(3.4)
	check(arsenal.charge_slot < 0 and arsenal.reserves[slot] == 1, "cannot charge through reload")
	arsenal.step(0.11)
	check(card.ammo_counts(actor,slot) == Vector2i(1,0) and ai.ready(actor,slot), "AI can fire final loaded round with no reserve")
	release(1)
	check(actor.ammo[slot] == 0 and arsenal.reloads[slot] == 0 and not ai.ready(actor,slot), "empty weapon waits for supply")
	arsenal.resupply(2)
	arsenal.step(STEP)
	check(arsenal.reloads[slot] > 0 and actor.ammo[slot] == 0 and arsenal.reserves[slot] == 6, "supply restarts empty reload")
	arsenal.step(3.5)
	check(card.ammo_counts(actor,slot) == Vector2i(3,3), "resupply preserves excess rounds")
	arsenal.reset()
	actor.order_fire = true
	arsenal.step(1)
	arsenal.switch_to(actor.weapon_ids.find("EF_BeamSaber_A"))
	actor.order_fire = false
	arsenal.step(STEP)
	check(arsenal.charge_slot < 0 and actor.ammo[slot] == 3 and arsenal.heats[slot] == 0, "switch cancels charge")
	# The controller must also support a secondary placement without editing the kit.
	actor.secondary_slot = slot
	arsenal.reset()
	check(arsenal.cycle_mode(slot), "swap secondary to indirect fire")
	release(121,true)
	check(feedback.count("chargeReady") == 2 and card.ammo_counts(actor,slot) == Vector2i(2,15) and arsenal.heats[slot] == 90, "secondary release uses same rules")
	var arc: Dictionary = shots.back()
	check(arc.projectile.groundTarget and arc.get("explosionDamageComponents") == arc.damageComponents and arc.get("explosionDp") == 950, "indirect hit also uses charged damage and DP")
	check(arsenal.cycle_mode(slot) and not actor.weapon_data(slot).fullCharge.has("explosionDamageComponents"), "direct fire remains splash free")
	print("RAIL CHARGE checks=",checks," failures=",failures)
	button.queue_free()
	world.queue_free()
	await process_frame
	await process_frame
	quit(1 if failures else 0)
