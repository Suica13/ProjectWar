extends SceneTree
var failures := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, title: String) -> void:
 print("PASS: " if ok else "FAIL: ", title)
 if not ok: failures += 1
func run() -> void:
 var session = root.get_node("Session")
 session.reset_formation(); session.create_room(); session.room.team_size = 1; session.room.enemies = 1
 var screen = load("res://scenes/battle/battle_screen.tscn").instantiate(); root.add_child(screen)
 var world = screen.world; world.set_physics_process(false); world.ai_enabled = false
 var actor = world.player; actor.configure(session.default_config("RGM_79"))
 var gun: Dictionary = actor.weapon_data(1).duplicate(true)
 gun.template = "test_single"; gun.ammoCapacity = 1; gun.heat = null; gun.combos = []; gun.chargeSeconds = 0; gun.lockSeconds = 0
 gun.fireMode = "semi"; gun.burst = {"count": 1, "interval": 0.0}; gun.tuning.magazine = 1; gun.tuning.reload = 0.3; gun.tuning.windup = 0.0
 actor.model = actor.model.duplicate(true); actor.model.weapons = [gun]; actor.model.main_slots = [0]; actor.model.secondary_slots = []
 actor.slot = 0; actor.secondary_slot = -1; actor.weapon_ids = [gun.id]; actor.arsenal.reset(); actor.stun_remaining = 0; actor.guarding = false
 actor.arsenal.reserves[0] = 2
 check(actor.arsenal.trigger(0), "single-shot weapon fires")
 actor.order_fire = false
 actor.arsenal.step(1.0 / 60.0)
 check(actor.ammo[0] == 0 and actor.arsenal.reloads[0] > 0, "empty magazine reloads without another fire press")
 actor.arsenal.step(0.4)
 check(actor.ammo[0] == 1, "automatic reload refills magazine")
 actor.invulnerable = 3.0; actor.arsenal.combo = 0; actor.arsenal.combo_slot = 0; actor.arsenal.combo_age = 0.0
 actor.arsenal.active_weapons[0]["combos"] = [{"hitStart": 2.0, "hitEnd": 2.1, "animationDuration": 3.0}]
 actor.arsenal._step_melee(0.01)
 check(actor.invulnerable == 0, "active melee removes invulnerability")
 actor.arsenal.combo = -1
 var enemy = null
 for other in world.actors:
  if other != actor and other.team != actor.team: enemy = other; break
 if enemy != null:
  var cannon: Dictionary = {"category": "cannon", "type": "shell", "hitEffect": "Explosion_Hit_1_S", "damageComponents": {}, "nativePayload": {}}
  enemy.position = world.camera.position + Vector2(100, 0)
  world.effects.clear(); world.projectile_system.impact({"weapon": cannon, "position": enemy.position, "direction": Vector2.RIGHT, "owner": actor}, enemy, actor.position)
  check(not world.effects.is_empty() and world.effects.back().asset == "Explosion_Hit_1", "cannon enemy hit shows full explosion")
 else: check(false, "enemy spawned for cannon test")
 var audio = root.get_node("GameAudio")
 var sound = root.get_node("Catalog").audio.get("lock")
 if sound != null:
  audio.enabled = true
  audio.play_at(sound, actor.position, actor.position, "Sfx", 1.0, true)
  var local_voice = null
  for index in range(12):
   if audio.pool[index].stream != null: local_voice = audio.pool[index]; break
  for index in range(40): audio.play_at(sound, actor.position + Vector2(310.0 * (index % 3), 310.0 * ((index / 3) % 3)), actor.position)
  check(local_voice != null and local_voice.stream != null and audio.pool.find(local_voice) < 12, "local sound uses reserved voices during world audio flood")
  audio.enabled = false
 screen.queue_free(); await process_frame; await process_frame
 print("COMBAT FEEDBACK failures=", failures); quit(failures)
