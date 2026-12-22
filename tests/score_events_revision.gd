extends SceneTree
var failures := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, label: String) -> void:
 print(("PASS: " if ok else "FAIL: ") + label)
 if not ok: failures += 1
func run() -> void:
 var session = root.get_node("Session")
 session.reset_formation(); session.create_room(); session.room.team_size = 10; session.room.enemies = 10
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
 check(int(helper_stats.assists) == 1 and int(helper_stats.points) == victim_cost, "assist awards the victim cost without an arbitrary 10-second cutoff")
 check(events.any(func(e): return e.actor == helper and e.kind == "assistScore" and int(e.details.score) == victim_cost), "assist feedback is emitted for replication")
 check(world.stats_for(killer).points == victim_cost * 2,"kill and scoreboard use the same 2x multiplier")
 var point: Dictionary = world.control_points[0]
 var center := Vector2(point.x,point.y)
 var third = allies[2]
 third.set_deployment_pending(false)
 third.position = center - Vector2(50,0)
 var outsider = allies[3]
 outsider.set_deployment_pending(false)
 outsider.position = center + Vector2(float(point.radius)+1,0)
 helper.position = Vector2(point.x, point.y); helper.hp = helper.attributes.hp
 killer.position = helper.position + Vector2(float(point.radius) * 0.25, 0)
 victim.position = Vector2(-10000, -10000)
 point.owner = -1; point.capturing = helper.team; point.progress = 0.95
 var task_catalog=load("res://scripts/core/task_catalog.gd")
 task_catalog.all()
 var capture_task:Dictionary=task_catalog.FALLBACK[0].duplicate(true)
 capture_task.id="capture_revision"
 capture_task.objectives=[{"kind":"match","metric":"capture","player_unit":"any","amount":1}]
 task_catalog.cached.append(capture_task)
 session.task_states[capture_task.id]="accepted"
 session.task_progress.erase(capture_task.id)
 # A late arrival after indexing must still share the capture with both allies.
 helper.position = Vector2(40,40)
 world.spatial.rebuild(world.actors)
 helper.position = center + Vector2(0,float(point.radius))
 var before: int = int(helper_stats.points)
 world._step_objectives(0.5)
 check(int(point.owner) == helper.team and int(helper_stats.points) == before + 1000 and world.stats_for(killer).points == victim_cost * 2 + 1000, "capture includes last-moment arrival on boundary")
 check(world.stats_for(third).points == 1000 and world.stats_for(outsider).points == 0,"third ally scores, outside player does not")
 check(world.economy.accounts[helper.actor_id].income == helper_stats.points,"capture and assist both fund the player")
 check(events.any(func(e): return e.actor == helper and e.kind == "captureScore" and int(e.details.score) == 1000), "capture feedback is emitted for replication")
 var codec=load("res://scripts/network/battle_codec.gd")
 for event in events:
  if event.kind in ["killScore","assistScore","captureScore"]:
   check(codec.clean(event.details).get("score")==event.details.score,"score survives wire cleanup for "+event.kind)
 check(session.task_objective_progress(capture_task.id,0)==1, "player inside at capture completion advances capture task")
 world._step_objectives(0.5)
 check(helper_stats.points == before + 1000 and events.filter(func(e):return e.kind=="captureScore").size()==3,"completed point does not score twice")
 helper.position = Vector2(-10000,-10000)
 killer.position = Vector2(point.x,point.y)
 victim.position = killer.position
 victim.hp = victim.attributes.hp
 victim.set_deployment_pending(true)
 point.owner=-1;point.capturing=killer.team;point.progress=0.95
 world.spatial.rebuild(world.actors)
 var helper_before:=int(world.stats_for(helper).points)
 var killer_before:=int(world.stats_for(killer).points)
 world._step_objectives(0.5)
 check(int(point.owner)==killer.team and int(world.stats_for(killer).points)==killer_before+1000 and int(world.stats_for(helper).points)==helper_before, "only allies in circle at completion receive capture score")
 task_catalog.cached.erase(capture_task)
 session.task_states.erase(capture_task.id)
 session.task_progress.erase(capture_task.id)
 world.queue_free(); await process_frame
 print("SCORE EVENTS failures=", failures); quit(failures)
