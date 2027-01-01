extends SceneTree

var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func run() -> void:
	preload("res://scripts/training/training_session.gd").prepare()
	var session = root.get_node("Session")
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	world.set_process(false)
	world.ai_enabled = false
	world.suspended = false
	var victim = world.player
	var helper = world.actors[1]
	var killer = world.actors[2]
	for unit in [helper, killer]:
		unit.set_deployment_pending(false)
		world.economy.reinforce(unit.actor_id, 0.0)
	var events := []
	world.combat_event.connect(func(_actor, event, details):
		if event == "killScore": events.append(details))
	var base = session.city.bases.filter(func(b): return b.owner == victim.team)[0]
	var depot := "depot-" + str(base.id)
	var station: Dictionary = world.engineering.all_sites[depot]
	for spec in [["FA_78_1", "armor_purge"], ["RX_78_2", "ejection"], ["MTank","ejection"], ["FA_78_1","armor_purge","ejection"]]:
		var label := str(spec)
		victim.configure(session.default_config(spec[0]))
		victim.set_deployment_pending(false)
		victim.entry_remaining = 0
		victim.invulnerable = 0
		victim.position = station.body.position + Vector2.UP * 165
		var original_name: String = victim.model.unit.name
		var original_cost: int = victim.model.cost
		world.record_damage(victim, helper)
		for stage in spec.slice(1):
			var skill: Dictionary = victim.abilities.system_spec() if stage == "armor_purge" else victim.abilities.ejection_spec
			check(not skill.is_empty() and victim.abilities.purge_armor(skill), label + " " + stage)
			victim.abilities.step(3.0)
			victim.visual.advance_animation(3.0)
			if stage != "armor_purge": continue
			victim.broken_parts.leftArm = true
			victim.broken_parts.rightLeg = true
			victim.parts.refresh(victim)
			var unarmored_id: String = victim.model.unit.id
			check(world.depot_interaction(victim) == depot, label + " offers repair")
			world.interact(victim)
			check(victim.repairing_at_depot() and victim.emergency_return_remaining == 10.0, label + " starts repair")
			for i in 99: victim.tick(0.1)
			check(victim.repairing_at_depot() and not victim.broken_parts.is_empty(), label + " holds for ten seconds")
			victim.tick(0.11)
			check(victim.broken_parts.is_empty() and not victim.repairing_at_depot(), label + " restored parts")
			check(victim.config.get("authored_form") == "armor_purge" and victim.model.unit.id == unarmored_id, label + " repair does not restore armor")
		var identity: Dictionary = world.pilots.score_identity(victim)
		check(identity.unit.id == spec[0] and identity.cost == original_cost, label + " original unit and kit")
		check(is_equal_approx(world.repair_deadline(victim), world.elapsed + original_cost / 5.0), label + " original repair time")
		check(session.model(victim.config).sortie_identity == identity, label + " reconstruct from snapshot")
		var before: int = world.gauge[victim.team]
		var killer_points: float = world.stats_for(killer).points
		var helper_points: float = world.stats_for(helper).points
		events.clear()
		victim.die(killer)
		check(world.gauge[victim.team] == before - original_cost, label + " team debit")
		check(world.stats_for(killer).points == killer_points + 2 * original_cost, label + " kill")
		check(world.stats_for(helper).points == helper_points + original_cost, label + " assist")
		check(events.size() == 1 and events[0].name == original_name and events[0].score == 2 * original_cost, label + " displayed reward")
		for unit in [killer, helper]:
			check(world.economy.accounts[unit.actor_id].income == world.stats_for(unit).points, label + " income")
	print("SORTIE IDENTITY ", checks, " checks, ", failures, " failures")
	world.queue_free()
	await process_frame
	quit(int(failures > 0))
