extends SceneTree

var failures := 0

func _initialize():
	call_deferred("run")

func check(ok: bool, message: String):
	if not ok:
		failures += 1
		push_error(message)

func run():
	var session = root.get_node("Session")
	session.reset_formation()
	session.create_room()
	session.room.team_size = 1
	session.room.enemies = 1
	var world = load("res://scripts/battle_world.gd").new()
	root.add_child(world)
	world.set_physics_process(false)
	var bot = world.actors[1]
	var player = world.player
	for a in [bot, player]:
		a.set_deployment_pending(false)
		a.entry_remaining = 0
		a.invulnerable = 0
	bot.position = world.repair_destination(bot)
	player.position = bot.position + Vector2.RIGHT * 240
	bot.hp = bot.attributes.hp * 0.10
	world.spatial.rebuild(world.actors)
	world._step_objectives(2.5)
	check(bot.supplying, "AI begins supply")
	bot.take_damage(600, player.position, player)
	check(not bot.supplying and bot.arsenal.supply_elapsed == 0, "hit breaks supply")
	world.ai.think(bot)
	check(world.ai.memory[bot.actor_id].target == player, "targets attacker")
	var ready = world.ai.memory[bot.actor_id].fire_after
	world.elapsed += 0.1
	bot.apply_weapon_hit({"trueDamage":0}, player.position, player)
	check(world.ai.memory[bot.actor_id].fire_after == ready, "sustained fire does not delay AI response")
	world.elapsed += 3.0
	world._step_objectives(3.0)
	check(not bot.supplying, "no immediate supply")
	bot.take_damage(600, player.position, player)
	world.elapsed += 2.0
	check(world.ai.defending_supply(bot), "renewed interruption")
	world.elapsed += 2.1
	world._step_objectives(2.1)
	check(bot.supplying, "supply resumes after quiet period and idle")
	bot.apply_weapon_hit({"trueDamage":0}, player.position, player)
	check(not bot.supplying, "fully absorbed shot also interrupts")
	print("AI SUPPLY failures=", failures)
	quit(failures)
