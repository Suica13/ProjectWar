extends SceneTree
var failures := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, label: String) -> void:
 print("PASS: " if ok else "FAIL: ", label)
 if not ok: failures += 1
func run() -> void:
 var session = root.get_node("Session")
 session.reset_formation(); session.create_room(); session.room.team_size = 1; session.room.enemies = 1
 var screen = load("res://scenes/battle/battle_screen.tscn").instantiate(); root.add_child(screen)
 screen.set_process(false); screen.set_physics_process(false)
 var world = screen.world; world.set_physics_process(false); world.ai_enabled = false; world.suspended = false
 var actor = world.player; actor.set_deployment_pending(false); actor.position = world.camera.position; actor.entry_remaining = 0; actor.invulnerable = 0
 check(actor.model.animations.has("QuitPilot"), "imported disembark animation available")
 screen.deploying = false; screen.intro_remaining = 0
 var z := InputEventKey.new(); z.pressed = true; z.keycode = KEY_Z; z.physical_keycode = KEY_Z
 screen._input(z); screen._physics_process(0.016)
 check(world.commands.get(actor.actor_id, {}).get("emergency_return", false), "Z reaches validated local battle command")
 world._apply_command(actor, world.commands[actor.actor_id]); world.commands.clear()
 check(actor.emergency_return_remaining == 10.0, "Z starts countdown through battle command")
 actor.cancel_emergency_return()

 check(actor.begin_emergency_return() and actor.emergency_return_remaining == 10.0, "return countdown starts at ten seconds")
 actor.visual.advance_animation(1.0)
 check(actor.visual.attack_clip == "QuitPilot" and actor.visual.attack_time <= 0.51, "disembark crouch holds for entire countdown")
 actor.facing = 0.75
 actor.cancel_emergency_return()
 check(actor.begin_emergency_return(), "return restarts with fixed heading")
 world._apply_command(actor, {"aim": Vector2.LEFT, "target": actor.position + Vector2.LEFT * 1000})
 actor.tick(0.016)
 check(actor.emergency_return_remaining > 0 and absf(angle_difference(actor.facing, 0.75)) < 0.001, "aim input cannot turn body during return countdown")
 actor.cancel_emergency_return()
 world._apply_command(actor, {"move": Vector2.RIGHT})
 check(actor.emergency_return_remaining < 0, "movement cancels return")
 check(actor.begin_emergency_return(), "return can restart")
 var enemy = null
 for other in world.actors:
  if other != actor and other.team != actor.team: enemy = other; break
 if enemy != null:
  actor.apply_weapon_hit({"type": "shell", "damageComponents": {"shell": 100.0}}, actor.position + Vector2.RIGHT * 100, enemy)
  check(actor.emergency_return_remaining < 0, "enemy hit cancels return")
 else: check(false, "enemy spawned")
 check(actor.begin_emergency_return(), "return restarts after hit")
 var old_hp: float = actor.hp
 var old_ammo: Array = actor.ammo.duplicate()
 actor.emergency_return_remaining = 0.6
 actor.tick(0.2)
 check(actor.visual.attack_clip == "QuitPilot", "last half-second plays disembark animation")
 actor.tick(0.41)
 check(actor.emergency_return_ready and actor.awaiting_deployment and actor.position.x < 0, "completed return removes live unit before map selection")
 var choices: Array = world.deployment_choices(actor.team)
 screen._open_emergency_page(); screen._layout()
 var return_map = screen.emergency_page.find_child("Map", true, false)
 var confirm: Button = screen.emergency_page.find_child("Confirm", true, false)
 check(screen.emergency_selected == -1 and confirm.disabled, "return requires map selection")
 check(return_map.markers != null and return_map.get_children().find(return_map.markers) > return_map.get_children().find(return_map.backdrop), "deployment markers and reticle render above map texture")
 check(screen.emergency_page.find_child("Hint", true, false) == null, "return panel omits retained-state explanation")
 var map_rect: Rect2 = return_map.map_rect()
 var marker: Vector2 = map_rect.position + Vector2(choices[0].x, choices[0].y) * map_rect.size / Vector2(return_map.map.width, return_map.map.height)
 var tap := InputEventScreenTouch.new(); tap.pressed = true; tap.position = marker
 return_map._gui_input(tap)
 check(screen.emergency_page.find_child("Spawn", true, false) == null, "return panel has no dropdown selector")
 check(screen.emergency_selected == 0 and not confirm.disabled and return_map.selected_base == 0, "map click selects destination and reticle")
 screen._confirm_emergency_return(); screen._physics_process(0.016)
 check(world.commands.get(actor.actor_id, {}).get("return_destination", "") == str(choices[0].id), "map destination survives the next input frame")
 check(not choices.is_empty() and world._finish_emergency_return(actor, str(choices[0].id)), "owned destination is accepted")
 check(not actor.awaiting_deployment and actor.emergency_return_remaining < 0 and actor.hp == old_hp and actor.ammo == old_ammo, "new spawn keeps current durability and ammo")
 check(actor.entry_remaining >= actor.Entry.DROP and actor.invulnerable > actor.Entry.DROP, "return redeploys by protected airdrop")
 screen._process(0.016)
 check(not screen.emergency_page.visible,"HQ selection closes immediately after landing")
 actor.entry_remaining=0
 actor.hp-=100
 actor.ammo[0]=1
 old_hp=actor.hp;old_ammo=actor.ammo.duplicate()
 var point=world.control_points[0]
 point.owner=actor.team
 actor.emergency_return_ready=true;actor.emergency_return_remaining=0.0
 actor.set_deployment_pending(true)
 screen._process(0.016)
 var point_index:int=screen.emergency_choices.find(point)
 check(point_index>=0,"owned point shown on return map")
 return_map.base_selected.emit(point_index)
 check("5.0" in confirm.text and not confirm.disabled,"return previews the same five-second trip")
 var landing:Vector2=world.deployment_position(actor.team,actor.spawn_index,point)
 screen._confirm_emergency_return()
 check(screen.emergency_page.visible and confirm.disabled and return_map.selection_locked,"return map stays locked during confirmation")
 world._physics_process(0.016)
 screen._process(0.016)
 check(world.reinforcements.has(actor.actor_id) and actor.awaiting_deployment and "运输中" in confirm.text,"returning actor remains off map in transit")
 point.owner=1-actor.team
 check(not world._finish_emergency_return(actor,str(choices[0].id)),"another destination cannot interrupt transport")
 world.elapsed+=2.5
 screen._process(0.016)
 check("2.5" in confirm.text and is_equal_approx(return_map.transport_progress,0.5),"return countdown matches map movement")
 world.elapsed+=2.49;world._step_reinforcements()
 check(actor.awaiting_deployment and actor.position.x<0,"unit does not arrive early")
 world.elapsed+=0.02;world._step_reinforcements()
 screen._process(0.016)
 check(not screen.emergency_page.visible and actor.position==landing and actor.entry_remaining>0,"return drops at locked approach after capture")
 check(actor.hp==old_hp and actor.ammo==old_ammo and not actor.emergency_return_ready,"point transport retains live HP and ammunition")
 screen.queue_free(); await process_frame; await process_frame
 print("EMERGENCY RETURN failures=", failures); quit(failures)
