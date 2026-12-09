extends SceneTree
var failures := 0
var command: Dictionary = {}
func _initialize(): call_deferred("run")
func check(ok: bool, title: String):
 print("PASS: " if ok else "FAIL: ", title)
 if not ok: failures += 1
func run():
 var session = root.get_node("Session")
 session.reset_formation(); session.create_room(); session.room.team_size=1; session.room.enemies=1
 var world = load("res://scripts/battle_world.gd").new(); root.add_child(world); world.set_physics_process(false); world.ai_enabled=false
 for team in [0,1]:
  world.ai.make_formation(team,0)
  var valid := true
  for config in world.ai.formation_choices[team]:
   if not world.ai.terrain_eligible(session.model(config).unit): valid=false
  check(valid, "AI formation candidates meet environment adaptability threshold")
 check(not world.ai.terrain_eligible({"stats":{"adaptability":{"ground":89,"space":100}}}), "land rejects space variant with ground adaptability below 90")
 var a=world.player
 a.configure(session.default_config("RGM_79"))
 var target=world.actors.back()
 a.awaiting_deployment=false;target.awaiting_deployment=false;target.team=1-a.team; a.position=Vector2(500,500);target.position=a.position+Vector2(600,0);a.facing=0
 world.elapsed=10;world.spatial.rebuild(world.actors)
 world.ai.memory[a.actor_id]={"target":target,"rethink":100.0,"fire_after":0.0}
 for slot in a.model.main_slots:
  if not a.weapon_data(slot).get("combos",[]).is_empty(): a.slot=slot
 world.transport.command_received.connect(func(_id,_seq,c): command=c)
 world.ai.think(a)
 check(not command.is_empty() and a.weapon_data(int(command.slot)).get("combos",[]).is_empty(), "AI switches from distant melee to loaded ranged weapon")
 a.configure(session.default_config("RX_75R"))
 var textures: Dictionary = {}
 for layer in a.model.unit.layers:
  if layer.name in ["Body_Cannon","Mortar_Body_Cannon"]: textures[layer.name]=layer.texture
 check(textures.Body_Cannon==textures.Mortar_Body_Cannon, "RX75R retains same cannon texture during artillery")
 world.queue_free();await process_frame;await process_frame
 print("AI LOADOUT failures=",failures);quit(failures)
