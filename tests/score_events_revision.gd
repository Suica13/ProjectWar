extends SceneTree
var failures := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, label: String) -> void:
 print(("PASS: " if ok else "FAIL: ") + label)
 if not ok: failures += 1
func run() -> void:
 var session = root.get_node("Session")
 session.reset_formation(); session.create_room(); session.room.team_size = 2; session.room.enemies = 1
 var world = load("res://scripts/battle_world.gd").new(); root.add_child(world)
 world.set_physics_process(false); world.ai_enabled = false; world.suspended = false
 await physics_frame
 var allies: Array = world.actors.filter(func(a): return a.team == world.player.team)
 var enemies: Array = world.actors.filter(func(a): return a.team != world.player.team)
 check(allies.size() >= 2 and not enemies.is_empty(), "two allies and one target are available")
 if allies.size() < 2 or enemies.is_empty(): world.queue_free(); quit(failures); return
 var helper = allies[0]; var killer = allies[1]; var victim = enemies[0]
 helper.set_deployment_pending(false); killer.set_deployment_pending(false); victim.set_deployment_pending(false)
 var events: Array = []
 world.combat_event.connect(func(actor, kind, details): events.append({"actor": actor, "kind": kind, "details": details}))
 var victim_cost: int = session.loadout_cost(victim.config)
 world.record_damage(victim, helper)
 world.elapsed += 15.0
 victim.hp = 0; world._destroyed(victim, killer)
 var helper_stats: Dictionary = world.stats_for(helper)
 check(int(helper_stats.assists) == 1 and int(helper_stats.points) == roundi(victim_cost * 0.5), "assist awards half the victim cost without an arbitrary 10-second cutoff")
 check(events.any(func(e): return e.actor == helper and e.kind == "assistScore" and int(e.details.score) == roundi(victim_cost * 0.5)), "assist feedback is emitted for replication")
 var point: Dictionary = world.control_points[0]
 helper.position = Vector2(point.x, point.y); helper.hp = helper.attributes.hp
 killer.position = helper.position + Vector2(float(point.radius) * 0.25, 0)
 victim.position = Vector2(-10000, -10000)
 point.owner = -1; point.capturing = helper.team; point.progress = 0.95
 world.spatial.rebuild(world.actors)
 var before: int = int(helper_stats.points)
 world._step_objectives(0.5)
 check(int(point.owner) == helper.team and int(helper_stats.points) == before + 200 and int(world.stats_for(killer).points) >= 200, "completed capture awards 200 to each living ally inside")
 check(events.any(func(e): return e.actor == helper and e.kind == "captureScore" and int(e.details.score) == 200), "capture feedback is emitted for replication")
 world.queue_free(); await process_frame
 print("SCORE EVENTS failures=", failures); quit(failures)
